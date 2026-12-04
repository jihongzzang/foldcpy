import AppKit
import SwiftUI

/// Everything the app can do: listed in the menu bar (with the shortcuts) and
/// in the actions panel (Cmd+K).
enum AppAction: String, CaseIterable, Identifiable {
    case run
    case phoneBack
    case phoneHome
    case toggleFold
    case previousPreset
    case nextPreset
    case captureCurrent
    case captureAll
    case cancelCapture
    case installAPK
    case zoomOut
    case zoomIn
    case zoomFit
    case showCaptureDetail
    case previousCapture
    case nextCapture
    case openCaptureInPreview
    case closeCaptureDetail
    case loadCaptures
    case revealCaptures
    case clearCaptures
    case toggleLogcat
    case refreshDevices
    case togglePhysicalScreen
    case toggleSeparateWindow
    case resetPhysicalScreen
    case focusSearch
    case showScreen
    case showCompare
    case showLogs
    case showShortcuts

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .run: return "play.fill"
        case .phoneBack: return "chevron.backward"
        case .phoneHome: return "circle"
        case .toggleFold: return "rectangle.split.2x1"
        case .previousPreset: return "chevron.up"
        case .nextPreset: return "chevron.down"
        case .captureCurrent: return "camera"
        case .captureAll: return "rectangle.stack"
        case .cancelCapture: return "xmark.circle"
        case .installAPK: return "arrow.down.app"
        case .zoomOut: return "minus.magnifyingglass"
        case .zoomIn: return "plus.magnifyingglass"
        case .zoomFit: return "arrow.up.left.and.down.right.magnifyingglass"
        case .showCaptureDetail: return "arrow.up.left.and.arrow.down.right"
        case .previousCapture: return "chevron.left"
        case .nextCapture: return "chevron.right"
        case .openCaptureInPreview: return "arrow.up.forward.app"
        case .closeCaptureDetail: return "xmark"
        case .loadCaptures: return "tray.and.arrow.down"
        case .revealCaptures: return "folder"
        case .clearCaptures: return "trash"
        case .toggleLogcat: return "text.alignleft"
        case .refreshDevices: return "arrow.clockwise"
        case .togglePhysicalScreen: return "iphone"
        case .toggleSeparateWindow: return "macwindow.on.rectangle"
        case .resetPhysicalScreen: return "arrow.uturn.backward"
        case .focusSearch: return "magnifyingglass"
        case .showScreen: return "rectangle.split.2x1"
        case .showCompare: return "rectangle.split.3x1"
        case .showLogs: return "terminal"
        case .showShortcuts: return "keyboard"
        }
    }

    /// The shortcut as keycaps.
    var keys: [String] {
        switch self {
        case .run: return ["⏎"]
        case .toggleFold: return ["⌘", "U"]
        case .previousPreset: return ["⌘", "["]
        case .nextPreset: return ["⌘", "]"]
        case .captureCurrent: return ["⌘", "⇧", "C"]
        case .captureAll: return ["⌘", "⇧", "A"]
        case .cancelCapture, .togglePhysicalScreen, .resetPhysicalScreen, .toggleSeparateWindow: return []
        case .phoneBack: return ["esc"]
        case .phoneHome: return []
        case .installAPK: return ["⌘", "O"]
        case .zoomOut: return ["⌘", "−"]
        case .zoomIn: return ["⌘", "+"]
        case .zoomFit: return ["⌘", "0"]
        case .showCaptureDetail: return ["space"]
        case .previousCapture: return ["←"]
        case .nextCapture: return ["→"]
        case .openCaptureInPreview: return []
        case .closeCaptureDetail: return ["esc"]
        case .loadCaptures: return ["⌘", "⌥", "O"]
        case .revealCaptures: return ["⌘", "⇧", "O"]
        case .clearCaptures: return ["⌘", "⇧", "⌫"]
        case .toggleLogcat: return ["⌘", "L"]
        case .refreshDevices: return ["⌘", "R"]
        case .focusSearch: return ["⌘", "F"]
        case .showScreen: return ["⌘", "1"]
        case .showCompare: return ["⌘", "2"]
        case .showLogs: return ["⌘", "3"]
        case .showShortcuts: return ["⌘", "/"]
        }
    }

    /// The shortcut of the menu item. Start is Return in the window (handled
    /// by the key monitor), and Cmd+Return from anywhere. Space, the arrows
    /// and Escape of the detail view are handled by the key monitor too
    /// (they must still reach the text fields).
    var shortcut: KeyboardShortcut? {
        switch self {
        case .run: return KeyboardShortcut(.return, modifiers: .command)
        case .toggleFold: return KeyboardShortcut("u", modifiers: .command)
        case .previousPreset: return KeyboardShortcut("[", modifiers: .command)
        case .nextPreset: return KeyboardShortcut("]", modifiers: .command)
        case .captureCurrent: return KeyboardShortcut("c", modifiers: [.command, .shift])
        case .captureAll: return KeyboardShortcut("a", modifiers: [.command, .shift])
        case .cancelCapture, .togglePhysicalScreen, .resetPhysicalScreen, .toggleSeparateWindow: return nil
        // Escape in the phone screen, right and middle click
        case .phoneBack, .phoneHome: return nil
        case .showCaptureDetail, .previousCapture, .nextCapture, .openCaptureInPreview, .closeCaptureDetail:
            return nil
        case .installAPK: return KeyboardShortcut("o", modifiers: .command)
        case .zoomOut: return KeyboardShortcut("-", modifiers: .command)
        case .zoomIn: return KeyboardShortcut("=", modifiers: .command)
        case .zoomFit: return KeyboardShortcut("0", modifiers: .command)
        case .loadCaptures: return KeyboardShortcut("o", modifiers: [.command, .option])
        case .revealCaptures: return KeyboardShortcut("o", modifiers: [.command, .shift])
        case .clearCaptures: return KeyboardShortcut(.delete, modifiers: [.command, .shift])
        case .toggleLogcat: return KeyboardShortcut("l", modifiers: .command)
        case .refreshDevices: return KeyboardShortcut("r", modifiers: .command)
        case .focusSearch: return KeyboardShortcut("f", modifiers: .command)
        case .showScreen: return KeyboardShortcut("1", modifiers: .command)
        case .showCompare: return KeyboardShortcut("2", modifiers: .command)
        case .showLogs: return KeyboardShortcut("3", modifiers: .command)
        case .showShortcuts: return KeyboardShortcut("/", modifiers: .command)
        }
    }
}

