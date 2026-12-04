import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Root

struct ContentView: View {
    @EnvironmentObject private var state: AppState
    @State private var dropTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                SidebarView()
                    .frame(width: 320)
                Hairline(vertical: true)
                MainAreaView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let notice = state.notice {
                Hairline()
                NoticeBanner(notice: notice)
                    .transition(.opacity)
            }
            Hairline()
            BottomBar()
        }
        .animation(Theme.fade, value: state.notice)
        .overlay(alignment: .bottomTrailing) {
            actionsOverlay
                .animation(Theme.fade, value: state.showActions)
        }
        .overlay {
            shortcutsOverlay
                .animation(Theme.fade, value: state.showShortcuts)
        }
        .background {
            ZStack {
                VisualEffectBackground()
                // Keeps the text readable over a bright desktop
                Color(red: 0.07, green: 0.07, blue: 0.09).opacity(0.55)
            }
            .ignoresSafeArea()
        }
        .overlay {
            dropOverlay
                .animation(Theme.fade, value: dropTargeted)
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

    @ViewBuilder
    private var actionsOverlay: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomTrailing) {
                if state.showActions {
                    // Click outside to close
                    Color.black.opacity(0.18)
                        .contentShape(Rectangle())
                        .onTapGesture { state.closeActions() }
                        .accessibilityHidden(true)
                        .transition(.opacity)
                    // In a small window, the list scrolls
                    ActionsPanel(maxHeight: geo.size.height - BottomBar.height - 20)
                        .padding(.trailing, 12)
                        .padding(.bottom, BottomBar.height + 8)
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomTrailing)
        }
        .allowsHitTesting(state.showActions)
    }

    @ViewBuilder
    private var shortcutsOverlay: some View {
        GeometryReader { geo in
            ZStack {
                if state.showShortcuts {
                    // Click outside to close
                    Color.black.opacity(0.32)
                        .contentShape(Rectangle())
                        .onTapGesture { state.closeShortcuts() }
                        .accessibilityHidden(true)
                        .transition(.opacity)
                    ShortcutsPanel(maxSize: CGSize(width: geo.size.width - 48, height: geo.size.height - 40))
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .allowsHitTesting(state.showShortcuts)
    }

    @ViewBuilder
    private var dropOverlay: some View {
        ZStack {
            if dropTargeted {
                Color.black.opacity(0.45)
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .padding(12)
                Label("여기에 놓으면 APK를 설치합니다", systemImage: "arrow.down.app")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .background(Color(white: 0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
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

// MARK: - Notice

private struct NoticeBanner: View {
    @EnvironmentObject private var state: AppState
    let notice: Notice

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Group {
                switch notice.kind {
                case .info:
                    Image(systemName: "info.circle.fill").foregroundStyle(Theme.text2)
                case .success:
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.ok)
                case .progress:
                    Image(systemName: "arrow.down.circle").foregroundStyle(Theme.text2)
                case .warning:
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning)
                }
            }
            .font(.system(size: 12))
            .frame(width: 16)

            Text(notice.text)
                .font(Theme.small)
                .foregroundStyle(Theme.text)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)

            Button {
                state.notice = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.text2)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("알림 닫기")
            .axLabel("알림 닫기")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(notice.kind == .warning ? Theme.warning.opacity(0.09) : Theme.panel)
        .accessibilityElement(children: .contain)
        .axLabel("알림")
    }
}

// MARK: - Bottom bar

struct BottomBar: View {
    static let height: CGFloat = 40

    @EnvironmentObject private var state: AppState

    var body: some View {
        HStack(spacing: 0) {
            statusView
                .layoutPriority(1)
            Spacer(minLength: 16)
            ViewThatFits(in: .horizontal) {
                hints(full: true)
                hints(full: false)
            }
            Hairline(vertical: true)
                .frame(height: 16)
                .padding(.horizontal, 10)
            primary
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(height: Self.height)
        .background(Color.black.opacity(0.16))
    }

    private var statusColor: Color {
        switch state.statusLevel {
        case .idle: return Theme.text3
        case .ready: return Theme.text2
        case .busy: return Theme.warning
        case .running: return Theme.ok
        case .problem: return Theme.danger
        }
    }

    private var statusView: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusColor)
                .frame(width: 7, height: 7)
                .animation(Theme.fade, value: state.statusLevel)
            Text(state.statusText)
                .font(Theme.small)
                .monospacedDigit()
                .foregroundStyle(Theme.text2)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .axLabel("상태: \(state.statusText)")
    }

    private func hints(full: Bool) -> some View {
        HStack(spacing: 4) {
            if state.detailVisible {
                // The keys of the detail view
                hint(.previousCapture, title: full ? "이전 기종" : "이전")
                hint(.nextCapture, title: full ? "다음 기종" : "다음")
                hint(.closeCaptureDetail, title: "닫기")
            } else {
                hint(.toggleFold, title: "접기/펼치기")
                hint(.captureCurrent, title: full ? "현재 화면 캡처" : "캡처")
                hint(.captureAll, title: full ? "모든 기종 캡처" : "모두 캡처")
            }
            KeyHint(keys: ["⌘", "K"], title: "동작", enabled: true, active: state.showActions) {
                state.toggleActions()
            }
            .axLabel("동작 패널")
            ShortcutsButton()
        }
    }

    private func hint(_ action: AppAction, title: String) -> some View {
        KeyHint(keys: action.keys, title: title, enabled: state.isEnabled(action), active: false) {
            state.perform(action)
        }
        .axLabel(action == .toggleFold ? "접기/펼치기" : state.title(action))
    }

    @ViewBuilder
    private var primary: some View {
        if state.running {
            Button {
                state.stop()
            } label: {
                HStack(spacing: 6) {
                    Text("중지")
                    Keycaps(keys: ["⌘", "."])
                }
            }
            .buttonStyle(QuietButtonStyle())
            .axLabel("중지")
        } else {
            Button {
                state.submit()
            } label: {
                HStack(spacing: 6) {
                    Text("시작")
                    Text("⏎")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 4)
                        .frame(height: 18)
                        .background(Color.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
            }
            .buttonStyle(QuietButtonStyle(prominent: true))
            .disabled(!state.canStart)
            .axLabel("시작")
        }
    }
}

/// Opens the shortcut help: a quiet keyboard icon at the end of the hints.
private struct ShortcutsButton: View {
    @EnvironmentObject private var state: AppState
    @State private var hovered = false

    var body: some View {
        Button {
            state.toggleShortcuts()
        } label: {
            Image(systemName: "keyboard")
                .font(.system(size: 12))
                .foregroundStyle(hovered || state.showShortcuts ? Theme.text : Theme.text2)
                .frame(width: 26, height: 26)
                .background(hovered || state.showShortcuts ? Theme.control : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(Theme.fade, value: hovered)
        .help("단축키 (⌘/)")
        .axLabel("단축키")
    }
}

/// An action of the bottom bar: its shortcut as keycaps, and its name.
private struct KeyHint: View {
    let keys: [String]
    let title: String
    let enabled: Bool
    let active: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Keycaps(keys: keys)
                Text(title)
                    .font(Theme.small)
                    .foregroundStyle(Theme.text2)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 6)
            .frame(height: 26)
            .background(active || (hovered && enabled) ? Theme.control : Color.clear,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .opacity(enabled ? 1 : 0.42)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { hovered = $0 }
        .animation(Theme.fade, value: hovered)
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            SearchRow()
            Hairline()
            PresetList()
                .frame(minHeight: 118)
            Hairline()
            // The device list takes what remains. When a section is open
            // in a small window, the lower part scrolls.
            ViewThatFits(in: .vertical) {
                lowerPart
                ScrollView(.vertical) {
                    lowerPart
                }
            }
            .layoutPriority(1)
        }
    }

    private var lowerPart: some View {
        VStack(spacing: 0) {
            ScreenReadout()
            Hairline()
            SidebarDisclosure(section: .custom, title: "직접 지정") {
                customSummary
            } content: {
                CustomSizeForm()
            }
            Hairline()
            SidebarDisclosure(section: .app, title: "앱 · 기기") {
                appSummary
            } content: {
                AppDeviceForm()
            }
        }
    }

    @ViewBuilder
    private var customSummary: some View {
        if let custom = state.customScreen {
            Text("적용됨 · \(custom.dpText)")
                .foregroundStyle(Theme.accent)
        } else if case .valid(let screen, _) = state.customSize {
            Text("\(screen.dpText) · \(String(screen.dpi))dpi")
        }
    }

    @ViewBuilder
    private var appSummary: some View {
        if !state.hasReadyDevice {
            Text(state.emulatorStarting ? "에뮬레이터 켜는 중" : "기기 연결 필요")
                .foregroundStyle(Theme.warning)
        } else if state.selectedScreenOverridden && !state.running {
            Text("폰 화면 크기 바뀜")
                .foregroundStyle(Theme.warning)
        } else {
            let package = state.packageName.trimmingCharacters(in: .whitespaces)
            Text(package.isEmpty ? "홈 화면으로 시작" : package)
                .truncationMode(.head)
        }
    }
}

private struct SearchRow: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.text3)
                .frame(width: 20)
                .accessibilityHidden(true)
            CommandField(
                text: $state.searchText,
                placeholder: "기종 검색…",
                label: "기종 검색",
                focusOnAppear: true,
                onMove: { state.moveSelection($0) },
                onSubmit: { state.submit() },
                onCancel: { state.searchText = "" },
                onCreate: { state.searchField = $0 }
            )
            if state.searchText.isEmpty {
                Keycaps(keys: ["⌘", "F"])
            } else {
                Button {
                    state.searchText = ""
                    state.focusSearch()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.text3)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("검색어 지우기")
                .axLabel("검색어 지우기")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .frame(height: 44)
    }
}

private struct PresetList: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        let results = state.filteredPresets
        let target = state.enterTarget

        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("폴드 기종")
                        Spacer(minLength: 0)
                        Text(state.cover ? "접힘 화면 크기" : "펼침 화면 크기")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.text3)
                    .padding(.horizontal, 8)
                    .frame(height: 22)

                    if results.isEmpty {
                        Text(state.presets.isEmpty
                             ? "기종 목록을 읽지 못했습니다."
                             : "‘\(state.searchText)’에 맞는 기종이 없습니다.")
                            .font(Theme.small)
                            .foregroundStyle(Theme.text3)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 8)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(results) { preset in
                        PresetRow(
                            preset: preset,
                            cover: state.cover,
                            selected: state.customScreen == nil && preset.id == state.selectedPresetID,
                            pending: preset.id == target?.id
                        ) {
                            state.select(preset)
                        }
                        .id(preset.id)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            .disabled(state.busy)
            .onChange(of: state.selectedPresetID) { id in
                if let id {
                    withAnimation(Theme.fade) {
                        proxy.scrollTo(id)
                    }
                }
            }
        }
    }
}

