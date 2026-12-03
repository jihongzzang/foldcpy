import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Root

struct ContentView: View {
    @EnvironmentObject private var state: AppState
    @State private var dropTargeted = false

    var body: some View {
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: 300)
            Divider()
            MainAreaView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay {
            if dropTargeted {
                ZStack {
                    Color.accentColor.opacity(0.12)
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                        .padding(12)
                    Label("여기에 놓으면 APK를 설치합니다", systemImage: "arrow.down.app")
                        .font(.title2.weight(.semibold))
                        .padding(20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
                .allowsHitTesting(false)
            }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $dropTargeted) { providers in
            handleDrop(providers)
        }
        .alert("Foldcpy", isPresented: errorPresented) {
            Button("확인", role: .cancel) {}
        } message: {
            Text(state.errorMessage ?? "")
        }
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { state.errorMessage != nil },
            set: { if !$0 { state.errorMessage = nil } }
        )
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: URL.self) }) else {
            return false
        }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            DispatchQueue.main.async {
                if url.pathExtension.lowercased() == "apk" {
                    state.installAPK(url)
                } else {
                    state.errorMessage = "APK 파일(.apk)만 설치할 수 있습니다."
                }
            }
        }
        return true
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DeviceSection()
                // Above the start button: the package name is used on start
                AppSection()
                SessionSection()
                PresetSection()
                ScreenInfoCard()
                CustomSizeSection()
            }
            .padding(16)
        }
    }
}

private struct SectionTitle: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
    }
}

private struct DeviceSection: View {
    @EnvironmentObject private var state: AppState

    private var hasReadyDevice: Bool {
        state.devices.contains { $0.isReady }
    }

