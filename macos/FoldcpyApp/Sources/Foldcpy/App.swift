import AppKit
import SwiftUI

@main
struct FoldcpyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var state = AppState()

    var body: some Scene {
        Window("Foldcpy", id: "main") {
            ContentView()
                .environmentObject(state)
                // 900x600 with the title bar area
                .frame(minWidth: 900, minHeight: 572)
                // A deliberate identity: the app is always dark
                .preferredColorScheme(.dark)
                .task {
                    delegate.state = state
                    await state.bootstrap()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1120, height: 740)
        .commands {
            AppCommands(state: state)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var state: AppState?
    private var snapshotSignal: DispatchSourceSignal?
    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Writing to an engine which has just exited must not kill the app
        signal(SIGPIPE, SIG_IGN)

        // The executable may be run outside an app bundle (swift run)
        NSApp.setActivationPolicy(.regular)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        // Not for a debug run (snapshot, input check): the keys typed
        // meanwhile in other apps would come here
        let env = ProcessInfo.processInfo.environment
        if env["FOLDCPY_DEBUG_INPUT"] == nil && env["FOLDCPY_SNAPSHOT"] == nil {
            NSApp.activate(ignoringOtherApps: true)
        }

        installKeyMonitor()

        if let path = env["FOLDCPY_SNAPSHOT"], !path.isEmpty {
            installSnapshotHook(path: path, quit: env["FOLDCPY_SNAPSHOT_QUIT"] == "1")
        }
        if let delay = env["FOLDCPY_DEBUG_INPUT"].flatMap(Double.init) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.runInputCheck()
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Do not leave an engine process behind
        state?.shutdown()
    }

    // MARK: - Keyboard

    private static func isMain(_ window: NSWindow?) -> Bool {
        window?.identifier?.rawValue.hasPrefix("main") == true
    }

    /// Keys typed in the main window while no text field has the focus:
    /// arrows select a device, Return starts, letters go to the search field.
    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let state = self.state, let window = event.window,
                  Self.isMain(window), window.attachedSheet == nil
            else {
                return event
            }
            return self.handleKey(event, in: window, state: state) ? nil : event
        }
    }

    private func handleKey(_ event: NSEvent, in window: NSWindow, state: AppState) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        // The shortcut help: Escape or ? closes it, the other keys do nothing
        // under it (Cmd shortcuts still reach the menus; Cmd+/ closes it)
        if state.showShortcuts {
            if modifiers.contains(.command) {
                return false
            }
            if event.keyCode == 53 || event.characters == "?" {
                state.closeShortcuts()
            }
            return true
        }
        if event.keyCode == 53, state.showActions {
            // Escape
            state.closeActions()
            return true
        }
        guard !state.showActions else {
            return false
        }
        // The phone screen view sends the keys to the phone (Cmd shortcuts
        // still reach the menus)
        if window.firstResponder is PhoneScreenNSView {
            return false
        }
        // The keys of the comparison: Space opens or closes the detail view
        // (like Quick Look), the arrows step through it, Escape closes it.
        // Also in the empty search field, which usually has the focus, but
        // not in other text fields.
        if modifiers.isEmpty, state.mainTab == .compare, freeForCompareKeys(window, state: state) {
            switch event.keyCode {
            case 49 where state.detailVisible:
                state.closeCaptureDetail()
                return true
            case 49 where state.canShowCaptureDetail:
                state.showCaptureDetail()
                return true
            case 53 where state.detailVisible:
                state.closeCaptureDetail()
                return true
            case 123 where state.detailVisible:
                state.stepCaptureDetail(-1)
                return true
            case 124 where state.detailVisible:
                state.stepCaptureDetail(1)
                return true
            default:
                break
            }
        }
        // ? opens the shortcut help, unless it is typed in a text field (the
        // empty search field is free, like for the keys of the comparison)
        if event.characters == "?", !modifiers.contains(.command), !modifiers.contains(.control),
           freeForCompareKeys(window, state: state) {
            state.toggleShortcuts()
            return true
        }
        // A text field handles its own keys
        if window.firstResponder is NSTextView {
            return false
        }
        switch event.keyCode {
        case 126 where modifiers.isEmpty:
            state.moveSelection(-1)
            return true
        case 125 where modifiers.isEmpty:
            state.moveSelection(1)
            return true
        case 36 where modifiers.isEmpty, 76 where modifiers.isEmpty:
            state.submit()
            return true
        default:
            break
        }
        // Typing anywhere searches the devices
        if modifiers.subtracting(.shift).isEmpty,
           let scalar = event.characters?.unicodeScalars.first,
           CharacterSet.alphanumerics.contains(scalar) {
            state.focusSearch()
        }
        return false
    }

    /// No text field has the focus, or the search field has it and is empty.
    private func freeForCompareKeys(_ window: NSWindow, state: AppState) -> Bool {
        guard let editor = window.firstResponder as? NSTextView else { return true }
        return editor.delegate === state.searchField && state.searchText.isEmpty
    }

    // MARK: - Debug input

    /// FOLDCPY_DEBUG_INPUT=<seconds>: after this delay, send mouse and key
    /// events to the phone screen view through the normal event path (the
    /// terminal may not be allowed to control the app). The commands are in
    /// the engine log, or on stderr with FOLDCPY_FAKE_FRAME.
    private func runInputCheck() {
        guard let state, let window = NSApp.windows.first(where: { Self.isMain($0) }),
              let content = window.contentView, let view = Self.findPhoneView(in: content)
        else {
            NSLog("foldcpy: input check: no phone screen view")
            return
        }
        let rect = view.imageRect
        let center = view.convert(CGPoint(x: rect.midX, y: rect.midY), to: nil)
        let above = view.convert(CGPoint(x: rect.midX, y: rect.midY - rect.height / 4), to: nil)
        let corner = view.convert(CGPoint(x: rect.minX + 1, y: rect.minY + 1), to: nil)
        let outside = view.convert(CGPoint(x: rect.minX - 8, y: rect.midY), to: nil)
        let number = window.windowNumber

        func mouse(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: number, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        }
        func key(_ type: NSEvent.EventType, _ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags = []) -> NSEvent? {
            NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                             windowNumber: number, context: nil, characters: chars, charactersIgnoringModifiers: chars,
                             isARepeat: false, keyCode: code)
        }
        let steps: [(String, [NSEvent?])] = [
            ("click outside the image (focus, no touch)", [mouse(.leftMouseDown, outside), mouse(.leftMouseUp, outside)]),
            ("drag from the center upwards", [mouse(.leftMouseDown, center), mouse(.leftMouseDragged, above),
                                              mouse(.leftMouseUp, above)]),
            ("tap the top-left corner", [mouse(.leftMouseDown, corner), mouse(.leftMouseUp, corner)]),
            ("type a, B, space", [key(.keyDown, 0, "a"), key(.keyUp, 0, "a"), key(.keyDown, 11, "B", .shift),
                                  key(.keyUp, 11, "B", .shift), key(.keyDown, 49, " "), key(.keyUp, 49, " ")]),
            ("Return, shift+left, Delete", [key(.keyDown, 36, "\r"), key(.keyUp, 36, "\r"),
                                            key(.keyDown, 123, "\u{F702}", .shift), key(.keyUp, 123, "\u{F702}", .shift),
                                            key(.keyDown, 51, "\u{7F}"), key(.keyUp, 51, "\u{7F}")]),
            ("Escape", [key(.keyDown, 53, "\u{1B}"), key(.keyUp, 53, "\u{1B}")]),
            ("right click", [mouse(.rightMouseDown, center), mouse(.rightMouseUp, center)]),
            ("fold (like Cmd+U)", []),
            // A menu shortcut while the phone screen has the focus
            ("Cmd+/ (must show the shortcut help)", [key(.keyDown, 44, "/", .command), key(.keyUp, 44, "/", .command)]),
            ("Escape (must close the help, no back on the phone)", [key(.keyDown, 53, "\u{1B}"), key(.keyUp, 53, "\u{1B}")]),
            ("Cmd+/ again", [key(.keyDown, 44, "/", .command), key(.keyUp, 44, "/", .command)]),
            // Always enabled: the menus of an inactive app (this check does
            // not activate it) keep the enabled state of the launch
            ("Cmd+2 (must show the comparison)", [key(.keyDown, 19, "2", .command), key(.keyUp, 19, "2", .command)]),
        ]
        var delay = 0.0
        for (title, events) in steps {
            if title.hasPrefix("Cmd+2") {
                // Time to look at the folded screen
                delay += 4
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                NSLog("foldcpy: input check: %@", title)
                for event in events.compactMap({ $0 }) {
                    NSApp.sendEvent(event)
                }
                if events.isEmpty {
                    state.perform(.toggleFold)
                }
                NSLog("foldcpy: input check: tab=%@ cover=%@ shortcuts=%@ firstResponder=%@", String(describing: state.mainTab),
                      String(state.cover), String(state.showShortcuts),
                      String(describing: window.firstResponder.map { type(of: $0) }))
            }
            delay += 0.6
        }
        // What the engine said about the commands
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + 1) {
            for line in state.engineLines.suffix(40) {
                NSLog("foldcpy: input check: engine: %@", line)
            }
        }
    }

    private static func findPhoneView(in view: NSView) -> PhoneScreenNSView? {
        if let view = view as? PhoneScreenNSView {
            return view
        }
        for subview in view.subviews {
            if let found = findPhoneView(in: subview) {
                return found
            }
        }
        return nil
    }

    // MARK: - Debug snapshot

    /// Screen capture is not always permitted, so the app can save an image of
    /// its own window: 3 seconds after launch, and again on every SIGUSR1.
    private func installSnapshotHook(path: String, quit: Bool) {
        // FOLDCPY_WINDOW_SIZE=<w>x<h> (points) gives the window a known size
        // (the size of the last session is restored otherwise)
        let size = ProcessInfo.processInfo.environment["FOLDCPY_WINDOW_SIZE"]?
            .split(separator: "x").compactMap { Double($0) }
        if let size, size.count == 2 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                NSApp.windows.first(where: { Self.isMain($0) })?
                    .setContentSize(NSSize(width: size[0], height: size[1]))
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            Self.writeSnapshot(to: path)
            if quit {
                NSApp.terminate(nil)
            }
        }

        signal(SIGUSR1, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
        source.setEventHandler {
            Self.writeSnapshot(to: path)
        }
        source.resume()
        snapshotSignal = source
    }

    private static func writeSnapshot(to path: String) {
        guard let window = NSApp.windows.first(where: { isMain($0) })
                ?? NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
              let content = window.contentView
        else {
            return
        }
        // The frame view includes the title bar
        let view = content.superview ?? content
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        PhoneScreenNSView.snapshotting = true
        view.cacheDisplay(in: view.bounds, to: rep)
        PhoneScreenNSView.snapshotting = false

        // The blur behind the window is not part of what the views draw: put
        // a plain dark colour behind, close to the blurred material over a
        // dark desktop
        let image = NSImage(size: view.bounds.size)
        image.lockFocus()
        NSColor(calibratedRed: 0.105, green: 0.105, blue: 0.125, alpha: 1).setFill()
        NSBezierPath(roundedRect: view.bounds, xRadius: 10, yRadius: 10).fill()
        rep.draw(in: view.bounds)
        image.unlockFocus()

        guard let tiff = image.tiffRepresentation, let flat = NSBitmapImageRep(data: tiff),
              let data = flat.representation(using: .png, properties: [:])
        else {
            return
        }
        do {
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        } catch {
            NSLog("foldcpy: could not write snapshot: \(error.localizedDescription)")
        }
    }
}