private struct PresetRow: View {
    let preset: Preset
    let cover: Bool
    let selected: Bool
    /// Return switches to this device (first search result)
    let pending: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        let screen = preset.screen(cover: cover)

        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: cover ? "rectangle.portrait" : "rectangle.split.2x1")
                    .font(.system(size: 13))
                    .foregroundStyle(selected ? Theme.text : Theme.text3)
                    .frame(width: 20)
                Text(preset.label)
                    .font(.system(size: 13, weight: selected ? .medium : .regular))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .fixedSize()
                if !preset.verified {
                    Text("추정")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.text3)
                        .padding(.horizontal, 4)
                        .frame(height: 15)
                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18)))
                        .help("이 기종의 화면 밀도(dpi)는 공식 값이 아니라 추정치입니다. dp 크기가 실제 기기와 조금 다를 수 있습니다.")
                }
                Spacer(minLength: 4)
                if pending {
                    Keycaps(keys: ["⏎"])
                }
                Text(screen.dpText)
                    .font(Theme.digits)
                    .foregroundStyle(selected ? Theme.text2 : Theme.text3)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 8)
            .frame(height: 36)
            .background(background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(Theme.fade, value: hovered)
        .animation(Theme.fade, value: selected)
        .help("메인 \(preset.main.pixelText) px · 커버 \(preset.cover.pixelText) px")
        .axLabel(preset.label)
        .accessibilityValue("\(screen.dpText)\(preset.verified ? "" : ", 추정")")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var background: Color {
        if selected {
            return Theme.selected
        }
        return hovered || pending ? Theme.hover : Color.clear
    }
}

