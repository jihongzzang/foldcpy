import AppKit
import Foundation
import SwiftUI

enum MainTab: Hashable {
    case screen
    case compare
    case log
}

enum SidebarSection: Hashable {
    case custom
    case app
}

/// A non-blocking message, shown above the bottom bar.
struct Notice: Identifiable, Equatable {
    enum Kind {
        case info
        case success
        case progress
        case warning
    }

    let id = UUID()
    let kind: Kind
    let text: String
}

struct CaptureProgress: Equatable {
    var title: String
    var done = 0
    var total = 0
    /// Estimated remaining time, for a run over several screens
    var remaining: Int?

    var fraction: Double? {
        total > 0 ? Double(done) / Double(total) : nil
    }

    var remainingText: String? {
        guard let remaining else { return nil }
        if remaining >= 60 {
            let seconds = remaining % 60
            return seconds == 0 ? "약 \(remaining / 60)분 남음" : "약 \(remaining / 60)분 \(seconds)초 남음"
        }
        return "약 \(max(remaining, 1))초 남음"
    }
}

/// The result of the custom size form.
enum CustomSize: Equatable {
    /// The screen to request; exact is false when no pixel size gives the
    /// typed dp size at this density
    case valid(Screen, exact: Bool)
    case invalid(String)
}

/// The state of the session, for the status dot of the bottom bar.
enum StatusLevel {
    case idle
    case ready
    case busy
    case running
    case problem
}

@MainActor
final class AppState: ObservableObject {
    // Devices
    @Published var devices: [AdbDevice] = []
    @Published var selectedSerial: String?
    @Published var avds: [String] = []
    @Published var emulatorStarting = false

    // Fold screens
    @Published var presets: [Preset] = []
    @Published var selectedPresetID: String? {
        didSet {
            if selectedPresetID != oldValue {
                focusGallery(on: selectedPresetID)
            }
        }
    }
    @Published var cover = false
    /// Non-nil while a custom screen (not a preset) is displayed
    @Published var customScreen: Screen?
    /// The display reported by the engine ("FOLDCPY state")
    @Published private(set) var liveScreen: Screen?
    /// The size of the video reported by the engine ("FOLDCPY frame")
    @Published private(set) var frameSize: CGSize?

    // Custom size form (in dp)
    @Published var customWidthDp = "840"
    @Published var customHeightDp = "900"
    @Published var customDpi = "420"

    // Session
    @Published var running = false
    @Published var ready = false
    /// Why the last session ended (shown while stopped)
    @Published private(set) var exitMessage: String?
    @Published private(set) var exitWasProblem = false
    /// Blocking error (alert)
    @Published var errorMessage: String?
    /// Transient or persistent non-blocking message
    @Published var notice: Notice?
    /// Remembered between launches
    @Published var packageName = UserDefaults.standard.string(forKey: "packageName") ?? "" {
        didSet { UserDefaults.standard.set(packageName, forKey: "packageName") }
    }
    /// Resize the device's own display instead of a virtual one
    /// (`--fold-physical`). Applies from the next start.
    @Published private(set) var physicalScreen = UserDefaults.standard.bool(forKey: "physicalScreen") {
        didSet { UserDefaults.standard.set(physicalScreen, forKey: "physicalScreen") }
    }
    /// Show the phone screen in its own window (the engine's SDL window)
    /// instead of the main window. Applies from the next start.
    @Published private(set) var separateWindow = UserDefaults.standard.bool(forKey: "separateWindow") {
        didSet { UserDefaults.standard.set(separateWindow, forKey: "separateWindow") }
    }
    /// The phone screen view has the keyboard focus
    @Published var phoneFocused = false
    /// The phone screen view has received a frame
    @Published private(set) var phoneHasFrame = false
    /// Path of the frame file of the session (--fold-embed), nil when the
    /// phone screen is in its own window
    @Published private(set) var embedPath: String?
    /// Debug: FOLDCPY_FAKE_FRAME shows a frame file without an engine
    @Published private(set) var fakeFrame = false
    /// Devices whose display size or density is overridden ("wm size" shows
    /// an "Override size"), checked when the device list is refreshed
    @Published private(set) var overriddenSerials: Set<String> = []
    /// "wm size reset" etc. is running
    @Published private(set) var resettingScreen = false

    // Captures
    @Published var captures: [Capture] = [] {
        didSet { validateCaptureDetail() }
    }
    @Published var captureProgress: CaptureProgress?
    /// The capture shown large over the gallery (nil: the gallery)
    @Published var captureDetail: CaptureDetail?
    /// The device whose cards the gallery highlights. It follows the device
    /// list, and the detail view while running (where choosing a device
    /// would change the phone screen).
    @Published var galleryFocusID: String?
    /// Size of the gallery relative to "every capture fits in the window"
    @Published var galleryZoom = 1.0
    static let galleryZooms = [1.0, 1.5, 2.0, 3.0, 4.0]

    // Logs
    @Published var logcatLines: [String] = []
    @Published var engineLines: [String] = []
    @Published var logcatRunning = false