extension AppState {
    func title(_ action: AppAction) -> String {
        switch action {
        case .run: return running ? "중지" : "시작"
        case .phoneBack: return "폰: 뒤로"
        case .phoneHome: return "폰: 홈"
        case .toggleFold: return cover ? "펼치기" : "접기"
        case .previousPreset: return "이전 기종"
        case .nextPreset: return "다음 기종"
        case .captureCurrent: return "현재 화면 캡처"
        case .captureAll: return "모든 기종 캡처"
        case .cancelCapture: return "캡처 취소"
        case .installAPK: return "APK 설치…"
        case .zoomOut: return "캡처 작게 보기"
        case .zoomIn: return "캡처 크게 보기"
        case .zoomFit: return "캡처 창에 맞추기"
        case .showCaptureDetail: return "선택한 기종 캡처 크게 보기"
        case .previousCapture: return "이전 기종 캡처"
        case .nextCapture: return "다음 기종 캡처"
        case .openCaptureInPreview: return "미리보기에서 열기"
        case .closeCaptureDetail: return "크게 보기 닫기"
        case .loadCaptures: return "캡처 폴더 불러오기"
        case .revealCaptures: return "캡처 폴더 열기"
        case .clearCaptures: return "캡처 목록 비우기"
        case .toggleLogcat: return logcatRunning ? "Logcat 중지" : "Logcat 시작"
        case .refreshDevices: return "기기 목록 새로고침"
        case .togglePhysicalScreen: return physicalScreen ? "실제 화면 모드 끄기" : "실제 화면 모드 켜기"
        case .toggleSeparateWindow: return separateWindow ? "폰 화면을 이 창에 띄우기" : "폰 화면을 별도 창으로"
        case .resetPhysicalScreen: return "폰 화면 원래대로"
        case .focusSearch: return "기종 검색"
        case .showScreen: return "화면 보기"
        case .showCompare: return "비교 보기"
        case .showLogs: return "로그 보기"
        case .showShortcuts: return "단축키"
        }
    }

    func keys(_ action: AppAction) -> [String] {
        // Stop has its own shortcut
        action == .run && running ? ["⌘", "."] : action.keys
    }