/// Fold switch and the readout of the current screen.
private struct ScreenReadout: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Segmented(
                    items: [(false, "펼침 (메인)"), (true, "접힘 (커버)")],
                    selection: state.customScreen == nil ? state.cover : nil,
                    fill: true,
                    label: "접힘 상태"
                ) { value in
                    state.setCover(value)
                }
                .disabled(state.busy || state.selectedPreset == nil)
                Keycaps(keys: ["⌘", "U"])
            }

            if let screen = state.currentScreen {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("현재 화면")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.text3)
                        Spacer(minLength: 4)
                        Text(title)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.text2)
                            .lineLimit(1)
                    }
                    ScreenStats(screen: screen)
                    if let video = state.videoDownscaled {
                        DownscaleNote(text: "영상 축소됨 \(Int(video.width))×\(Int(video.height))")
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline))
                .accessibilityElement(children: .combine)
                .axLabel("현재 화면")
                .accessibilityValue("\(title), \(screen.pixelText) px, \(screen.dpPlainText) dp, \(String(screen.dpi)) dpi, "
                    + "너비 \(screen.widthClass.rawValue), 높이 \(screen.heightClass.rawValue)"
                    + (state.videoDownscaled.map { ", 영상 축소됨 \(Int($0.width))×\(Int($0.height))" } ?? ""))
            } else {
                Text("기종을 고르면 화면 크기가 표시됩니다.")
                    .font(Theme.small)
                    .foregroundStyle(Theme.text3)
            }
        }
        .padding(12)
    }

    private var title: String {
        state.currentScreenTitle
    }
}

/// Pixels, dp, density and window size classes of a screen (the readout of
/// the sidebar and of the detail view).
struct ScreenStats: View {
    let screen: Screen
    /// Pixels on their own line, for a narrow column
    var stacked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if stacked {
                VStack(alignment: .leading, spacing: 6) {
                    stat("픽셀", screen.pixelText, unit: "px")
                    HStack(alignment: .top, spacing: 0) {
                        stat("dp", screen.dpPlainText, unit: "dp")
                        stat("밀도", String(screen.dpi), unit: "dpi")
                            .frame(width: 62, alignment: .leading)
                    }
                }
            } else {
                HStack(alignment: .top, spacing: 0) {
                    stat("픽셀", screen.pixelText, unit: "px")
                    stat("dp", screen.dpPlainText, unit: "dp")
                    stat("밀도", String(screen.dpi), unit: "dpi")
                        .frame(width: 62, alignment: .leading)
                }
            }
            HStack(spacing: 6) {
                sizeClass("너비", screen.widthClass)
                sizeClass("높이", screen.heightClass)
                Spacer(minLength: 0)
            }
            .help("Android Window Size Class입니다. 너비 600·840dp, 높이 480·900dp가 경계입니다.")
        }
    }

    private func stat(_ label: String, _ value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(Theme.text3)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.text)
                Text(unit)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.text3)
            }
            .lineLimit(1)
            .fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sizeClass(_ label: String, _ value: SizeClass) -> some View {
        HStack(spacing: 5) {
            Text(label)
                .font(Theme.caption)
                .foregroundStyle(Theme.text3)
            SizeClassBadge(sizeClass: value)
        }
    }
}

/// The video is smaller than the display.
struct DownscaleNote: View {
    let text: String

    static let help = "이 기기의 영상 인코더가 이 화면 크기를 그대로 보내지 못해 영상만 줄여서 받았습니다. "
        + "기기 안의 화면 크기와 밀도는 그대로이므로 앱 레이아웃은 정확하고, 이미지 해상도만 낮습니다."

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "arrow.down.right.and.arrow.up.left")
                .font(.system(size: 9, weight: .semibold))
            Text(text)
                .font(Theme.digits)
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundStyle(Theme.warning)
        .help(Self.help)
        .accessibilityElement(children: .combine)
        .axLabel(text)
        .accessibilityHint(Self.help)
    }
}

