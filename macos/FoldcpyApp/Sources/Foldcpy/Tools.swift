import Foundation

/// Locations of the external programs used by the app.
enum Tools {
    static let home = FileManager.default.homeDirectoryForCurrentUser.path

    static var searchPath: String {
        let extra = [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/Library/Android/sdk/platform-tools",
        ]
        let current = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
        return (extra + [current]).joined(separator: ":")
    }

    static func find(_ name: String, in dirs: [String]) -> String? {
        for dir in dirs {
            let path = "\(dir)/\(name)"
            if FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }
        return nil
    }

    static var adb: String? {
        find("adb", in: searchPath.split(separator: ":").map(String.init))
    }

    static var emulator: String? {
        find("emulator", in: ["\(home)/Library/Android/sdk/emulator"])
    }

    /// The engine (modified scrcpy) and its server, bundled in the app.
    /// When running outside a bundle (development), FOLDCPY_BUILD_DIR points
    /// to a meson build directory.
    static var engine: (bin: String, server: String, iconDir: String?)? {
        let fm = FileManager.default
        if let res = Bundle.main.resourcePath {
            let bin = "\(res)/foldcpy-bin"
            if fm.isExecutableFile(atPath: bin) {
                return (bin, "\(res)/scrcpy-server", res)
            }
        }
        if let dir = ProcessInfo.processInfo.environment["FOLDCPY_BUILD_DIR"] {
            let bin = "\(dir)/app/scrcpy"
            if fm.isExecutableFile(atPath: bin) {
                return (bin, "\(dir)/server/scrcpy-server", nil)
            }
        }
        return nil
    }

    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = searchPath
        if let adb {
            env["ADB"] = adb
        }
        if let engine {
            env["SCRCPY_SERVER_PATH"] = engine.server
            if let iconDir = engine.iconDir {
                env["SCRCPY_ICON_DIR"] = iconDir
            }
        }
        return env
    }

    struct Output {
        let status: Int32
        let text: String
    }

    /// Run a program to completion (off the main thread) and collect its
    /// output (stdout and stderr merged).
    static func run(_ path: String, _ args: [String]) async -> Output {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: path)
                process.arguments = args
                process.environment = environment
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                process.standardInput = FileHandle.nullDevice
                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: Output(status: -1, text: error.localizedDescription))
                    return
                }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                let text = String(data: data, encoding: .utf8) ?? ""
                continuation.resume(returning: Output(status: process.terminationStatus, text: text))
            }
        }
    }
}

/// A long-running child process whose output (stdout and stderr, in the
/// order they are written) is delivered line by line on the main queue.
final class LineProcess {
    private let process = Process()
    private let input = Pipe()
    private var buffer = Data()
    private let queue = DispatchQueue(label: "foldcpy.lineprocess")

    var onLine: ((String) -> Void)?
    /// Exit status, and whether the process was killed by a signal
    var onExit: ((Int32, Bool) -> Void)?

    var isRunning: Bool { process.isRunning }
    var pid: Int32 { process.processIdentifier }

    func start(_ path: String, _ args: [String]) throws {
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        process.environment = Tools.environment
        process.standardInput = input

        // A single pipe for both streams keeps the lines in arrival order
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            guard let self else { return }
            self.queue.async { self.consume(data) }
        }

        process.terminationHandler = { [weak self] p in
            let status = p.terminationStatus
            let signaled = p.terminationReason == .uncaughtSignal
            // After the lines already read (same serial queue, then main)
            self?.queue.asyncAfter(deadline: .now() + 0.05) {
                DispatchQueue.main.async { self?.onExit?(status, signaled) }
            }
        }

        try process.run()
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        var lines: [String] = []
        while let index = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer[buffer.startIndex..<index]
            buffer = Data(buffer[buffer.index(after: index)...])
            if let line = String(data: lineData, encoding: .utf8) {
                lines.append(line.trimmingCharacters(in: CharacterSet(charactersIn: "\r")))
            }
        }
        guard !lines.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            for line in lines {
                self?.onLine?(line)
            }
        }
    }

    func send(_ line: String) {
        guard process.isRunning, let data = (line + "\n").data(using: .utf8) else { return }
        do {
            try input.fileHandleForWriting.write(contentsOf: data)
        } catch {
            // The process has exited
        }
    }

    /// Close stdin (the engine and the logcat wrapper quit on EOF), and
    /// terminate the process if it is still there 2 seconds later.
    func stop() {
        guard process.isRunning else { return }
        try? input.fileHandleForWriting.close()
        let process = self.process
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
            if process.isRunning {
                process.terminate()
            }
        }
    }

    func terminate() {
        if process.isRunning {
            process.terminate()
        }
    }
}
