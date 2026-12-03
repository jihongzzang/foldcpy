import AppKit
import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    // Devices
    @Published var devices: [AdbDevice] = []
    @Published var selectedSerial: String?
    @Published var avds: [String] = []
    @Published var emulatorStarting = false

    // Fold screens
    @Published var presets: [Preset] = []
    @Published var selectedPresetID: String?
    @Published var cover = false
    /// Non-nil while a custom screen (not a preset) is displayed
    @Published var customScreen: Screen?

    // Custom size form (in dp)
    @Published var customWidthDp = "840"
    @Published var customHeightDp = "900"
    @Published var customDpi = "420"

    // Session
    @Published var running = false
    @Published var ready = false
    @Published var status = ""
    @Published var errorMessage: String?
    /// Remembered between launches
    @Published var packageName = UserDefaults.standard.string(forKey: "packageName") ?? "" {
        didSet { UserDefaults.standard.set(packageName, forKey: "packageName") }
    }

    // Captures
    @Published var captures: [Capture] = []
    @Published var captureProgress: String?

    // Logs
    @Published var logcatLines: [String] = []
    @Published var engineLines: [String] = []
    @Published var logcatRunning = false

    private var engine: LineProcess?
    private var logcat: LineProcess?
    private var pendingLogcat: [String] = []
    private var logcatFlushScheduled = false

    private var frameCount = 0
    private var screenshotResults: [String: Bool] = [:]
    private var captureDir: URL?
    private var cancelCaptureAll = false

    // MARK: - Derived state

    var selectedPreset: Preset? {
        presets.first { $0.id == selectedPresetID }
    }

    var currentScreen: Screen? {
        customScreen ?? selectedPreset?.screen(cover: cover)
    }

    var selectedDevice: AdbDevice? {
        devices.first { $0.serial == selectedSerial }
    }

    var canStart: Bool {
        !running && selectedDevice?.isReady == true && selectedPreset != nil && Tools.engine != nil
    }

    // MARK: - Startup

    func bootstrap() async {
        guard let engine = Tools.engine else {
            errorMessage = "엔진(foldcpy-bin)을 찾을 수 없습니다. macos/make-app.sh로 앱을 다시 만들어 주세요."
            return
        }
        let list = await Tools.run(engine.bin, ["--fold=list"])
        presets = Preset.parseList(list.text)
        if selectedPresetID == nil {
            selectedPresetID = presets.first { $0.id == "fold8" }?.id ?? presets.first?.id
        }
        if presets.isEmpty {
            errorMessage = "기종 목록을 읽지 못했습니다.\n\(list.text)"
        }
        await refreshDevices()
        await refreshAvds()
    }

    func refreshDevices() async {
        guard let adb = Tools.adb else {
            devices = []
            status = "adb가 없습니다. 터미널에서 brew install android-platform-tools 를 실행하세요."
            return
        }
        // Debug: FOLDCPY_FAKE_ADB_DEVICES replaces the output of "adb devices -l",
        // to look at the screens without a device or with an unauthorized one
        if let fake = ProcessInfo.processInfo.environment["FOLDCPY_FAKE_ADB_DEVICES"] {
            devices = AdbDevice.parseList(fake)
        } else {
            let out = await Tools.run(adb, ["devices", "-l"])
            devices = AdbDevice.parseList(out.text)
        }
        if selectedDevice == nil {
            selectedSerial = devices.first { $0.isReady }?.serial ?? devices.first?.serial
        }
        if !running {
            status = devices.isEmpty ? "연결된 기기가 없습니다." : ""
        }
    }

    func refreshAvds() async {
        guard let emulator = Tools.emulator else {
            avds = []
            return
        }
        let out = await Tools.run(emulator, ["-list-avds"])
        avds = out.text
            .split(separator: "\n")
            .map(String.init)
            .filter { !$0.isEmpty && !$0.contains(" ") && !$0.contains("|") }
    }

    func startEmulator(_ avd: String) {
        guard let emulator = Tools.emulator, let adb = Tools.adb, !emulatorStarting else { return }
        emulatorStarting = true
        status = "에뮬레이터를 켜는 중입니다. 1분쯤 걸릴 수 있습니다."

        let process = Process()
        process.executableURL = URL(fileURLWithPath: emulator)
        // The screen is displayed by foldcpy, so the emulator needs no window
        process.arguments = ["-avd", avd, "-no-window", "-no-audio", "-no-boot-anim"]
        process.environment = Tools.environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            emulatorStarting = false
            errorMessage = "에뮬레이터를 켜지 못했습니다: \(error.localizedDescription)"
            return
        }

        Task {
            // Wait until Android has booted (up to 3 minutes)
            for _ in 0..<90 {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                let out = await Tools.run(adb, ["shell", "getprop", "sys.boot_completed"])
                if out.text.trimmingCharacters(in: .whitespacesAndNewlines) == "1" {
                    break
                }
            }
            emulatorStarting = false
            await refreshDevices()
            if selectedDevice?.isReady != true {
                status = "에뮬레이터가 아직 준비되지 않았습니다. 잠시 뒤 새로고침을 눌러 주세요."
            }
        }
    }

    // MARK: - Session

    func start() {
        guard canStart, let tools = Tools.engine, let preset = selectedPreset, let serial = selectedSerial else {
            return
        }

        var args = [
            "--serial=\(serial)",
            "--fold=\(preset.id)",
            "--fold-control",
            "--no-audio",
            "--video-bit-rate=16M",
            "--window-x=40",
            "--window-y=60",
        ]
        if cover {
            args.append("--fold-cover")
        }
        let package = packageName.trimmingCharacters(in: .whitespaces)
        if !package.isEmpty {
            args.append("--start-app=\(package)")
        }

        let process = LineProcess()
        process.onLine = { [weak self] line in
            self?.handleEngineLine(line)
        }
        process.onExit = { [weak self] status in
            self?.engineExited(status)
        }

        engineLines.removeAll()
        customScreen = nil
        do {
            try process.start(tools.bin, args)
        } catch {
            errorMessage = "실행하지 못했습니다: \(error.localizedDescription)"
            return
        }
        engine = process
        running = true
        ready = false
        status = "폰에 연결하는 중입니다."
    }

    func stop() {
        cancelCaptureAll = true
        engine?.stop()
    }

    func shutdown() {
        engine?.terminate()
        logcat?.terminate()
    }

    private func engineExited(_ code: Int32) {
        let wasReady = ready
        engine = nil
        running = false
        ready = false
        captureProgress = nil
        if code != 0 && !wasReady {
            let detail = engineLines.suffix(4).joined(separator: "\n")
            errorMessage = "화면을 띄우지 못했습니다.\n\n\(detail)"
            status = "실행에 실패했습니다."
        } else {
            status = "종료했습니다."
        }
    }

    private func handleEngineLine(_ line: String) {
        guard line.hasPrefix("FOLDCPY ") else {
            engineLines.append(line)
            if engineLines.count > 1000 {
                engineLines.removeFirst(engineLines.count - 1000)
            }
            return
        }

        let fields = line.split(separator: " ").map(String.init)
        guard fields.count >= 2 else { return }
        switch fields[1] {
        case "ready":
            ready = true
            status = "실행 중입니다. 폰 화면 창에서 앱을 조작하세요."
        case "frame":
            frameCount += 1
        case "state":
            var values: [String: String] = [:]
            for field in fields.dropFirst(2) {
                let pair = field.split(separator: "=", maxSplits: 1).map(String.init)
                if pair.count == 2 {
                    values[pair[0]] = pair[1]
                }
            }
            // Keep the UI in sync when the state is changed with the keyboard
            // shortcuts in the phone window
            cover = values["cover"] == "1"
            if values["id"] == "custom" {
                customScreen = Screen(
                    width: Int(values["width"] ?? "") ?? 0,
                    height: Int(values["height"] ?? "") ?? 0,
                    dpi: Int(values["dpi"] ?? "") ?? 160
                )
            } else {
                customScreen = nil
                selectedPresetID = values["id"]
            }
        case "screenshot":
            // FOLDCPY screenshot <ok|error> <path>
            if fields.count >= 4 {
                let path = fields.dropFirst(3).joined(separator: " ")
                screenshotResults[path] = fields[2] == "ok"
            }
        default:
            break
        }
    }

    // MARK: - Fold controls

    func select(_ preset: Preset) {
        selectedPresetID = preset.id
        customScreen = nil
        if running {
            engine?.send("set \(preset.id) \(cover ? "cover" : "main")")
        }
    }

    func setCover(_ value: Bool) {
        cover = value
        customScreen = nil
        if running, let preset = selectedPreset {
            engine?.send("set \(preset.id) \(value ? "cover" : "main")")
        }
    }

    func applyCustom() {
        guard let wDp = Int(customWidthDp), let hDp = Int(customHeightDp), let dpi = Int(customDpi),
              wDp > 0, hDp > 0, (72...1000).contains(dpi)
        else {
            errorMessage = "너비·높이(dp)와 밀도(dpi)를 숫자로 입력해 주세요. 밀도는 72~1000 사이입니다."
            return
        }
        let width = wDp * dpi / 160
        let height = hDp * dpi / 160
        guard width <= 8000, height <= 8000 else {
            errorMessage = "화면이 너무 큽니다. 픽셀 기준 8000 이하가 되도록 줄여 주세요."
            return
        }
        guard running else {
            errorMessage = "먼저 시작을 눌러 폰 화면을 띄워 주세요."
            return
        }
        engine?.send("size \(width)x\(height)/\(dpi)")
    }

    // MARK: - Captures

    private func ensureCaptureDir() -> URL? {
        if let captureDir {
            return captureDir
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        let dir = pictures.appendingPathComponent("Foldcpy/\(formatter.string(from: Date()))")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            errorMessage = "캡처 폴더를 만들지 못했습니다: \(error.localizedDescription)"
            return nil
        }
        captureDir = dir
        return dir
    }

    private func sleep(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    /// Save the frame currently displayed, and add it to the gallery.
    @discardableResult
    private func takeCapture(deviceLabel: String, stateLabel: String, screen: Screen) async -> Bool {
        guard let dir = ensureCaptureDir() else { return false }
        let index = String(format: "%02d", captures.count + 1)
        let safe = "\(deviceLabel) \(stateLabel)".replacingOccurrences(of: "/", with: "-")
        let url = dir.appendingPathComponent("\(index) \(safe).png")
        let path = url.path

        screenshotResults[path] = nil
        engine?.send("screenshot \(path)")
        var result: Bool?
        for _ in 0..<50 {
            await sleep(0.1)
            if let r = screenshotResults[path] {
                result = r
                break
            }
            if !running { break }
        }
        guard result == true, let image = NSImage(contentsOf: url) else {
            return false
        }
        let rep = image.representations.first
        let pixelSize = CGSize(width: rep?.pixelsWide ?? Int(image.size.width),
                               height: rep?.pixelsHigh ?? Int(image.size.height))
        captures.append(Capture(deviceLabel: deviceLabel, stateLabel: stateLabel, screen: screen,
                                url: url, image: image, pixelSize: pixelSize))
        return true
    }

    func captureCurrent() {
        guard ready, captureProgress == nil, let screen = currentScreen else { return }
        let device = customScreen == nil ? (selectedPreset?.label ?? "") : "직접 지정"
        let state = customScreen == nil ? (cover ? "접힘" : "펼침") : screen.dpText
        Task {
            captureProgress = "캡처하는 중"
            let ok = await takeCapture(deviceLabel: device, stateLabel: state, screen: screen)
            captureProgress = nil
            if !ok {
                errorMessage = "캡처하지 못했습니다. 폰 화면 창에 화면이 보이는지 확인해 주세요."
            }
        }
    }

    /// Capture the current app screen on every device, folded and unfolded.
    func captureAll() {
        guard ready, captureProgress == nil else { return }
        let original = (preset: selectedPreset, cover: cover, custom: customScreen)
        cancelCaptureAll = false

        Task {
            var failed: [String] = []
            let total = presets.count * 2
            var done = 0
            var lastScreen = currentScreen

            for preset in presets {
                for isCover in [false, true] {
                    if cancelCaptureAll || !running { break }
                    done += 1
                    let state = isCover ? "접힘" : "펼침"
                    captureProgress = "\(preset.label) \(state) (\(done)/\(total))"

                    let target = preset.screen(cover: isCover)
                    let before = frameCount
                    engine?.send("set \(preset.id) \(isCover ? "cover" : "main")")
                    if target != lastScreen {
                        // Wait for the video to switch to the new screen size
                        for _ in 0..<60 {
                            await sleep(0.1)
                            if frameCount != before || !running { break }
                        }
                    }
                    lastScreen = target
                    // Let the app lay out and draw at the new size
                    await sleep(1.5)

                    let ok = await takeCapture(deviceLabel: preset.label, stateLabel: state, screen: target)
                    if !ok {
                        failed.append("\(preset.label) \(state)")
                    }
                }
            }

            if running {
                if let custom = original.custom {
                    engine?.send("size \(custom.width)x\(custom.height)/\(custom.dpi)")
                } else if let preset = original.preset {
                    engine?.send("set \(preset.id) \(original.cover ? "cover" : "main")")
                }
            }
            captureProgress = nil
            if !failed.isEmpty {
                errorMessage = "다음 화면은 캡처하지 못했습니다:\n" + failed.joined(separator: "\n")
            }
        }
    }

    func cancelCapture() {
        cancelCaptureAll = true
    }

    func clearCaptures() {
        captures.removeAll()
        captureDir = nil
    }

    func revealCaptures() {
        if let captureDir {
            NSWorkspace.shared.open(captureDir)
        }
    }

    // MARK: - APK

    func installAPK(_ url: URL) {
        guard let adb = Tools.adb, let serial = selectedSerial, selectedDevice?.isReady == true else {
            errorMessage = "APK를 설치할 기기가 연결되어 있지 않습니다."
            return
        }
        status = "\(url.lastPathComponent) 설치 중입니다."
        Task {
            let out = await Tools.run(adb, ["-s", serial, "install", "-r", url.path])
            if out.status == 0 && out.text.contains("Success") {
                status = "\(url.lastPathComponent) 설치를 마쳤습니다."
            } else {
                status = "설치에 실패했습니다."
                errorMessage = "APK를 설치하지 못했습니다.\n\n\(out.text.suffix(400))"
            }
        }
    }

    func chooseAPK() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "apk")].compactMap { $0 }
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            installAPK(url)
        }
    }

    // MARK: - Logcat

    func toggleLogcat() {
        if let logcat {
            logcat.terminate()
            self.logcat = nil
            logcatRunning = false
            return
        }
        guard let adb = Tools.adb, let serial = selectedSerial, selectedDevice?.isReady == true else {
            errorMessage = "로그를 읽을 기기가 연결되어 있지 않습니다."
            return
        }
        let process = LineProcess()
        process.onLine = { [weak self] line in
            self?.appendLogcat(line)
        }
        process.onExit = { [weak self] _ in
            self?.logcat = nil
            self?.logcatRunning = false
        }
        do {
            try process.start(adb, ["-s", serial, "logcat", "-v", "time", "-T", "1"])
        } catch {
            errorMessage = "로그를 읽지 못했습니다: \(error.localizedDescription)"
            return
        }
        logcat = process
        logcatRunning = true
    }

    private func appendLogcat(_ line: String) {
        pendingLogcat.append(line)
        guard !logcatFlushScheduled else { return }
        logcatFlushScheduled = true
        // Publish in batches: logcat can produce hundreds of lines per second
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            self.logcatFlushScheduled = false
            self.logcatLines.append(contentsOf: self.pendingLogcat)
            self.pendingLogcat.removeAll()
            if self.logcatLines.count > 3000 {
                self.logcatLines.removeFirst(self.logcatLines.count - 3000)
            }
        }
    }

    func clearLogcat() {
        logcatLines.removeAll()
    }
}
