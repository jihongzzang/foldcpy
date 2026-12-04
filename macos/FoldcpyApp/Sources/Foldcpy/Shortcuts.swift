import SwiftUI

// MARK: - Content

/// One line of the shortcut help: what it does, and its keys (alternatives).
struct ShortcutRow: Identifiable {
    let title: String
    let keys: [[String]]
    var note: String?

    var id: String { title }
}

struct ShortcutGroup: Identifiable {
    let title: String
    let rows: [ShortcutRow]

    var id: String { title }
}

/// The groups of the app shortcuts in the help.
enum ShortcutHelpGroup: CaseIterable {
    case start
    case capture
    case window

    var title: String {
        switch self {
        case .start: return "시작과 기종"
        case .capture: return "캡처와 비교"
        case .window: return "기기와 보기"
        }
    }
}

extension AppAction {
    /// Where the action is listed in the shortcut help; nil for the actions
    /// without a shortcut. Exhaustive: a new action must be placed here.
    var helpGroup: ShortcutHelpGroup? {
        switch self {
        case .run, .toggleFold, .previousPreset, .nextPreset, .focusSearch:
            return .start
        case .captureCurrent, .captureAll, .zoomOut, .zoomIn, .zoomFit, .showCaptureDetail,
             .previousCapture, .nextCapture, .closeCaptureDetail, .loadCaptures, .revealCaptures, .clearCaptures:
            return .capture
        case .installAPK, .toggleLogcat, .refreshDevices, .showScreen, .showCompare, .showLogs, .showShortcuts:
            return .window
        // Listed with the phone screen (mouse and Escape)
        case .phoneBack, .phoneHome:
            return nil
        case .cancelCapture, .openCaptureInPreview, .togglePhysicalScreen, .toggleSeparateWindow, .resetPhysicalScreen:
            return nil
        }
    }

    /// When the shortcut works, if not everywhere.
    var helpNote: String? {
        switch self {
        case .run: return "⌘⏎는 어디서나"
        case .focusSearch: return "또는 그냥 입력"
        case .showCaptureDetail: return "비교에서 선택한 기종, 다시 누르면 닫기"
        case .previousCapture, .nextCapture, .closeCaptureDetail: return "크게 보기에서"
        default: return nil
        }
    }
}

extension AppState {
    /// The name of the action in the help, whatever the current state.
    func helpTitle(_ action: AppAction) -> String {
        switch action {
        case .run: return "시작"
        case .toggleFold: return "접기 / 펼치기"
        case .toggleLogcat: return "Logcat 시작 / 중지"
        default: return title(action)
        }
    }

    /// The app shortcuts, from the actions (and the few keys which are not
    /// actions: Stop, the list arrows, the actions panel).
    var appShortcutGroups: [ShortcutGroup] {
        ShortcutHelpGroup.allCases.map { group in
            var rows: [ShortcutRow] = []
            for action in AppAction.allCases where action.helpGroup == group && !action.keys.isEmpty {
                if action == .previousPreset {
                    rows.append(ShortcutRow(title: "기종 고르기", keys: [["↑"], ["↓"]], note: "목록에서"))
                }
                let keys = action == .run ? [action.keys, ["⌘", "⏎"]] : [action.keys]
                rows.append(ShortcutRow(title: helpTitle(action), keys: keys, note: action.helpNote))
                if action == .run {
                    rows.append(ShortcutRow(title: "중지", keys: [["⌘", "."]]))
                }
            }
            if group == .window {
                rows.append(ShortcutRow(title: "동작 패널 (모든 동작 목록)", keys: [["⌘", "K"]]))
            }
            return ShortcutGroup(title: group.title, rows: rows)
        }
    }

    static let phoneShortcuts: [ShortcutRow] = [
        ShortcutRow(title: "터치", keys: [["클릭"]]),
        ShortcutRow(title: "스와이프", keys: [["끌기"]]),
        ShortcutRow(title: "스크롤", keys: [["휠"], ["두 손가락"]], note: "마우스 휠, 트랙패드 두 손가락 스크롤"),
        ShortcutRow(title: "뒤로", keys: [["오른쪽 클릭"], ["esc"]]),
        ShortcutRow(title: "홈", keys: [["가운데 클릭"]]),
        ShortcutRow(title: "글자 입력", keys: [["그냥 입력"]], note: "영문·숫자·기호. 한글은 아직 안 됩니다"),
        ShortcutRow(title: "붙여넣기", keys: [["⌘", "V"]], note: "Mac 클립보드의 글자를 폰에 입력"),
        ShortcutRow(title: "특수 키", keys: [["⏎"], ["⌫"], ["←", "→", "↑", "↓"], ["tab"]],
                    note: "Home, End, PageUp, PageDown도 폰으로"),
        ShortcutRow(title: "Ctrl + 글자", keys: [["⌃", "A"], ["⌃", "C"]], note: "폰 앱의 Ctrl 단축키"),
    ]