    func isEnabled(_ action: AppAction) -> Bool {
        switch action {
        case .run: return running || canStart
        case .phoneBack, .phoneHome: return phoneInputEnabled
        case .toggleFold: return selectedPreset != nil && !busy
        case .previousPreset, .nextPreset: return !presets.isEmpty && !busy
        case .captureCurrent, .captureAll: return canCapture
        case .cancelCapture: return busy
        case .installAPK: return selectedDevice?.isReady == true
        case .toggleLogcat: return logcatRunning || selectedDevice?.isReady == true
        case .zoomOut: return canZoomGallery(-1)
        case .zoomIn: return canZoomGallery(1)
        case .zoomFit: return canFitGallery
        case .showCaptureDetail: return canShowCaptureDetail
        case .previousCapture: return canStepCaptureDetail(-1)
        case .nextCapture: return canStepCaptureDetail(1)
        case .openCaptureInPreview, .closeCaptureDetail: return detailVisible
        case .loadCaptures: return !busy
        case .revealCaptures: return !captures.isEmpty
        case .clearCaptures: return !captures.isEmpty && !busy
        case .refreshDevices, .togglePhysicalScreen, .toggleSeparateWindow: return !running
        case .resetPhysicalScreen: return canResetScreen
        case .focusSearch, .showScreen, .showCompare, .showLogs, .showShortcuts: return true
        }
    }

    /// The actions listed in the panel.
    var visibleActions: [AppAction] {
        AppAction.allCases.filter { action in
            switch action {
            case .cancelCapture: return busy
            case .phoneBack, .phoneHome: return screenTabShowsPhone
            case .showCaptureDetail: return !detailVisible
            case .previousCapture, .nextCapture, .openCaptureInPreview, .closeCaptureDetail: return detailVisible
            default: return true
            }
        }
    }

    func perform(_ action: AppAction) {
        guard isEnabled(action) else { return }
        if action != .showShortcuts {
            // The help would hide the result
            showShortcuts = false
        }
        switch action {
        case .run: toggleRun()
        case .phoneBack: sendPhoneInput(.back)
        case .phoneHome: sendPhoneInput(.home)
        case .toggleFold: toggleFold()
        case .previousPreset: stepPreset(-1)
        case .nextPreset: stepPreset(1)
        case .captureCurrent: captureCurrent()
        case .captureAll: captureAll()
        case .cancelCapture: cancelCapture()
        case .installAPK: chooseAPK()
        case .zoomOut: zoomGallery(-1)
        case .zoomIn: zoomGallery(1)
        case .zoomFit: fitGallery()
        case .showCaptureDetail: showCaptureDetail()
        case .previousCapture: stepCaptureDetail(-1)
        case .nextCapture: stepCaptureDetail(1)
        case .openCaptureInPreview: openDetailInPreview()
        case .closeCaptureDetail: closeCaptureDetail()
        case .loadCaptures: chooseCaptureFolder()
        case .revealCaptures: revealCaptures()
        case .clearCaptures: clearCaptures()
        case .toggleLogcat:
            mainTab = .log
            toggleLogcat()
        case .refreshDevices:
            Task { await refreshDevices() }
        case .togglePhysicalScreen: setPhysicalScreen(!physicalScreen)
        case .toggleSeparateWindow: setSeparateWindow(!separateWindow)
        case .resetPhysicalScreen: resetPhysicalScreen()
        case .focusSearch:
            showActions = false
            focusSearch()
        case .showScreen: mainTab = .screen
        case .showCompare: mainTab = .compare
        case .showLogs: mainTab = .log
        case .showShortcuts: toggleShortcuts()
        }
    }

    func toggleShortcuts() {
        showActions = false
        showShortcuts.toggle()
    }

    func closeShortcuts() {
        showShortcuts = false
    }

    func toggleActions() {
        showShortcuts = false
        showActions.toggle()
        if !showActions {
            focusSearch()
        }
    }

    func closeActions() {
        guard showActions else { return }
        showActions = false
        focusSearch()
    }
}

// MARK: - Menu bar

struct AppCommands: Commands {
    @ObservedObject var state: AppState

    var body: some Commands {
        CommandGroup(replacing: .newItem) {}
        CommandMenu("동작") {
            Button("동작 패널") {
                state.toggleActions()
            }
            .keyboardShortcut("k", modifiers: .command)
            Divider()
            Button("시작") {
                state.start()
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!state.canStart)
            Button("중지") {
                state.stop()
            }
            .keyboardShortcut(".", modifiers: .command)
            .disabled(!state.running)
            Divider()
            item(.toggleFold)
            item(.previousPreset)
            item(.nextPreset)
            item(.focusSearch)
            Divider()
            item(.captureCurrent)
            item(.captureAll)
            item(.zoomOut)
            item(.zoomIn)
            item(.zoomFit)
            item(.showCaptureDetail)
            item(.previousCapture)
            item(.nextCapture)
            item(.openCaptureInPreview)
            item(.closeCaptureDetail)
            item(.loadCaptures)
            item(.revealCaptures)
            item(.clearCaptures)
            Divider()
            item(.installAPK)
            item(.toggleLogcat)
            item(.refreshDevices)
            item(.togglePhysicalScreen)
            item(.toggleSeparateWindow)
            item(.resetPhysicalScreen)
            Divider()
            item(.phoneBack)
            item(.phoneHome)
            Divider()
            item(.showScreen)
            item(.showCompare)
            item(.showLogs)
        }
        CommandGroup(replacing: .help) {
            item(.showShortcuts)
        }
    }