    // Window
    @Published var searchText = ""
    @Published var mainTab: MainTab = UserDefaults.standard.bool(forKey: "separateWindow") ? .compare : .screen
    @Published var showActions = false
    /// The shortcut help over the window (Cmd+/)
    @Published var showShortcuts = ProcessInfo.processInfo.environment["FOLDCPY_SHOW_SHORTCUTS"] == "1"
    @Published var expandedSection: SidebarSection?
    private var adbMissing = false

    /// The search field, to give it the keyboard focus
    weak var searchField: NSTextField?

    private var engine: LineProcess?
    private var frameReader: FrameReader?
    private weak var phoneView: PhoneScreenNSView?
    private var logcat: LineProcess?
    private var pendingLogcat: [String] = []
    private var logcatFlushScheduled = false

    private var stopRequested = false
    private var stateSeq = 0
    private var frameSeq = 0
    /// When the content of the phone window is expected to be settled
    private var settleAt = Date.distantPast
    private var screenshotResults: [String: Bool] = [:]
    private var captureDir: URL?
    /// The folder last loaded with "캡처 폴더 불러오기" (only read, never written)
    private var loadedCaptureDir: URL?
    private var cancelCaptureAll = false

    /// Fixed delays before a screenshot (there is no "content settled" event):
    /// the new layout is drawn about 0.7s after a switch, and scroll bars fade
    /// out up to 2-3 seconds later.
    private static let settleAfterFrame = 2.5
    private static let settleAfterState = 3.0
    /// Typical time for one screen of a capture-all run
    private static let secondsPerScreen = 3.3

    // MARK: - Derived state

    var selectedPreset: Preset? {
        presets.first { $0.id == selectedPresetID }
    }

    var currentScreen: Screen? {
        if let liveScreen, ready {
            return liveScreen
        }
        return customScreen ?? selectedPreset?.screen(cover: cover)
    }

    /// The video is smaller than the display (the encoder of the device cannot
    /// handle this screen): only the image resolution is lower.
    var videoDownscaled: CGSize? {
        guard ready, let frameSize, let screen = liveScreen else { return nil }
        let long = max(screen.width, screen.height)
        let short = min(screen.width, screen.height)
        let frameLong = Int(max(frameSize.width, frameSize.height))
        let frameShort = Int(min(frameSize.width, frameSize.height))
        return frameLong < long - 2 || frameShort < short - 2 ? frameSize : nil
    }

    var selectedDevice: AdbDevice? {
        devices.first { $0.serial == selectedSerial }
    }

    var hasReadyDevice: Bool {
        devices.contains { $0.isReady }
    }

    var canStart: Bool {
        !running && !resettingScreen && selectedDevice?.isReady == true && selectedPreset != nil && Tools.engine != nil
    }

    var busy: Bool { captureProgress != nil }

    var canCapture: Bool { ready && !busy }

    /// Where the phone screen is, for the messages
    var phoneScreenName: String {
        embedPath != nil || (!running && !separateWindow) ? "화면 탭" : "폰 화면 창"
    }

    /// The device and fold state of the current screen.
    var currentScreenTitle: String {
        if customScreen != nil {
            return "직접 지정"
        }
        let name = selectedPreset?.label ?? ""
        return "\(name) · \(cover ? "접힘" : "펼침")"
    }

    /// The devices matching the search field.
    var filteredPresets: [Preset] {
        let words = searchText.lowercased().split(separator: " ")
        guard !words.isEmpty else { return presets }
        return presets.filter { preset in
            let names = [
                preset.label, preset.id,
                preset.verified ? "" : "추정",
                // Typed with the Korean keyboard
                preset.label.replacingOccurrences(of: "Galaxy", with: "갤럭시")
                    .replacingOccurrences(of: "Fold", with: "폴드")
                    .replacingOccurrences(of: "Ultra", with: "울트라"),
            ].joined(separator: " ").lowercased()
            let compactNames = names.replacingOccurrences(of: " ", with: "")
            // Sizes ("933x704", "2448"): only for a query long enough not to
            // match every device by accident
            let sizes = [preset.main, preset.cover]
                .flatMap { [$0.pixelText, $0.dpText] }
                .joined(separator: " ")
            return words.allSatisfy { word in
                names.contains(word) || compactNames.contains(word)
                    || (word.count >= 3 && sizes.contains(word.replacingOccurrences(of: "x", with: "×")))
            }
        }
    }

    /// The device Enter switches to: the first search result, when the
    /// selected device is not one of the results.
    var enterTarget: Preset? {
        guard !searchText.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let results = filteredPresets
        if customScreen == nil, results.contains(where: { $0.id == selectedPresetID }) {
            return nil
        }
        return results.first
    }

    var statusLevel: StatusLevel {
        if running {
            return ready ? (busy ? .busy : .running) : .busy
        }
        if exitMessage != nil {
            return exitWasProblem ? .problem : .idle
        }
        if emulatorStarting {
            return .busy
        }
        return canStart ? .ready : .problem
    }