/// Collapsible part of the sidebar. Only one is open at a time, so that the
/// device list keeps its room.
private struct SidebarDisclosure<Summary: View, Content: View>: View {
    @EnvironmentObject private var state: AppState
    let section: SidebarSection
    let title: String
    @ViewBuilder let summary: () -> Summary
    @ViewBuilder let content: () -> Content
    @State private var hovered = false

    var body: some View {
        let expanded = state.expandedSection == section

        VStack(spacing: 0) {
            Button {
                withAnimation(Theme.fade) {
                    state.expandedSection = expanded ? nil : section
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.text3)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 12)
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.text2)
                        .lineLimit(1)
                        .fixedSize()
                    Spacer(minLength: 12)
                    if !expanded {
                        summary()
                            .font(Theme.digits)
                            .foregroundStyle(Theme.text3)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 34)
                .background(hovered ? Theme.hover : Color.clear)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .axLabel("\(title) \(expanded ? "접기" : "펼치기")")

            if expanded {
                content()
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
                    .transition(.opacity)
            }
        }
    }
}

private struct CustomSizeForm: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                field("너비 dp", text: $state.customWidthDp)
                field("높이 dp", text: $state.customHeightDp)
                field("밀도 dpi", text: $state.customDpi)
                Button("적용") {
                    state.applyCustom()
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(!canApply)
                .axLabel("직접 지정 적용")
            }
            message
                .font(Theme.caption)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var canApply: Bool {
        if case .valid = state.customSize {
            return state.running && !state.busy
        }
        return false
    }

    @ViewBuilder
    private var message: some View {
        switch state.customSize {
        case .invalid(let text):
            Text(text)
                .foregroundStyle(Theme.warning)
        case .valid(let screen, let exact):
            VStack(alignment: .leading, spacing: 3) {
                if exact {
                    Text("\(screen.pixelText) px로 만듭니다.")
                        .foregroundStyle(Theme.text3)
                } else {
                    Text("이 밀도에서는 딱 맞는 크기가 없어 \(screen.dpPlainText) dp(\(screen.pixelText) px)로 만듭니다.")
                        .foregroundStyle(Theme.warning)
                }
                if !state.running {
                    Text("시작한 뒤에 쓸 수 있습니다.")
                        .foregroundStyle(Theme.text3)
                }
            }
        }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(Theme.text3)
            DarkField(placeholder: "", text: text, monospaced: true, label: title) {
                state.applyCustom()
            }
        }
    }
}

private struct AppDeviceForm: View {
    @EnvironmentObject private var state: AppState

    private var hasUnauthorized: Bool {
        state.devices.contains { $0.state == "unauthorized" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                caption("연결된 기기")
                HStack(spacing: 6) {
                    Menu {
                        ForEach(state.devices) { device in
                            Button(device.title) {
                                state.selectedSerial = device.serial
                            }
                        }
                    } label: {
                        Text(state.selectedDevice?.title ?? "기기 없음")
                            .font(Theme.small)
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .menuStyle(.borderlessButton)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .frame(maxWidth: .infinity)
                    .background(Theme.control, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.hairline))
                    .disabled(state.running || state.devices.isEmpty)
                    .axLabel("연결된 기기")

                    IconButton(symbol: "arrow.clockwise", label: "기기 목록 새로고침") {
                        Task { await state.refreshDevices() }
                    }
                    .disabled(state.running)
                }
            }

            if !state.hasReadyDevice {
                Text(hasUnauthorized
                     ? "폰 화면에 뜬 ‘USB 디버깅 허용’ 창에서 허용을 누른 뒤 새로고침하세요."
                     : "안드로이드 폰을 USB로 연결하고 개발자 옵션에서 USB 디버깅을 켠 뒤 새로고침하세요. 폰이 없으면 에뮬레이터를 켜면 됩니다.")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.text2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)

                if state.emulatorStarting {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("에뮬레이터를 켜는 중…")
                            .font(Theme.small)
                            .foregroundStyle(Theme.text2)
                    }
                } else if state.avds.count == 1, let avd = state.avds.first {
                    Button("에뮬레이터 켜기 (\(avd))") {
                        state.startEmulator(avd)
                    }
                    .buttonStyle(QuietButtonStyle())
                    .axLabel("에뮬레이터 켜기")
                } else if !state.avds.isEmpty {
                    Menu("에뮬레이터 켜기") {
                        ForEach(state.avds, id: \.self) { avd in
                            Button(avd) { state.startEmulator(avd) }
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .axLabel("에뮬레이터 켜기")
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                caption("앱 패키지 이름")
                DarkField(placeholder: "예: com.example.app", text: $state.packageName, label: "앱 패키지 이름") {
                    state.submit()
                }
                Text("시작하면 이 앱을 엽니다. 비워 두면 홈 화면이 뜹니다.")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            SwitchRow(
                title: "실제 화면 모드",
                detail: state.running
                    ? "실행 중에는 바꿀 수 없습니다. 중지한 뒤 바꾸세요."
                    : "가상 화면 대신 폰의 실제 화면 크기를 바꿉니다. One UI 작업 표시줄이 실제 기기처럼 보입니다. 끝나면 원래대로 돌아갑니다.",
                isOn: state.physicalScreen,
                enabled: !state.running
            ) { on in
                state.setPhysicalScreen(on)
            }

            SwitchRow(
                title: "폰 화면을 별도 창으로",
                detail: state.running
                    ? "실행 중에는 바꿀 수 없습니다. 중지한 뒤 바꾸세요."
                    : "폰 화면을 이 창의 화면 탭 대신 따로 뜨는 창에 띄웁니다. 화면 탭에서 문제가 있을 때만 켜세요.",
                isOn: state.separateWindow,
                enabled: !state.running
            ) { on in
                state.setSeparateWindow(on)
            }

            ScreenResetRow()

            HStack(spacing: 8) {
                Button("APK 설치…") {
                    state.chooseAPK()
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(state.selectedDevice?.isReady != true)
                .axLabel("APK 설치")
                Text("창에 끌어다 놓아도 됩니다.")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.text3)
            }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10))
            .foregroundStyle(Theme.text3)
    }
}