    private var hasUnauthorized: Bool {
        state.devices.contains { $0.state == "unauthorized" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("연결된 기기")
            HStack(spacing: 6) {
                Picker("기기", selection: $state.selectedSerial) {
                    if state.devices.isEmpty {
                        Text("기기 없음").tag(String?.none)
                    }
                    ForEach(state.devices) { device in
                        Text(device.title).tag(String?.some(device.serial))
                    }
                }
                .labelsHidden()
                .disabled(state.running || state.devices.isEmpty)

                Button {
                    Task { await state.refreshDevices() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("기기 목록 새로고침")
                .accessibilityLabel("기기 목록 새로고침")
            }

            if !hasReadyDevice {
                Text(hasUnauthorized
                     ? "폰 화면에 뜬 ‘USB 디버깅 허용’ 창에서 허용을 누른 뒤 새로고침하세요."
                     : "안드로이드 폰을 USB로 연결하고 개발자 옵션에서 USB 디버깅을 켠 뒤 새로고침하세요. 폰이 없으면 에뮬레이터를 켜면 됩니다.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if state.emulatorStarting {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("에뮬레이터를 켜는 중…")
                            .font(.callout)
                    }
                } else if state.avds.count == 1, let avd = state.avds.first {
                    Button("에뮬레이터 켜기 (\(avd))") {
                        state.startEmulator(avd)
                    }
                } else if !state.avds.isEmpty {
                    Menu("에뮬레이터 켜기") {
                        ForEach(state.avds, id: \.self) { avd in
                            Button(avd) { state.startEmulator(avd) }
                        }
                    }
                    .fixedSize()
                }
            }
        }
    }
}

private struct SessionSection: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if state.running {
                Button {
                    state.stop()
                } label: {
                    Label("중지", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .keyboardShortcut(".", modifiers: .command)
            } else {
                Button {
                    state.start()
                } label: {
                    Label("시작", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .disabled(!state.canStart)
                .keyboardShortcut(.defaultAction)
            }

            if !state.status.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    if state.running && !state.ready {
                        ProgressView().controlSize(.small)
                    }
                    Text(state.status)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct PresetSection: View {
    @EnvironmentObject private var state: AppState

    private var busy: Bool { state.captureProgress != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("폴드 기종")

            VStack(spacing: 0) {
                ForEach(state.presets) { preset in
                    PresetRow(
                        preset: preset,
                        selected: state.customScreen == nil && preset.id == state.selectedPresetID
                    ) {
                        state.select(preset)
                    }
                }
            }
            .padding(4)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)))
            .disabled(busy)

            Picker("접힘 상태", selection: Binding(
                get: { state.cover },
                set: { state.setCover($0) }
            )) {
                Text("펼침 (메인)").tag(false)
                Text("접힘 (커버)").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(busy || state.selectedPreset == nil)
        }
    }
}

private struct PresetRow: View {
    let preset: Preset
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(preset.label)
                        .font(.body.weight(selected ? .semibold : .regular))
                    if !preset.verified {
                        Text("추정")
                            .font(.caption2)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .overlay(Capsule().strokeBorder(selected ? Color.white.opacity(0.7) : Color.secondary.opacity(0.5)))
                            .foregroundStyle(selected ? Color.white.opacity(0.9) : Color.secondary)
                            .help("이 기종의 화면 밀도(dpi)는 공식 값이 아니라 추정치입니다. dp 크기가 실제 기기와 조금 다를 수 있습니다.")
                    }
                    Spacer(minLength: 0)
                }
                Text("메인 \(preset.main.pixelText) · 커버 \(preset.cover.pixelText)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
            }
            .foregroundStyle(selected ? Color.white : Color.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(preset.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SizeClassBadge: View {
    let sizeClass: SizeClass

    private var color: Color {
        switch sizeClass {
        case .compact: return .blue
        case .medium: return .orange
        case .expanded: return .green
        }
    }

    var body: some View {
        Text(sizeClass.rawValue)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .foregroundStyle(.white)
            .background(color, in: Capsule())
    }
}

private struct ScreenInfoCard: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("현재 화면")
            if let screen = state.currentScreen {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title)
                        .font(.body.weight(.semibold))
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 5) {
                        GridRow {
                            label("픽셀")
                            Text("\(screen.pixelText) px").monospacedDigit()
                        }
                        GridRow {
                            label("dp")
                            Text("\(screen.dpWidth)×\(screen.dpHeight) dp").monospacedDigit()
                        }
                        GridRow {
                            label("밀도")
                            Text("\(screen.dpi) dpi").monospacedDigit()
                        }
                        GridRow {
                            label("너비")
                            SizeClassBadge(sizeClass: SizeClass.width(dp: screen.dpWidth))
                        }
                        GridRow {
                            label("높이")
                            SizeClassBadge(sizeClass: SizeClass.height(dp: screen.dpHeight))
                        }
                    }
                    Text("너비·높이는 Window Size Class입니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)))
            } else {
                Text("기종을 고르면 화면 크기가 표시됩니다.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var title: String {
        if state.customScreen != nil {
            return "직접 지정"
        }
        let name = state.selectedPreset?.label ?? ""
        return "\(name) · \(state.cover ? "접힘" : "펼침")"
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .gridColumnAlignment(.leading)
    }
}

private struct CustomSizeSection: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("크기 직접 지정")
            HStack(alignment: .bottom, spacing: 8) {
                field("너비 dp", text: $state.customWidthDp)
                field("높이 dp", text: $state.customHeightDp)
                field("밀도 dpi", text: $state.customDpi)
                Button("적용") {
                    state.applyCustom()
                }
            }
            .disabled(!state.running || state.captureProgress != nil)

            if !state.running {
                Text("시작한 뒤에 쓸 수 있습니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(title, text: text)
                .textFieldStyle(.roundedBorder)
                .monospacedDigit()
                .onSubmit { state.applyCustom() }
        }
    }
}

private struct AppSection: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("앱")
            TextField("패키지 이름 (예: com.example.app)", text: $state.packageName)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
            Text("시작을 누르면 이 앱을 자동으로 엽니다. 비워 두면 홈 화면이 뜹니다.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("APK 설치…") {
                    state.chooseAPK()
                }
                .disabled(state.selectedDevice?.isReady != true)
                Text("창에 끌어다 놓아도 됩니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Main area

private enum MainTab: String, CaseIterable, Identifiable {
    case compare = "비교"
    case log = "로그"

    var id: String { rawValue }
}

struct MainAreaView: View {
    @State private var tab: MainTab = .compare

    var body: some View {
        VStack(spacing: 0) {
            Picker("보기", selection: $tab) {
                ForEach(MainTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 200)
            .padding(.vertical, 10)

            Divider()

            switch tab {
            case .compare:
                CompareView()
            case .log:
                LogView()
            }
        }
    }
}

// MARK: - Compare

struct CompareView: View {
    @EnvironmentObject private var state: AppState

    private var busy: Bool { state.captureProgress != nil }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    state.captureCurrent()
                } label: {
                    Label("현재 화면 캡처", systemImage: "camera")
                }
                .disabled(!state.ready || busy)

                Button {
                    state.captureAll()
                } label: {
                    Label("모든 기종 캡처", systemImage: "rectangle.stack")
                }
                .disabled(!state.ready || busy)

                if let progress = state.captureProgress {
                    ProgressView().controlSize(.small)
                    Text(progress)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Button("취소") {
                        state.cancelCapture()
                    }
                }

                Spacer(minLength: 8)

                Button("폴더 열기") {
                    state.revealCaptures()
                }
                .disabled(state.captures.isEmpty)

                Button("비우기") {
                    state.clearCaptures()
                }
                .disabled(state.captures.isEmpty || busy)
                .help("목록만 비웁니다. 저장된 PNG 파일은 지우지 않습니다.")
            }
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            if state.captures.isEmpty {
                emptyState
            } else {
                GalleryView(captures: state.captures)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "rectangle.split.2x1")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.tertiary)
            Text("캡처한 화면이 여기에 같은 배율로 나란히 놓입니다")
                .font(.title3.weight(.semibold))
            VStack(alignment: .leading, spacing: 8) {
                hint("camera", "현재 화면 캡처", "지금 폰 화면 창에 보이는 화면 한 장을 추가합니다.")
                hint("rectangle.stack", "모든 기종 캡처", "모든 폴드 기종을 펼침·접힘으로 차례로 바꿔 가며 같은 앱 화면을 한 번에 찍습니다.")
            }
            Text(state.ready
                 ? "폰 화면 창에서 확인할 앱 화면을 띄운 뒤 캡처하세요."
                 : "먼저 왼쪽에서 기종을 고르고 시작을 누르세요.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func hint(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .frame(width: 20)
                .foregroundStyle(.secondary)
            (Text(title).fontWeight(.semibold) + Text("  " + text).foregroundColor(.secondary))
                .font(.callout)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 460, alignment: .leading)
    }
}