    static let windowShortcuts: [ShortcutRow] = [
        ShortcutRow(title: "접기 / 펼치기", keys: [["MOD", "U"]]),
        ShortcutRow(title: "이전 / 다음 기종", keys: [["MOD", "["], ["MOD", "]"]]),
        ShortcutRow(title: "화면 회전", keys: [["MOD", "R"]]),
        ShortcutRow(title: "종료", keys: [["MOD", "Q"]]),
    ]
}

// MARK: - View

/// The shortcut help, over the whole window. Cmd+/ or Escape closes it.
struct ShortcutsPanel: View {
    @EnvironmentObject private var state: AppState
    let maxSize: CGSize

    var body: some View {
        VStack(spacing: 0) {
            header
            Hairline()
            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 16) {
                        sectionTitle("앱", detail: nil)
                        ForEach(state.appShortcutGroups) { group in
                            groupView(group.title, rows: group.rows)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                    VStack(alignment: .leading, spacing: 16) {
                        sectionTitle("화면 탭에서 폰 조작",
                                     detail: "폰 화면을 클릭하면 키보드 입력이 폰으로 갑니다(둘레가 보라색). "
                                         + "⌘ 단축키는 그대로 앱이 받고, ⌘F로 검색 칸에 돌아옵니다.")
                        groupView(nil, rows: AppState.phoneShortcuts)
                        sectionTitle("별도 창 모드",
                                     detail: "‘폰 화면을 별도 창으로’를 켰을 때 폰 화면 창에서. "
                                         + "MOD는 왼쪽 ⌥ 또는 왼쪽 ⌘입니다.",
                                     badge: state.separateWindow ? "켜짐" : "꺼짐")
                            .padding(.top, 4)
                        groupView(nil, rows: AppState.windowShortcuts)
                            .opacity(state.separateWindow ? 1 : 0.6)
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 18)
            }
        }
        .frame(width: min(maxSize.width, 820))
        .frame(maxHeight: maxSize.height)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            ZStack {
                VisualEffectBackground(material: .popover, blending: .withinWindow)
                Color(red: 0.12, green: 0.12, blue: 0.14).opacity(0.86)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.14)))
        .shadow(color: .black.opacity(0.45), radius: 24, y: 10)
        .accessibilityElement(children: .contain)
        .axLabel("단축키 도움말")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "keyboard")
                .font(.system(size: 13))
                .foregroundStyle(Theme.text2)
            Text("단축키")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.text)
            Spacer(minLength: 8)
            Button {
                state.closeShortcuts()
            } label: {
                HStack(spacing: 5) {
                    Text("닫기")
                        .font(Theme.small)
                        .foregroundStyle(Theme.text2)
                    Keycaps(keys: ["esc"])
                }
                .padding(.horizontal, 6)
                .frame(height: 26)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .axLabel("단축키 닫기")
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .frame(height: 44)
    }

    private func sectionTitle(_ title: String, detail: String?, badge: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
                if let badge {
                    Text(badge)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.text2)
                        .padding(.horizontal, 5)
                        .frame(height: 15)
                        .background(Theme.control, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
            }
            if let detail {
                Text(detail)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.text3)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func groupView(_ title: String?, rows: [ShortcutRow]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let title {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.text3)
                    .padding(.bottom, 2)
            }
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    if index > 0 {
                        Hairline()
                    }
                    rowView(row)
                }
            }
            .padding(.horizontal, 10)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func rowView(_ row: ShortcutRow) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title)
                    .font(Theme.small)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                if let note = row.note {
                    Text(note)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                ForEach(Array(row.keys.enumerated()), id: \.offset) { index, keys in
                    if index > 0 {
                        Text("/")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.text3)
                    }
                    Keycaps(keys: keys)
                }
            }
            .fixedSize()
        }
        .padding(.vertical, 5)
        .frame(minHeight: 28)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.title)
    }
}