/// Undo a display size left on the phone (reboot or crash during a physical
/// screen session). Stands out when the phone is known to be resized.
private struct ScreenResetRow: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        let overridden = state.selectedScreenOverridden
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button {
                    state.resetPhysicalScreen()
                } label: {
                    HStack(spacing: 5) {
                        if state.resettingScreen {
                            ProgressView().controlSize(.mini)
                        }
                        Text("폰 화면 원래대로")
                    }
                }
                .buttonStyle(QuietButtonStyle(prominent: overridden))
                .disabled(!state.canResetScreen)
                .axLabel("폰 화면 원래대로")
                if overridden {
                    Label("화면 크기가 바뀌어 있음", systemImage: "exclamationmark.triangle.fill")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.warning)
                        .lineLimit(1)
                }
            }
            Text(overridden
                 ? "실제 화면 모드가 끝나지 못해 남은 값일 수 있습니다. 눌러서 공장 값으로 되돌리세요."
                 : "재부팅 등으로 바뀐 화면 크기가 남았을 때 누르세요. 크기와 밀도를 공장 값으로 되돌립니다.")
                .font(Theme.caption)
                .foregroundStyle(Theme.text3)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Main area

struct MainAreaView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Segmented(
                    items: [(MainTab.screen, "화면"), (MainTab.compare, "비교"), (MainTab.log, "로그")],
                    selection: state.mainTab,
                    label: "보기"
                ) { tab in
                    state.mainTab = tab
                }
                switch state.mainTab {
                case .screen:
                    ScreenToolbar()
                case .compare where state.captureDetail != nil:
                    CaptureDetailToolbar()
                case .compare:
                    CompareToolbar()
                case .log:
                    LogToolbar()
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 44)

            Hairline()

            ZStack {
                switch state.mainTab {
                case .screen:
                    ScreenTabView()
                        .transition(.opacity)
                case .compare:
                    CompareView()
                        .transition(.opacity)
                case .log:
                    LogView()
                        .transition(.opacity)
                }
            }
            .animation(Theme.fade, value: state.mainTab)
        }
    }
}

// MARK: - Compare

private struct CompareToolbar: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Spacer(minLength: 8)

        // The capture buttons lose their titles when the window is narrow
        ViewThatFits(in: .horizontal) {
            buttons(titled: true)
            buttons(titled: false)
        }
    }

    private func buttons(titled: Bool) -> some View {
        HStack(spacing: 8) {
            Button {
                state.captureCurrent()
            } label: {
                if titled {
                    Label("현재 화면 캡처", systemImage: "camera")
                } else {
                    Image(systemName: "camera")
                }
            }
            .buttonStyle(QuietButtonStyle())
            .disabled(!state.canCapture)
            .help("지금 \(state.phoneScreenName)에 보이는 화면 한 장을 추가합니다 (⌘⇧C)")
            .axLabel("현재 화면 캡처")

            Button {
                state.captureAll()
            } label: {
                if titled {
                    Label("모든 기종 캡처", systemImage: "rectangle.stack")
                } else {
                    Image(systemName: "rectangle.stack")
                }
            }
            .buttonStyle(QuietButtonStyle())
            .disabled(!state.canCapture)
            .help("모든 기종을 펼침·접힘으로 바꿔 가며 찍습니다. \(state.captureAllEstimate) 걸립니다 (⌘⇧A)")
            .axLabel("모든 기종 캡처")

            IconButton(symbol: "minus", label: "캡처 작게 보기 (⌘−)") {
                state.zoomGallery(-1)
            }
            .disabled(!state.canZoomGallery(-1))

            IconButton(symbol: "plus", label: "캡처 크게 보기 (⌘+)") {
                state.zoomGallery(1)
            }
            .disabled(!state.canZoomGallery(1))

            Button("맞춤") {
                state.fitGallery()
            }
            .buttonStyle(QuietButtonStyle())
            .disabled(!state.canFitGallery)
            .help("모든 캡처가 창 안에 들어오게 합니다 (⌘0)")
            .axLabel("캡처 창에 맞추기")

            IconButton(symbol: "tray.and.arrow.down", label: "캡처 폴더 불러오기 (⌘⌥O)") {
                state.chooseCaptureFolder()
            }
            .disabled(state.busy)

            IconButton(symbol: "folder", label: "캡처 폴더 열기") {
                state.revealCaptures()
            }
            .disabled(state.captures.isEmpty)

            IconButton(symbol: "trash", label: "캡처 목록 비우기 (저장된 PNG 파일은 지우지 않습니다)") {
                state.clearCaptures()
            }
            .disabled(state.captures.isEmpty || state.busy)
        }
        .fixedSize()
    }
}