    /// Short text for the bottom bar: the state of the session only.
    /// Transient messages go to `notice`.
    var statusText: String {
        if running {
            if !ready {
                return "폰에 연결하는 중입니다…"
            }
            if let progress = captureProgress {
                var text = progress.title
                if progress.total > 0 {
                    text += " (\(progress.done)/\(progress.total))"
                }
                if let remaining = progress.remainingText {
                    text += " · \(remaining)"
                }
                return text
            }
            return embedPath != nil
                ? "실행 중 · 화면을 클릭해 앱을 조작하세요"
                : "실행 중 · 폰 화면 창에서 앱을 조작하세요"
        }
        if let exitMessage {
            return exitMessage
        }
        if Tools.engine == nil {
            return "엔진을 찾을 수 없습니다"
        }
        if adbMissing {
            return "adb가 없습니다"
        }
        if emulatorStarting {
            return "에뮬레이터를 켜는 중입니다. 1분쯤 걸릴 수 있습니다."
        }
        if devices.isEmpty {
            return "연결된 기기가 없습니다"
        }
        guard let device = selectedDevice, device.isReady else {
            return devices.contains { $0.state == "unauthorized" }
                ? "폰에서 USB 디버깅을 허용해 주세요"
                : "기기가 준비되지 않았습니다"
        }
        return "준비됨 · \(device.model.isEmpty ? device.serial : device.model)"
    }

    // MARK: - Notices