/// All captures are drawn at the same pixels-to-points scale, so that a wide
/// screen really looks wider than a narrow one.
private struct GalleryView: View {
    let captures: [Capture]

    private let captionHeight: CGFloat = 78
    private let padding: CGFloat = 20

    var body: some View {
        GeometryReader { geo in
            let tallest = captures.map(\.pixelSize.height).max() ?? 1
            // Keep room for the caption and the horizontal scroller
            let available = max(geo.size.height - captionHeight - padding * 2 - 8, 80)
            let scale = min(available / max(tallest, 1), 1)

            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 24) {
                        ForEach(captures) { capture in
                            CaptureCard(capture: capture, scale: scale, imageAreaHeight: tallest * scale,
                                        captionHeight: captionHeight)
                                .id(capture.id)
                        }
                    }
                    .padding(padding)
                }
                .onChange(of: captures.count) { _ in
                    if let last = captures.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .trailing) }
                    }
                }
            }
        }
    }
}

private struct CaptureCard: View {
    let capture: Capture
    let scale: CGFloat
    let imageAreaHeight: CGFloat
    let captionHeight: CGFloat

    var body: some View {
        let width = capture.pixelSize.width * scale
        let height = capture.pixelSize.height * scale

        VStack(alignment: .leading, spacing: 8) {
            Button {
                NSWorkspace.shared.open(capture.url)
            } label: {
                Image(nsImage: capture.image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: width, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor)))
                    .shadow(color: .black.opacity(0.15), radius: 4, y: 1)
            }
            .buttonStyle(.plain)
            .help("클릭하면 PNG 파일을 엽니다")
            .accessibilityLabel("\(capture.deviceLabel) \(capture.stateLabel) 캡처 열기")
            .frame(height: imageAreaHeight, alignment: .top)