struct CompareView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            if let progress = state.captureProgress {
                CaptureProgressRow(progress: progress)
                    .transition(.opacity)
                Hairline()
            }
            if state.captures.isEmpty {
                emptyState
            } else {
                ZStack {
                    // Kept under the detail view, so that its scroll
                    // position stays
                    let detail = state.captureDetail != nil
                    GalleryView(captures: state.captures, zoom: state.galleryZoom)
                        .opacity(detail ? 0 : 1)
                        .allowsHitTesting(!detail)
                        .accessibilityHidden(detail)
                    if detail {
                        CaptureDetailView()
                            .transition(.opacity)
                    }
                }
            }
        }
        .animation(Theme.fade, value: state.captureDetail)
        .animation(Theme.fade, value: state.busy)
        .animation(Theme.fade, value: state.captures.count)
        .animation(Theme.fade, value: state.galleryZoom)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "rectangle.split.3x1")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.text3)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("캡처한 화면이 같은 배율로 나란히 놓입니다")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(state.ready
                     ? "\(state.phoneScreenName)에서 확인할 앱 화면을 띄운 뒤 캡처하세요."
                     : "먼저 왼쪽에서 기종을 고르고 ⏎ 로 시작하세요.")
                    .font(Theme.small)
                    .foregroundStyle(Theme.text2)
            }
            VStack(spacing: 0) {
                hint(["⌘", "⇧", "C"], "현재 화면 캡처", "지금 \(state.phoneScreenName)에 보이는 화면 한 장을 추가합니다.")
                Hairline()
                hint(["⌘", "⇧", "A"], "모든 기종 캡처",
                     "모든 기종을 펼침·접힘으로 바꿔 가며 찍습니다. \(state.captureAllEstimate) 걸립니다.")
            }
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline))
            .frame(maxWidth: 460)
            HStack(spacing: 6) {
                Text("PNG 파일은 그림 › Foldcpy 폴더에 저장됩니다.")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.text3)
                Button("예전 캡처 불러오기") {
                    state.chooseCaptureFolder()
                }
                .buttonStyle(.plain)
                .font(Theme.caption)
                .foregroundStyle(Theme.accent)
                .disabled(state.busy)
                .help("그림 › Foldcpy 아래의 캡처 폴더를 골라 비교합니다 (⌘⌥O)")
                .axLabel("캡처 폴더 불러오기")
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func hint(_ keys: [String], _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Keycaps(keys: keys)
                .frame(width: 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.text)
                Text(text)
                    .font(Theme.small)
                    .foregroundStyle(Theme.text2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
    }
}

private struct CaptureProgressRow: View {
    @EnvironmentObject private var state: AppState
    let progress: CaptureProgress

    var body: some View {
        HStack(spacing: 12) {
            if let fraction = progress.fraction {
                ProgressView(value: fraction)
                    .progressViewStyle(.linear)
                    .tint(Theme.accent)
                    .frame(width: 120)
            } else {
                ProgressView()
                    .controlSize(.small)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(headline)
                    .font(Theme.small)
                    .monospacedDigit()
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(progress.total > 0
                     ? "화면을 바꿀 때마다 새 레이아웃이 그려지고 스크롤 막대가 사라질 때까지 3초쯤 기다렸다가 찍습니다."
                     : "방금 바뀐 화면이 다 그려질 때까지 잠깐 기다렸다가 찍습니다.")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("취소") {
                state.cancelCapture()
            }
            .buttonStyle(QuietButtonStyle())
            .axLabel("캡처 취소")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Theme.panel)
    }

    private var headline: String {
        var text = progress.title
        if progress.total > 0 {
            text += "  \(progress.done)/\(progress.total)"
        }
        if let remaining = progress.remainingText {
            text += " · \(remaining)"
        }
        return text
    }
}

/// A group of captures under one heading: unfolded, folded, custom sizes.
private struct GallerySection: Identifiable {
    let id: String
    let title: String
    let captures: [Capture]

    /// Unfolded first, then folded, each in the order of the device list.
    static func make(_ captures: [Capture], presets: [Preset]) -> [GallerySection] {
        func order(_ capture: Capture) -> Int {
            capture.presetID.flatMap { id in presets.firstIndex { $0.id == id } } ?? presets.count
        }
        func sorted(_ list: [Capture]) -> [Capture] {
            // Stable: captures of the same screen stay in the order taken
            list.enumerated()
                .sorted { (order($0.element), $0.offset) < (order($1.element), $1.offset) }
                .map(\.element)
        }
        let groups: [(String, String, [Capture])] = [
            ("main", "펼침", captures.filter { $0.isCover == false }),
            ("cover", "접힘", captures.filter { $0.isCover == true }),
            ("custom", "직접 지정", captures.filter { $0.isCover == nil }),
        ]
        return groups.filter { !$0.2.isEmpty }.map { GallerySection(id: $0.0, title: $0.1, captures: sorted($0.2)) }
    }
}

/// Where the cards go. Every card uses the same display-pixels-to-points
/// scale; the cards of a section wrap to the width of the window.
private enum GalleryLayout {
    static let padding: CGFloat = 16
    static let spacing: CGFloat = 8
    static let rowSpacing: CGFloat = 12
    static let sectionSpacing: CGFloat = 14
    static let headerHeight: CGFloat = 24
    static let imageCaptionGap: CGFloat = 6
    static let captionHeight: CGFloat = 46
    /// Room for the caption under a narrow screen
    static let minCardWidth: CGFloat = 76
    /// Never larger than 1 point for 2 display pixels
    static let maxScale: CGFloat = 0.5

    static func cardWidth(_ capture: Capture, scale: CGFloat) -> CGFloat {
        max(capture.displaySize.width * scale, minCardWidth)
    }

