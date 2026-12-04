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
        NSApp.activate(ignoringOtherApps: true)

        installKeyMonitor()

        let env = ProcessInfo.processInfo.environment
        if let path = env["FOLDCPY_SNAPSHOT"], !path.isEmpty {
            installSnapshotHook(path: path, quit: env["FOLDCPY_SNAPSHOT_QUIT"] == "1")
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
        if event.keyCode == 53, state.showActions {
            // Escape
            state.closeActions()
            return true
        }
        guard !state.showActions else {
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
        view.cacheDisplay(in: view.bounds, to: rep)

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