            VStack(alignment: .leading, spacing: 3) {
                Text(capture.deviceLabel)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(capture.stateLabel)
                        .font(.callout)
                        .lineLimit(1)
                    SizeClassBadge(sizeClass: SizeClass.width(dp: capture.screen.dpWidth))
                }
                Text("\(capture.screen.pixelText) px")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Text("\(capture.screen.dpWidth)×\(capture.screen.dpHeight) dp")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: true, vertical: false)
            .frame(height: captionHeight, alignment: .top)
        }
        // The caption may be wider than a narrow cover screen
        .frame(minWidth: max(width, 150), alignment: .leading)
    }
}

// MARK: - Logs

private enum LogSource: String, CaseIterable, Identifiable {
    case logcat = "Logcat"
    case engine = "엔진"

    var id: String { rawValue }
}

struct LogView: View {
    @EnvironmentObject private var state: AppState
    @State private var source: LogSource = .logcat
    @State private var filter = ""

    private var lines: [String] {
        let all = source == .logcat ? state.logcatLines : state.engineLines
        let needle = filter.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return all }
        return all.filter { $0.range(of: needle, options: .caseInsensitive) != nil }
    }

    var body: some View {
        let lines = self.lines

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker("로그 종류", selection: $source) {
                    ForEach(LogSource.allCases) { source in
                        Text(source.rawValue).tag(source)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 150)

                if source == .logcat {
                    Button {
                        state.toggleLogcat()
                    } label: {
                        Label(state.logcatRunning ? "중지" : "시작",
                              systemImage: state.logcatRunning ? "pause.fill" : "play.fill")
                    }
                    .accessibilityLabel(state.logcatRunning ? "Logcat 중지" : "Logcat 시작")

                    Button("지우기") {
                        state.clearLogcat()
                    }
                    .disabled(state.logcatLines.isEmpty)
                }

                TextField("필터 (포함하는 글자)", text: $filter)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .frame(minWidth: 120, maxWidth: 280)

                Spacer(minLength: 8)

                Text("\(lines.count)줄")
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            if lines.isEmpty {
                Text(emptyText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .textBackgroundColor))
            } else {
                LogLinesView(lines: lines)
            }
        }
    }

    private var emptyText: String {
        if !filter.trimmingCharacters(in: .whitespaces).isEmpty {
            return "필터에 맞는 줄이 없습니다."
        }
        switch source {
        case .logcat:
            return state.logcatRunning
                ? "로그를 기다리는 중입니다."
                : "시작을 누르면 기기의 Logcat을 실시간으로 보여 줍니다.\n최근 3000줄까지 남습니다."
        case .engine:
            return "엔진이 출력한 메시지가 여기에 표시됩니다.\n화면이 뜨지 않을 때 원인을 찾는 데 씁니다."
        }
    }
}

private struct LogLinesView: View {
    let lines: [String]

    private static let bottomID = "log-bottom"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(color(for: line))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Color.clear
                        .frame(height: 1)
                        .id(Self.bottomID)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .onAppear {
                proxy.scrollTo(Self.bottomID, anchor: .bottom)
            }
            .onChange(of: lines) { _ in
                proxy.scrollTo(Self.bottomID, anchor: .bottom)
            }
        }
    }

    /// Errors and warnings stand out (logcat "-v time": "MM-DD HH:MM:SS.mmm E/Tag").
    private func color(for line: String) -> Color {
        if line.contains(" E/") || line.contains(" F/") || line.hasPrefix("ERROR") {
            return .red
        }
        if line.contains(" W/") || line.hasPrefix("WARN") {
            return .orange
        }
        return .primary
    }
}