    static func rows(_ captures: [Capture], scale: CGFloat, width: CGFloat) -> [[Capture]] {
        var rows: [[Capture]] = []
        var row: [Capture] = []
        var used: CGFloat = 0
        for capture in captures {
            let w = cardWidth(capture, scale: scale)
            if !row.isEmpty && used + spacing + w > width {
                rows.append(row)
                row = []
                used = 0
            }
            used += (row.isEmpty ? 0 : spacing) + w
            row.append(capture)
        }
        if !row.isEmpty {
            rows.append(row)
        }
        return rows
    }

    static func imageHeight(_ row: [Capture], scale: CGFloat) -> CGFloat {
        (row.map(\.displaySize.height).max() ?? 0) * scale
    }

    static func height(_ sections: [GallerySection], scale: CGFloat, width: CGFloat) -> CGFloat {
        var total = padding * 2 + sectionSpacing * CGFloat(max(sections.count - 1, 0))
        for section in sections {
            let rows = rows(section.captures, scale: scale, width: width)
            total += headerHeight + rowSpacing * CGFloat(max(rows.count - 1, 0))
            for row in rows {
                total += imageHeight(row, scale: scale) + imageCaptionGap + captionHeight
            }
        }
        return total
    }

    /// The largest scale at which the widest screen still fits the width.
    static func widthLimit(_ sections: [GallerySection], width: CGFloat) -> CGFloat {
        let widest = sections.flatMap(\.captures).map(\.displaySize.width).max() ?? 1
        return min(maxScale, width / max(widest, 1))
    }

    /// The largest scale at which every card fits in the size, without
    /// scrolling (the smallest scale tried if they never fit).
    static func fitScale(_ sections: [GallerySection], size: CGSize) -> CGFloat {
        var low: CGFloat = 0.01
        var high = widthLimit(sections, width: size.width)
        guard high > low, height(sections, scale: low, width: size.width) <= size.height else {
            return min(low, high)
        }
        for _ in 0..<24 {
            let mid = (low + high) / 2
            if height(sections, scale: mid, width: size.width) <= size.height {
                low = mid
            } else {
                high = mid
            }
        }
        return low
    }
}

/// All captures are drawn at the same display-pixels-to-points scale, so that
/// a wide screen really looks wider than a narrow one. The scale comes from
/// the size of the display, not of the image: a capture whose video was
/// scaled down by the device is drawn as large as it would be at full size.
/// By default the scale makes every card fit in the window; zooming in
/// scrolls vertically.
private struct GalleryView: View {
    @EnvironmentObject private var state: AppState
    let captures: [Capture]
    let zoom: Double

    var body: some View {
        GeometryReader { geo in
            let sections = GallerySection.make(captures, presets: state.presets)
            let width = max(geo.size.width - GalleryLayout.padding * 2, 100)
            let fit = GalleryLayout.fitScale(sections, size: CGSize(width: width, height: geo.size.height))
            let scale = min(fit * zoom, GalleryLayout.widthLimit(sections, width: width))

            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: GalleryLayout.sectionSpacing) {
                        ForEach(sections) { section in
                            sectionView(section, scale: scale, width: width)
                        }
                    }
                    .padding(GalleryLayout.padding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: captures.count) { _ in
                    guard let last = captures.last?.id else { return }
                    // After the new card is laid out
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        withAnimation(Theme.fade) { proxy.scrollTo(last) }
                    }
                }
                // The cards of the device chosen in the list (or in the
                // detail view). Not during a capture-all run, which shows
                // the new cards.
                .onChange(of: state.galleryFocusID) { id in
                    guard !state.busy, let target = focusTarget(id, sections) else { return }
                    withAnimation(Theme.fade) { proxy.scrollTo(target) }
                }
                .onChange(of: zoom) { _ in
                    guard let target = focusTarget(state.galleryFocusID, sections) else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        withAnimation(Theme.fade) { proxy.scrollTo(target) }
                    }
                }
                .onAppear {
                    guard let target = focusTarget(state.galleryFocusID, sections) else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        proxy.scrollTo(target)
                    }
                }
            }
        }
    }

    /// The first card of the device (unfolded comes first).
    private func focusTarget(_ id: String?, _ sections: [GallerySection]) -> UUID? {
        guard let id else { return nil }
        return sections.flatMap(\.captures).first { $0.presetID == id }?.id
    }

    private func sectionView(_ section: GallerySection, scale: CGFloat, width: CGFloat) -> some View {
        let rows = GalleryLayout.rows(section.captures, scale: scale, width: width)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(section.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text("\(section.captures.count)장")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.text3)
            }
            .frame(height: GalleryLayout.headerHeight, alignment: .topLeading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: GalleryLayout.rowSpacing) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    let imageHeight = GalleryLayout.imageHeight(row, scale: scale)
                    HStack(alignment: .top, spacing: GalleryLayout.spacing) {
                        ForEach(row) { capture in
                            CaptureCard(capture: capture, scale: scale, imageAreaHeight: imageHeight,
                                        highlighted: capture.presetID != nil
                                            && capture.presetID == state.galleryFocusID)
                                .id(capture.id)
                                .transition(.opacity)
                        }
                    }
                }
            }
        }
    }
}

private struct CaptureCard: View {
    @EnvironmentObject private var state: AppState
    let capture: Capture
    let scale: CGFloat
    let imageAreaHeight: CGFloat
    /// The device chosen in the list
    let highlighted: Bool
    @State private var hovered = false