    @ViewBuilder
    private func item(_ action: AppAction) -> some View {
        if let shortcut = action.shortcut {
            Button(state.title(action)) {
                state.perform(action)
            }
            .keyboardShortcut(shortcut)
            .disabled(!state.isEnabled(action))
        } else {
            Button(state.title(action)) {
                state.perform(action)
            }
            .disabled(!state.isEnabled(action))
        }
    }
}

// MARK: - Actions panel

/// The list of all actions with their shortcuts, over the bottom-right corner
/// of the window. Type to filter, arrows and Return to run, Escape to close.
struct ActionsPanel: View {
    @EnvironmentObject private var state: AppState
    /// Room for the whole panel
    let maxHeight: CGFloat
    @State private var query = ""
    @State private var highlighted: AppAction?
    @State private var pointerAtOpen = NSEvent.mouseLocation

    private var actions: [AppAction] {
        let words = query.lowercased().split(separator: " ")
        return state.visibleActions.filter { action in
            let title = state.title(action).lowercased()
            return words.allSatisfy { title.contains($0) }
        }
    }

    private var current: AppAction? {
        let actions = self.actions
        if let highlighted, actions.contains(highlighted), state.isEnabled(highlighted) {
            return highlighted
        }
        return actions.first { state.isEnabled($0) }
    }

    var body: some View {
        let actions = self.actions
        let current = self.current

        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(spacing: 1) {
                        if actions.isEmpty {
                            Text("맞는 동작이 없습니다")
                                .font(Theme.small)
                                .foregroundStyle(Theme.text3)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                        }
                        ForEach(actions) { action in
                            ActionRow(action: action, highlighted: action == current) {
                                run(action)
                            } onHover: {
                                // Not for a row which appears under a
                                // pointer at rest: the keyboard decides
                                if NSEvent.mouseLocation != pointerAtOpen {
                                    highlighted = action
                                }
                            }
                            .id(action)
                        }
                    }
                    .padding(6)
                }
                .onChange(of: current) { value in
                    if let value {
                        proxy.scrollTo(value)
                    }
                }
            }
            .frame(maxHeight: min(CGFloat(max(actions.count, 1)) * 31 + 12, max(maxHeight - 39, 80)))

            Hairline()

            HStack(spacing: 8) {
                CommandField(
                    text: $query,
                    placeholder: "동작 검색…",
                    fontSize: 13,
                    label: "동작 검색",
                    focusOnAppear: true,
                    onMove: { move($0) },
                    onSubmit: {
                        if let current = self.current {
                            run(current)
                        }
                    },
                    onCancel: { state.closeActions() }
                )
                Keycaps(keys: ["esc"])
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
        }
        .frame(width: 320)
        .background {
            ZStack {
                VisualEffectBackground(material: .popover, blending: .withinWindow)
                Color(red: 0.12, green: 0.12, blue: 0.14).opacity(0.82)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.14)))
        .shadow(color: .black.opacity(0.45), radius: 24, y: 10)
        .accessibilityElement(children: .contain)
        .axLabel("동작 패널")
    }

    private func move(_ delta: Int) {
        let enabled = actions.filter { state.isEnabled($0) }
        guard !enabled.isEmpty else { return }
        let index = current.flatMap { enabled.firstIndex(of: $0) } ?? 0
        highlighted = enabled[(index + delta + enabled.count) % enabled.count]
    }

    private func run(_ action: AppAction) {
        guard state.isEnabled(action) else { return }
        state.closeActions()
        state.perform(action)
    }
}

private struct ActionRow: View {
    @EnvironmentObject private var state: AppState
    let action: AppAction
    let highlighted: Bool
    let run: () -> Void
    let onHover: () -> Void

    var body: some View {
        let enabled = state.isEnabled(action)

        Button(action: run) {
            HStack(spacing: 8) {
                Image(systemName: action == .run && state.running ? "stop.fill" : action.symbol)
                    .font(.system(size: 12))
                    .foregroundStyle(highlighted ? Theme.text : Theme.text2)
                    .frame(width: 18)
                Text(state.title(action))
                    .font(Theme.body)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Keycaps(keys: state.keys(action))
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(highlighted ? Theme.selected : Color.clear,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.38)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { inside in
            if inside && enabled {
                onHover()
            }
        }
        .axLabel("동작: \(state.title(action))")
    }
}
