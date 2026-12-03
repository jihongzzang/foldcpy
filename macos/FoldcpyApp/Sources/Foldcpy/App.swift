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
                .frame(minWidth: 900, minHeight: 600)
                .task {
                    delegate.state = state
                    await state.bootstrap()
                }
        }
        .defaultSize(width: 1100, height: 720)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var state: AppState?
    private var snapshotSignal: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The executable may be run outside an app bundle (swift run)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        let env = ProcessInfo.processInfo.environment
        switch env["FOLDCPY_APPEARANCE"] {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        default: break
        }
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

    // MARK: - Debug snapshot

    /// Screen capture is not always permitted, so the app can save an image of
    /// its own window: 3 seconds after launch, and again on every SIGUSR1.
    private func installSnapshotHook(path: String, quit: Bool) {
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
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true })
                ?? NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
              let content = window.contentView
        else {
            return
        }
        // The frame view includes the title bar
        let view = content.superview ?? content
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        do {
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        } catch {
            NSLog("foldcpy: could not write snapshot: \(error.localizedDescription)")
        }
    }
}