    var body: some View {
        let width = capture.displaySize.width * scale
        let height = capture.displaySize.height * scale
        let screen = capture.screen

        VStack(alignment: .leading, spacing: GalleryLayout.imageCaptionGap) {
            Button {
                state.openCaptureDetail(capture)
            } label: {
                Image(nsImage: capture.image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: width, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(highlighted ? Theme.accent : Color.white.opacity(hovered ? 0.32 : 0.14),
                                      lineWidth: highlighted ? 2 : 1))
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .animation(Theme.fade, value: hovered)
            .animation(Theme.fade, value: highlighted)
            .help("\(capture.deviceLabel) \(capture.stateLabel) · 클릭하면 크게 봅니다")
            .axLabel("\(capture.deviceLabel) \(capture.stateLabel) 크게 보기")
            .accessibilityAddTraits(highlighted ? .isSelected : [])
            .frame(height: imageAreaHeight, alignment: .bottom)

            VStack(alignment: .leading, spacing: 2) {
                Text(capture.presetID == nil ? capture.deviceLabel : capture.shortDeviceLabel)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(highlighted ? Theme.accent : Theme.text)
                Text("\(screen.dpPlainText) dp")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(Theme.text2)
                HStack(spacing: 4) {
                    SizeClassBadge(sizeClass: screen.widthClass, compact: true)
                    if capture.isDownscaled {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Theme.warning)
                            .help("영상 축소됨 \(capture.imagePixelText). " + DownscaleNote.help)
                    }
                }
                .help("너비 Window Size Class \(screen.widthClass.rawValue) · "
                      + "높이 \(screen.heightClass.rawValue) · \(screen.pixelText) px")
            }
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(height: GalleryLayout.captionHeight, alignment: .top)
            .accessibilityElement(children: .combine)
            .axLabel("\(capture.deviceLabel) \(capture.stateLabel)")
            .accessibilityValue("\(screen.pixelText) px, \(screen.dpPlainText) dp, "
                + "너비 \(screen.widthClass.rawValue), 높이 \(screen.heightClass.rawValue)"
                + (capture.isDownscaled ? ", 영상 축소됨 \(capture.imagePixelText)" : ""))
        }
        // The caption may be wider than a narrow cover screen
        .frame(width: GalleryLayout.cardWidth(capture, scale: scale), alignment: .leading)
    }
}

// MARK: - Logs

enum LogSource: Hashable {
    case logcat
    case engine
}

/// The log selection is shared by the toolbar and the list.
final class LogSettings: ObservableObject {
    static let shared = LogSettings()

    @Published var source: LogSource = .logcat
    @Published var filter = ""
}

private struct LogToolbar: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject private var settings = LogSettings.shared

    var body: some View {
        Hairline(vertical: true)
            .frame(height: 16)
            .padding(.horizontal, 2)

        Segmented(
            items: [(LogSource.logcat, "Logcat"), (LogSource.engine, "엔진")],
            selection: settings.source,
            label: "로그 종류"
        ) { source in
            settings.source = source
        }

        if settings.source == .logcat {
            Button {
                state.toggleLogcat()
            } label: {
                Label(state.logcatRunning ? "중지" : "시작",
                      systemImage: state.logcatRunning ? "pause.fill" : "play.fill")
            }
            .buttonStyle(QuietButtonStyle())
            .disabled(!state.isEnabled(.toggleLogcat))
            .help("⌘L")
            .axLabel(state.logcatRunning ? "Logcat 중지" : "Logcat 시작")

            IconButton(symbol: "trash", label: "Logcat 지우기") {
                state.clearLogcat()
            }
            .disabled(state.logcatLines.isEmpty)
        }

        DarkField(placeholder: "필터 (포함하는 글자)", text: $settings.filter, label: "로그 필터")
            .frame(minWidth: 100, maxWidth: 260)

        Spacer(minLength: 0)
    }
}

struct LogView: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject private var settings = LogSettings.shared

    private var lines: [String] {
        let all = settings.source == .logcat ? state.logcatLines : state.engineLines
        let needle = settings.filter.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return all }
        return all.filter { $0.range(of: needle, options: .caseInsensitive) != nil }
    }

    var body: some View {
        let lines = self.lines

        ZStack(alignment: .bottomTrailing) {
            if lines.isEmpty {
                Text(emptyText)
                    .font(Theme.small)
                    .foregroundStyle(Theme.text2)
                    .lineSpacing(3)
                    .multilineTextAlignment(.center)
                    .padding(32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                LogLinesView(lines: lines)
            }
            Text("\(String(lines.count))줄")
                .font(Theme.digits)
                .foregroundStyle(Theme.text2)
                .padding(.horizontal, 7)
                .frame(height: 20)
                .background(Color(white: 0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.hairline))
                .padding(10)
                .axLabel("로그 줄 수")
                .accessibilityValue("\(String(lines.count))줄")
        }
        .background(Color.black.opacity(0.22))
    }

    private var emptyText: String {
        if !settings.filter.trimmingCharacters(in: .whitespaces).isEmpty {
            return "필터에 맞는 줄이 없습니다."
        }
        switch settings.source {
        case .logcat:
            return state.logcatRunning
                ? "로그를 기다리는 중입니다."
                : "시작(⌘L)을 누르면 기기의 Logcat을 실시간으로 보여 줍니다.\n최근 3000줄까지 남습니다."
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
        if line.contains(" E/") || line.contains(" F/") || line.contains("ERROR:") {
            return Theme.danger
        }
        if line.contains(" W/") || line.contains("WARN:") {
            return Theme.warning
        }
        return Theme.text.opacity(0.85)
    }
}