    func show(_ kind: Notice.Kind, _ text: String) {
        let notice = Notice(kind: kind, text: text)
        self.notice = notice
        if kind == .info || kind == .success {
            // Information goes away by itself; warnings stay until closed
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
                if self?.notice?.id == notice.id {
                    self?.notice = nil
                }
            }
        }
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
        // Debug: FOLDCPY_LOAD_CAPTURES loads a capture folder at launch
        // Debug: FOLDCPY_FAKE_FRAME shows a frame file (the format of
        // --fold-embed) in the screen tab without an engine; the input
        // commands are written to the engine log
        if let path = ProcessInfo.processInfo.environment["FOLDCPY_FAKE_FRAME"], !path.isEmpty {
            fakeFrame = true
            startFrameReader(path: path)
            mainTab = .screen
        }
        if let path = ProcessInfo.processInfo.environment["FOLDCPY_LOAD_CAPTURES"], !path.isEmpty {
            loadCaptures(from: URL(fileURLWithPath: path))
            // FOLDCPY_GALLERY_ZOOM: one of galleryZooms, to see a zoomed gallery
            if let zoom = ProcessInfo.processInfo.environment["FOLDCPY_GALLERY_ZOOM"].flatMap(Double.init),
               Self.galleryZooms.contains(zoom) {
                galleryZoom = zoom
            }
            // FOLDCPY_CAPTURE_DETAIL: <preset id> or "custom", to see the
            // detail view of a capture
            if let id = ProcessInfo.processInfo.environment["FOLDCPY_CAPTURE_DETAIL"],
               let capture = captures.first(where: { id == "custom" ? $0.presetID == nil : $0.presetID == id }) {
                openCaptureDetail(capture)
            }
        }
        // FOLDCPY_SELECT_PRESET: select a device of the list 2 seconds after
        // launch (after FOLDCPY_WINDOW_SIZE), like a click: to see the
        // highlighted cards and the scrolling to them, or a switch while
        // running
        if let id = ProcessInfo.processInfo.environment["FOLDCPY_SELECT_PRESET"],
           let preset = presets.first(where: { $0.id == id }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                self?.select(preset)
            }
        }
        await refreshDevices()
        await refreshAvds()
        if !hasReadyDevice {
            // What to do next is explained there
            expandedSection = .app
        }
        // Debug: FOLDCPY_AUTOSTART=<serial> starts on this device at launch
        // (like the start button)
        if let serial = ProcessInfo.processInfo.environment["FOLDCPY_AUTOSTART"], !serial.isEmpty {
            if devices.contains(where: { $0.serial == serial }) {
                selectedSerial = serial
                start()
            } else {
                errorMessage = "FOLDCPY_AUTOSTART: 기기 \(serial)이(가) 연결되어 있지 않습니다."
            }
        }
    }

    func refreshDevices() async {
        guard let adb = Tools.adb else {
            devices = []
            adbMissing = true
            show(.warning, "adb가 없습니다. 터미널에서 brew install android-platform-tools 를 실행하세요.")
            return
        }
        adbMissing = false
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
        await checkScreenOverrides(adb)
    }

    // MARK: - Physical screen

    var selectedScreenOverridden: Bool {
        selectedSerial.map { overriddenSerials.contains($0) } ?? false
    }

    var canResetScreen: Bool {
        !running && !resettingScreen && selectedDevice?.isReady == true && !adbMissing
    }

    /// Whether the display of each ready device has been resized, e.g. by a
    /// physical screen session that did not restore it (reboot, crash).
    /// Not while running: the engine changes the display on purpose.
    private func checkScreenOverrides(_ adb: String) async {
        guard !running else { return }
        let before = selectedScreenOverridden
        var found: Set<String> = []
        // Debug: FOLDCPY_FAKE_SCREEN_OVERRIDE marks every ready device as resized
        let fake = ProcessInfo.processInfo.environment["FOLDCPY_FAKE_SCREEN_OVERRIDE"] != nil
        for device in devices where device.isReady {
            if fake {
                found.insert(device.serial)
                continue
            }
            let size = await Tools.run(adb, ["-s", device.serial, "shell", "wm", "size"])
            let density = await Tools.run(adb, ["-s", device.serial, "shell", "wm", "density"])
            if size.text.contains("Override size") || density.text.contains("Override density") {
                found.insert(device.serial)
            }
        }
        guard !running else { return }
        overriddenSerials = found
        if selectedScreenOverridden && !before {
            // The reset button is there
            expandedSection = .app
            show(.warning, "폰 화면 크기가 바뀌어 있습니다. 앱 · 기기에서 ‘폰 화면 원래대로’를 누르세요.")
        }
    }

    /// Undo the size and density overrides of the selected device, for when
    /// a physical screen session could not restore them. Also forgets the
    /// values saved by the engine, so that the next session does not
    /// restore stale ones.
    func resetPhysicalScreen() {
        guard canResetScreen, let adb = Tools.adb, let serial = selectedSerial else { return }
        resettingScreen = true
        show(.progress, "폰 화면을 원래대로 돌리는 중입니다.")
        Task {
            defer { resettingScreen = false }
            var failures: [String] = []
            let commands: [[String]] = [
                ["wm", "size", "reset"],
                ["wm", "density", "reset"],
                ["rm", "-f", "/data/local/tmp/foldcpy-physical-restore.txt"],
            ]
            for command in commands {
                let out = await Tools.run(adb, ["-s", serial, "shell"] + command)
                if out.status != 0 {
                    let text = out.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    failures.append(command.joined(separator: " ") + (text.isEmpty ? "" : ": \(text.suffix(200))"))
                }
            }
            if notice?.kind == .progress {
                notice = nil
            }
            if failures.isEmpty {
                overriddenSerials.remove(serial)
                show(.success, "폰 화면 크기와 밀도를 원래대로 돌렸습니다.")
            } else {
                errorMessage = "폰 화면을 원래대로 돌리지 못했습니다. 폰 연결을 확인한 뒤 다시 눌러 주세요.\n\n"
                    + failures.joined(separator: "\n")
            }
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
        exitMessage = nil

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
                show(.warning, "에뮬레이터가 아직 준비되지 않았습니다. 잠시 뒤 새로고침을 눌러 주세요.")
            }
        }
    }

    // MARK: - Session

    /// The mode is chosen at start: the engine changes the device's display
    /// for the whole session and restores it on exit.
    func setPhysicalScreen(_ on: Bool) {
        guard !running else { return }
        physicalScreen = on
    }

    func setSeparateWindow(_ on: Bool) {
        guard !running else { return }
        separateWindow = on
        if on && mainTab == .screen {
            mainTab = .compare
        } else if !on && mainTab == .compare && captures.isEmpty {
            mainTab = .screen
        }
    }

    // MARK: - Phone screen

    /// The phone screen is shown in the screen tab.
    var screenTabShowsPhone: Bool {
        (running && embedPath != nil) || fakeFrame
    }

    /// Mouse and keyboard of the screen tab go to the phone.
    var phoneInputEnabled: Bool {
        fakeFrame || (running && ready && embedPath != nil && !busy)
    }

    private func startFrameReader(path: String) {
        let reader = FrameReader(path: path)
        reader.onFrame = { [weak self, weak reader] surface, width, height in
            guard let self, let reader, self.frameReader === reader else { return }
            if !self.phoneHasFrame {
                self.phoneHasFrame = true
            }
            self.phoneView?.show(surface, width: width, height: height)
        }
        frameReader = reader
        embedPath = path
        phoneHasFrame = false
        reader.start()
        if phoneView != nil {
            reader.setActive(true)
        }
    }

    private func stopFrameReader() {
        frameReader?.stop()
        frameReader = nil
        if let path = embedPath, !fakeFrame {
            // Normally deleted by the engine
            try? FileManager.default.removeItem(atPath: path)
        }
        embedPath = nil
        phoneHasFrame = false
        phoneView?.clear()
    }

    func attachPhoneView(_ view: PhoneScreenNSView) {
        phoneView = view
        frameReader?.setActive(true)
    }

    func detachPhoneView(_ view: PhoneScreenNSView) {
        guard phoneView === view else { return }
        phoneView = nil
        phoneFocused = false
        frameReader?.setActive(false)
        // The next view gets the current frame again
        phoneHasFrame = false
    }

    /// Mouse and keyboard of the phone screen view.
    func sendPhoneInput(_ input: PhoneInput) {
        guard phoneInputEnabled else { return }
        let command = input.command
        if fakeFrame && !running {
            NSLog("foldcpy: input: %@", command)
            engineLines.append("> \(command)")
            return
        }
        // One command per line: no line break in the text
        guard !command.contains("\n"), !command.contains("\r") else { return }
        engine?.send(command)
    }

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
        ]
        // The engine writes the frames to a file shown by the screen tab,
        // and opens no window
        let embed = separateWindow ? nil
            : (NSTemporaryDirectory() as NSString).appendingPathComponent("foldcpy-\(UUID().uuidString).frame")
        if let embed {
            args.append("--fold-embed=\(embed)")
        } else {
            args += ["--window-x=40", "--window-y=60"]
        }
        if cover {
            args.append("--fold-cover")
        }
        if physicalScreen {
            args.append("--fold-physical")
        }
        let package = packageName.trimmingCharacters(in: .whitespaces)
        if !package.isEmpty {
            args.append("--start-app=\(package)")
        }

        let process = LineProcess()
        process.onLine = { [weak self] line in
            self?.handleEngineLine(line)
        }
        process.onExit = { [weak self] status, signaled in
            self?.engineExited(status, signaled: signaled)
        }

        engineLines.removeAll()
        customScreen = nil
        liveScreen = nil
        frameSize = nil
        do {
            try process.start(tools.bin, args)
        } catch {
            errorMessage = "실행하지 못했습니다: \(error.localizedDescription)"
            return
        }
        engine = process
        running = true
        ready = false
        stopRequested = false
        exitMessage = nil
        if fakeFrame {
            fakeFrame = false
            stopFrameReader()
        }
        if let embed {
            startFrameReader(path: embed)
            mainTab = .screen
        }
        if notice?.kind == .warning {
            notice = nil
        }
    }

    func stop() {
        guard running else { return }
        stopRequested = true
        cancelCaptureAll = true
        engine?.stop()
    }

    func toggleRun() {
        if running {
            stop()
        } else {
            start()
        }
    }

    func shutdown() {
        engine?.terminate()
        logcat?.terminate()
        stopFrameReader()
    }

    private func engineExited(_ code: Int32, signaled: Bool) {
        let wasReady = ready
        engine = nil
        running = false
        ready = false
        captureProgress = nil
        liveScreen = nil
        frameSize = nil
        let wasEmbedded = embedPath != nil
        stopFrameReader()

        if stopRequested || (code == 0 && !signaled) {
            // Stop button, or the phone window was closed by the user
            exitMessage = "종료했습니다."
            exitWasProblem = false
        } else if !wasReady {
            let detail = engineLines.suffix(4).joined(separator: "\n")
            if wasEmbedded && engineLines.contains(where: { $0.contains("fold-embed") }) {
                errorMessage = "이 엔진은 폰 화면을 앱 창에 띄우지 못합니다. 엔진을 다시 빌드하거나, "
                    + "앱 · 기기에서 ‘폰 화면을 별도 창으로’를 켠 뒤 시작하세요.\n\n\(detail)"
            } else {
                errorMessage = "화면을 띄우지 못했습니다.\n\n\(detail)"
            }
            exitMessage = "실행에 실패했습니다."
            exitWasProblem = true
        } else {
            exitMessage = "폰 화면이 예기치 않게 닫혔습니다."
            exitWasProblem = true
            show(.warning, "폰 화면이 예기치 않게 닫혔습니다. 케이블이 빠졌거나 기기가 꺼졌을 수 있습니다. "
                + "기기 연결을 확인한 뒤 시작을 다시 눌러 주세요. 자세한 내용은 로그 › 엔진에 있습니다.")
            Task { await refreshDevices() }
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

        let body = line.dropFirst("FOLDCPY ".count)
        let event = body.split(separator: " ", maxSplits: 1).map(String.init)
        guard let name = event.first else { return }
        let argument = event.count > 1 ? event[1] : ""

        switch name {
        case "ready":
            ready = true
        case "frame":
            // FOLDCPY frame <w>x<h>
            let size = argument.split(separator: "x").compactMap { Int($0) }
            if size.count == 2 {
                frameSize = CGSize(width: size[0], height: size[1])
            }
            frameSeq += 1
            settleAt = max(settleAt, Date().addingTimeInterval(Self.settleAfterFrame))
        case "state":
            handleState(argument)
        case "screenshot":
            // FOLDCPY screenshot <ok|error> <path>
            let fields = argument.split(separator: " ", maxSplits: 1).map(String.init)
            if fields.count == 2 {
                screenshotResults[fields[1]] = fields[0] == "ok"
            }
        case "app-started":
            break
        case "app-not-found":
            show(.warning, "‘\(argument)’ 앱을 기기에서 찾지 못했습니다. \(phoneScreenName)에는 홈 화면이 떠 있습니다. "
                + "패키지 이름이 맞는지(예: com.example.app), 앱이 설치되어 있는지 확인해 주세요.")
        case "app-failed":
            show(.warning, "‘\(argument)’ 앱은 설치되어 있지만 열지 못했습니다(실행 화면이 없는 앱일 수 있습니다). "
                + "\(phoneScreenName)에는 홈 화면이 떠 있습니다. 패키지 이름을 확인해 주세요.")
        default:
            break
        }
    }

    /// FOLDCPY state id=<id> cover=<0|1> width=<w> height=<h> dpi=<dpi>
    private func handleState(_ argument: String) {
        var values: [String: String] = [:]
        for field in argument.split(separator: " ") {
            let pair = field.split(separator: "=", maxSplits: 1).map(String.init)
            if pair.count == 2 {
                values[pair[0]] = pair[1]
            }
        }
        guard let width = Int(values["width"] ?? ""), let height = Int(values["height"] ?? ""),
              let dpi = Int(values["dpi"] ?? "")
        else {
            return
        }
        let screen = Screen(width: width, height: height, dpi: dpi)
        let isCustom = values["id"] == "custom"
        let sameScreen = screen == liveScreen && isCustom == (customScreen != nil)
            && (isCustom || values["id"] == selectedPresetID)

        // Keep the UI in sync when the state is changed with the keyboard
        // shortcuts in the phone window
        cover = values["cover"] == "1"
        if isCustom {
            customScreen = screen
        } else {
            customScreen = nil
            selectedPresetID = values["id"]
        }
        liveScreen = screen
        stateSeq += 1
        if !sameScreen {
            // The app lays out again (a "frame" event follows if the video
            // size changes)
            settleAt = max(settleAt, Date().addingTimeInterval(Self.settleAfterState))
        }
    }

    // MARK: - Fold controls

    func select(_ preset: Preset) {
        guard !busy else { return }
        selectedPresetID = preset.id
        customScreen = nil
        // Also when the device was already selected: the highlight may have
        // moved with the detail view
        focusGallery(on: preset.id)
        if running {
            engine?.send("set \(preset.id) \(cover ? "cover" : "main")")
        }
    }

    func setCover(_ value: Bool) {
        guard !busy, let preset = selectedPreset else { return }
        cover = value
        customScreen = nil
        if running {
            engine?.send("set \(preset.id) \(value ? "cover" : "main")")
        }
    }

    func toggleFold() {
        setCover(!cover)
    }

    /// Select the previous/next device of the whole list (like Cmd+[ and
    /// Cmd+] in the phone window).
    func stepPreset(_ delta: Int) {
        guard !presets.isEmpty else { return }
        let index = presets.firstIndex { $0.id == selectedPresetID } ?? 0
        let next = (index + delta + presets.count) % presets.count
        select(presets[next])
    }

    /// Move the selection among the search results (arrow keys).
    func moveSelection(_ delta: Int) {
        let results = filteredPresets
        guard !results.isEmpty, !busy else { return }
        guard customScreen == nil, let index = results.firstIndex(where: { $0.id == selectedPresetID }) else {
            select(delta > 0 ? results[0] : results[results.count - 1])
            return
        }
        let next = min(max(index + delta, 0), results.count - 1)
        if next != index {
            select(results[next])
        }
    }

    /// Enter: switch to the search result, and start if not started.
    func submit() {
        if let target = enterTarget {
            select(target)
        }
        if !searchText.isEmpty {
            searchText = ""
        }
        if !running {
            start()
        }
    }

    func focusSearch() {
        guard let field = searchField, let window = field.window else { return }
        window.makeFirstResponder(field)
    }

    /// The screen described by the custom size form.
    var customSize: CustomSize {
        guard let wDp = Int(customWidthDp.trimmingCharacters(in: .whitespaces)),
              let hDp = Int(customHeightDp.trimmingCharacters(in: .whitespaces)),
              let dpi = Int(customDpi.trimmingCharacters(in: .whitespaces)),
              wDp > 0, hDp > 0
        else {
            return .invalid("너비·높이(dp)와 밀도(dpi)를 숫자로 입력해 주세요.")
        }
        // Same limits as the engine, which ignores an out-of-range size
        guard (72...1000).contains(dpi) else {
            return .invalid("밀도는 72~1000 dpi 사이여야 합니다.")
        }
        guard wDp <= 20000, hDp <= 20000 else {
            return .invalid("화면이 너무 큽니다. 픽셀 기준 100~8000 사이여야 합니다.")
        }
        let screen = Screen(width: Screen.px(dp: wDp, dpi: dpi), height: Screen.px(dp: hDp, dpi: dpi), dpi: dpi)
        guard (100...8000).contains(screen.width), (100...8000).contains(screen.height) else {
            return .invalid("\(screen.pixelText) px가 됩니다. 너비와 높이는 픽셀 기준 100~8000 사이여야 합니다.")
        }
        return .valid(screen, exact: screen.dpWidth == wDp && screen.dpHeight == hDp)
    }

    func applyCustom() {
        guard running, !busy, case .valid(let screen, _) = customSize else { return }
        engine?.send("size \(screen.width)x\(screen.height)/\(screen.dpi)")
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

    private var captureInterrupted: Bool {
        cancelCaptureAll || !running
    }

    /// Wait until the condition is true. Return false on timeout, or if the
    /// capture is cancelled or the session stopped.
    private func wait(upTo seconds: Double, until condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() {
            if captureInterrupted || Date() >= deadline {
                return false
            }
            await sleep(0.05)
        }
        return !captureInterrupted
    }

    /// Wait until the content of the phone window is expected to be settled
    /// (layout drawn at the new size, scroll bars faded out).
    private func waitSettled() async {
        while Date() < settleAt && !captureInterrupted {
            await sleep(0.05)
        }
    }

    /// Save the frame currently displayed, and add it to the gallery.
    /// (State changes are animated by the views, with animation(_:value:):
    /// a withAnimation here followed by another change in the same turn left
    /// some views with the old state.)
    private func takeCapture(deviceLabel: String, stateLabel: String, presetID: String?, isCover: Bool?,
                             screen: Screen) async -> Bool {
        guard let dir = ensureCaptureDir() else { return false }
        let index = String(format: "%02d", captures.count + 1)
        let safe = "\(deviceLabel) \(stateLabel)".replacingOccurrences(of: "/", with: "-")
        let url = dir.appendingPathComponent("\(index) \(safe).png")
        let path = url.path

        screenshotResults[path] = nil
        engine?.send("screenshot \(path)")
        var result: Bool?
        for _ in 0..<100 {
            await sleep(0.05)
            if let r = screenshotResults[path] {
                result = r
                break
            }
            if !running { break }
        }
        screenshotResults[path] = nil
        guard result == true, let image = NSImage(contentsOf: url) else {
            return false
        }
        let rep = image.representations.first
        let pixelSize = CGSize(width: rep?.pixelsWide ?? Int(image.size.width),
                               height: rep?.pixelsHigh ?? Int(image.size.height))
        captures.append(Capture(deviceLabel: deviceLabel, stateLabel: stateLabel,
                                presetID: presetID, isCover: isCover, screen: screen,
                                url: url, image: image, pixelSize: pixelSize))
        return true
    }

    func captureCurrent() {
        guard canCapture, let screen = currentScreen else { return }
        let device = customScreen == nil ? (selectedPreset?.label ?? "") : "직접 지정"
        let state = customScreen == nil ? (cover ? "접힘" : "펼침") : screen.dpText
        let presetID = customScreen == nil ? selectedPreset?.id : nil
        let isCover = customScreen == nil ? cover : nil
        cancelCaptureAll = false
        // With the screen in the window, stay on it to keep working
        let stayOnScreen = embedPath != nil && mainTab == .screen
        if !stayOnScreen {
            mainTab = .compare
        }
        Task {
            captureProgress = CaptureProgress(title: Date() < settleAt
                ? "화면이 자리 잡기를 기다리는 중" : "캡처하는 중")
            // Just after a switch, the scroll bars are still fading out
            await waitSettled()
            let interrupted = captureInterrupted
            let ok = interrupted ? false : await takeCapture(deviceLabel: device, stateLabel: state,
                                                                      presetID: presetID, isCover: isCover, screen: screen)
            captureProgress = nil
            if ok && stayOnScreen {
                show(.success, "캡처를 비교에 추가했습니다. ⌘2로 볼 수 있습니다.")
            }
            // No failure to report when the user stopped or cancelled
            if !ok && !interrupted && running && !stopRequested {
                errorMessage = "캡처하지 못했습니다. \(phoneScreenName)에 화면이 보이는지 확인해 주세요."
            }
        }
    }

    /// How long a capture-all run takes (each screen needs a fixed wait).
    var captureAllEstimate: String {
        let seconds = Int((Double(presets.count * 2) * Self.secondsPerScreen).rounded())
        return seconds >= 45 ? "약 \(Int((Double(seconds) / 60).rounded()))분" : "약 \(seconds)초"
    }

    /// Capture the current app screen on every device, folded and unfolded.
    func captureAll() {
        guard canCapture else { return }
        let original = (preset: selectedPreset, cover: cover, custom: customScreen)
        cancelCaptureAll = false
        mainTab = .compare

        Task {
            var failed: [String] = []
            let total = presets.count * 2
            var done = 0
            let started = Date()

            outer: for preset in presets {
                for isCover in [false, true] {
                    if captureInterrupted { break outer }
                    let state = isCover ? "접힘" : "펼침"
                    let average = done > 0 ? Date().timeIntervalSince(started) / Double(done) : Self.secondsPerScreen
                    captureProgress = CaptureProgress(
                        title: "\(preset.label) \(state)",
                        done: done, total: total,
                        remaining: Int((Double(total - done) * average).rounded())
                    )

                    let target = preset.screen(cover: isCover)
                    let previous = liveScreen
                    let stateBefore = stateSeq
                    let frameBefore = frameSeq
                    engine?.send("set \(preset.id) \(isCover ? "cover" : "main")")
                    guard await wait(upTo: 3, until: { stateSeq != stateBefore }) || !captureInterrupted else {
                        break outer
                    }
                    if previous?.width != target.width || previous?.height != target.height {
                        // The video switches to the new size about 0.7s later
                        // (no event if the video sizes happen to be equal)
                        _ = await wait(upTo: 3, until: { frameSeq != frameBefore })
                    }
                    await waitSettled()
                    if captureInterrupted { break outer }

                    let ok = await takeCapture(deviceLabel: preset.label, stateLabel: state,
                                               presetID: preset.id, isCover: isCover,
                                               screen: liveScreen ?? target)
                    if !ok && !captureInterrupted {
                        failed.append("\(preset.label) \(state)")
                    }
                    done += 1
                }
            }

            let interrupted = captureInterrupted
            if running {
                if let custom = original.custom {
                    engine?.send("size \(custom.width)x\(custom.height)/\(custom.dpi)")
                } else if let preset = original.preset {
                    engine?.send("set \(preset.id) \(original.cover ? "cover" : "main")")
                }
            }
            captureProgress = nil
            // No failure to report when the user stopped or cancelled
            if !failed.isEmpty && !interrupted {
                errorMessage = "다음 화면은 캡처하지 못했습니다:\n" + failed.joined(separator: "\n")
            } else if interrupted && running {
                show(.info, "캡처를 취소했습니다. 찍은 \(done)장은 목록에 남아 있습니다.")
            }
        }
    }

    func cancelCapture() {
        cancelCaptureAll = true
    }

    func clearCaptures() {
        guard !busy else { return }
        captures.removeAll()
        captureDir = nil
        loadedCaptureDir = nil
    }

    func chooseCaptureFolder() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "불러오기"
        panel.message = "비교할 캡처 폴더를 고르세요. 그림 › Foldcpy 아래에 찍은 날짜별로 있습니다."
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
        panel.directoryURL = loadedCaptureDir?.deletingLastPathComponent()
            ?? pictures?.appendingPathComponent("Foldcpy")
        if panel.runModal() == .OK, let url = panel.url {
            loadCaptures(from: url)
        }
    }

    /// Replace the gallery with the PNG files of a capture folder. The files
    /// are only read: new captures go to a new folder.
    func loadCaptures(from dir: URL) {
        guard !busy else { return }
        guard !presets.isEmpty else {
            errorMessage = "기종 목록이 없어 캡처를 불러올 수 없습니다."
            return
        }
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil,
                                                                options: [.skipsHiddenFiles])
        } catch {
            errorMessage = "캡처 폴더를 읽지 못했습니다: \(error.localizedDescription)"
            return
        }
        let pngs = files.filter { $0.pathExtension.lowercased() == "png" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let loaded = pngs.compactMap { Capture.load(url: $0, presets: presets) }
        guard !loaded.isEmpty else {
            errorMessage = "\(dir.lastPathComponent) 폴더에서 불러올 캡처를 찾지 못했습니다.\n\n"
                + "파일 이름이 fold8-main.png, fold8-cover.png 또는 "
                + "‘03 Galaxy Z Fold8 펼침.png’ 형식인 PNG만 불러옵니다."
            return
        }
        captureDetail = nil
        captures = loaded
        captureDir = nil
        loadedCaptureDir = dir
        galleryZoom = 1.0
        mainTab = .compare
        let skipped = pngs.count - loaded.count
        show(.info, "\(dir.lastPathComponent)에서 \(loaded.count)장을 불러왔습니다."
             + (skipped > 0 ? " 기종을 알 수 없는 \(skipped)장은 뺐습니다." : ""))
    }

    func canZoomGallery(_ delta: Int) -> Bool {
        guard !captures.isEmpty, let index = Self.galleryZooms.firstIndex(of: galleryZoom) else { return false }
        return Self.galleryZooms.indices.contains(index + delta)
    }

    /// Make the captures smaller (more of them side by side) or larger.
    func zoomGallery(_ delta: Int) {
        guard canZoomGallery(delta), let index = Self.galleryZooms.firstIndex(of: galleryZoom) else { return }
        mainTab = .compare
        captureDetail = nil
        galleryZoom = Self.galleryZooms[index + delta]
    }

    var canFitGallery: Bool { !captures.isEmpty && galleryZoom != 1.0 }

    /// Back to every capture fitting in the window.
    func fitGallery() {
        mainTab = .compare
        captureDetail = nil
        galleryZoom = 1.0
    }

    func revealCaptures() {
        if let dir = captureDir ?? loadedCaptureDir {
            NSWorkspace.shared.open(dir)
        }
    }

    // MARK: - APK

    func installAPK(_ url: URL) {
        guard let adb = Tools.adb, let serial = selectedSerial, selectedDevice?.isReady == true else {
            errorMessage = "APK를 설치할 기기가 연결되어 있지 않습니다."
            return
        }
        show(.progress, "\(url.lastPathComponent) 설치 중입니다.")
        Task {
            let out = await Tools.run(adb, ["-s", serial, "install", "-r", url.path])
            if out.status == 0 && out.text.contains("Success") {
                show(.success, "\(url.lastPathComponent) 설치를 마쳤습니다.")
            } else {
                if notice?.kind == .progress {
                    notice = nil
                }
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

    /// adb is run by a shell which watches its stdin: when the app goes away
    /// (even killed), stdin is closed and the shell kills adb. Without this,
    /// "adb logcat" would outlive a killed app.
    private static let logcatScript = """
        exec 3<&0
        "$0" "$@" </dev/null 3<&- &
        child=$!
        trap 'kill "$child" 2>/dev/null; exit 0' TERM INT HUP
        { while read -r _ <&3; do :; done; kill "$child" 2>/dev/null; } &
        watcher=$!
        wait "$child"
        status=$?
        kill "$watcher" 2>/dev/null
        exit "$status"
        """

    func toggleLogcat() {
        if let logcat {
            logcat.stop()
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
        process.onExit = { [weak self, weak process] _, _ in
            guard let self, self.logcat === process else { return }
            self.logcat = nil
            self.logcatRunning = false
        }
        do {
            try process.start("/bin/sh", ["-c", Self.logcatScript, adb,
                                          "-s", serial, "logcat", "-v", "time", "-T", "1"])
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
