import AppKit
import SwiftUI

/// What the detail view of the comparison shows.
enum CaptureDetail: Equatable {
    /// The latest unfolded and folded captures of a device
    case preset(String)
    /// One capture of a custom size
    case custom(UUID)
}

// MARK: - State

extension AppState {
    /// The devices with at least one capture, in the order of the device list.
    var capturedPresetIDs: [String] {
        let ids = Set(captures.compactMap(\.presetID))
        return presets.map(\.id).filter { ids.contains($0) }
    }

    /// What the detail view shows: unfolded first, then folded.
    var detailCaptures: [Capture] {
        switch captureDetail {
        case .preset(let id):
            return [false, true].compactMap { isCover in
                captures.last { $0.presetID == id && $0.isCover == isCover }
            }
        case .custom(let uuid):
            return captures.filter { $0.id == uuid }
        case nil:
            return []
        }
    }

    var detailVisible: Bool {
        mainTab == .compare && captureDetail != nil
    }

    var detailTitle: String {
        switch captureDetail {
        case .preset(let id):
            return presets.first { $0.id == id }?.label ?? id
        case .custom(let uuid):
            return captures.first { $0.id == uuid }.map { "직접 지정 · \($0.stateLabel)" } ?? "직접 지정"
        case nil:
            return ""
        }
    }

    /// "3/9": the device among the devices with captures.
    var detailPosition: String? {
        guard case .preset(let id) = captureDetail else { return nil }
        let ids = capturedPresetIDs
        guard let index = ids.firstIndex(of: id) else { return nil }
        return "\(index + 1)/\(ids.count)"
    }

    /// A card of the gallery was clicked.
    func openCaptureDetail(_ capture: Capture) {
        mainTab = .compare
        if let id = capture.presetID {
            showDetail(presetID: id)
        } else {
            captureDetail = .custom(capture.id)
        }
    }

    var canShowCaptureDetail: Bool {
        !captures.isEmpty
    }

    /// Space: the highlighted device, or the first one with captures.
    func showCaptureDetail() {
        guard canShowCaptureDetail else { return }
        let ids = capturedPresetIDs
        if let id = galleryFocusID, ids.contains(id) {
            mainTab = .compare
            showDetail(presetID: id)
        } else if let id = ids.first {
            mainTab = .compare
            showDetail(presetID: id)
        } else if let capture = captures.first {
            openCaptureDetail(capture)
        }
    }

    func canStepCaptureDetail(_ delta: Int) -> Bool {
        guard detailVisible, case .preset(let id) = captureDetail else { return false }
        let ids = capturedPresetIDs
        guard let index = ids.firstIndex(of: id) else { return false }
        return ids.indices.contains(index + delta)
    }

    /// The previous/next device with captures, in the order of the list.
    func stepCaptureDetail(_ delta: Int) {
        guard canStepCaptureDetail(delta), case .preset(let id) = captureDetail else { return }
        let ids = capturedPresetIDs
        guard let index = ids.firstIndex(of: id) else { return }
        showDetail(presetID: ids[index + delta])
    }

    func closeCaptureDetail() {
        captureDetail = nil
    }

    /// The PNG files of the detail view, in Preview.
    func openDetailInPreview() {
        let urls = detailCaptures.map(\.url)
        guard !urls.isEmpty else { return }
        let missing = urls.filter { !FileManager.default.fileExists(atPath: $0.path) }
        guard missing.isEmpty else {
            errorMessage = "PNG 파일이 없습니다. 옮기거나 지웠는지 확인해 주세요.\n\n"
                + missing.map(\.path).joined(separator: "\n")
            return
        }
        guard let preview = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview") else {
            // The default app for PNG files
            for url in urls where !NSWorkspace.shared.open(url) {
                errorMessage = "\(url.lastPathComponent) 파일을 열지 못했습니다."
            }
            return
        }
        NSWorkspace.shared.open(urls, withApplicationAt: preview, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard let error else { return }
            DispatchQueue.main.async { [weak self] in
                self?.errorMessage = "미리보기에서 열지 못했습니다: \(error.localizedDescription)"
            }
        }
    }

    /// Before starting, the device list follows the detail view. While
    /// running, choosing a device changes the phone screen: only the
    /// highlight of the gallery moves.
    private func showDetail(presetID: String) {
        if !running && !busy, presetID != selectedPresetID || customScreen != nil,
           let preset = presets.first(where: { $0.id == presetID }) {
            select(preset)
        }
        captureDetail = .preset(presetID)
        galleryFocusID = presetID
    }

    /// The device list changed (a click, the arrows, the shortcuts of the
    /// phone window): highlight its cards, and show it in the detail view.
    func focusGallery(on id: String?) {
        galleryFocusID = id
        // A capture-all run goes through every device: the detail view stays
        guard !busy, let id, case .preset(let current) = captureDetail, current != id,
              captures.contains(where: { $0.presetID == id })
        else {
            return
        }
        captureDetail = .preset(id)
    }

    /// Close the detail view when its captures are gone.
    func validateCaptureDetail() {
        switch captureDetail {
        case .preset(let id):
            if !captures.contains(where: { $0.presetID == id }) {
                captureDetail = nil
            }
        case .custom(let uuid):
            if !captures.contains(where: { $0.id == uuid }) {
                captureDetail = nil
            }
        case nil:
            break
        }
    }
}

// MARK: - Views

/// The toolbar of the comparison while the detail view is open.
struct CaptureDetailToolbar: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        HStack(spacing: 8) {
            Hairline(vertical: true)
                .frame(height: 16)
                .padding(.horizontal, 2)

            if state.detailPosition != nil {
                IconButton(symbol: "chevron.left", label: "이전 기종 캡처 (←)") {
                    state.stepCaptureDetail(-1)
                }
                .disabled(!state.canStepCaptureDetail(-1))
                IconButton(symbol: "chevron.right", label: "다음 기종 캡처 (→)") {
                    state.stepCaptureDetail(1)
                }
                .disabled(!state.canStepCaptureDetail(1))
            }

            Text(state.detailTitle)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .truncationMode(.tail)
            if let position = state.detailPosition {
                Text(position)
                    .font(Theme.digits)
                    .foregroundStyle(Theme.text3)
                    .fixedSize()
                    .help("캡처가 있는 기종 중 몇 번째인지")
            }

            Spacer(minLength: 8)

            ViewThatFits(in: .horizontal) {
                buttons(titled: true)
                buttons(titled: false)
            }
        }
        .accessibilityElement(children: .contain)
        .axLabel("크게 보기")
    }

    private func buttons(titled: Bool) -> some View {
        HStack(spacing: 8) {
            Button {
                state.openDetailInPreview()
            } label: {
                if titled {
                    Label("미리보기에서 열기", systemImage: "arrow.up.forward.app")
                } else {
                    Image(systemName: "arrow.up.forward.app")
                }
            }
            .buttonStyle(QuietButtonStyle())
            .help("원래 PNG 파일을 미리보기 앱에서 엽니다")
            .axLabel("미리보기에서 열기")

            Button {
                state.closeCaptureDetail()
            } label: {
                HStack(spacing: 6) {
                    Text("닫기")
                    Keycaps(keys: ["esc"])
                }
            }
            .buttonStyle(QuietButtonStyle())
            .help("비교로 돌아갑니다 (esc)")
            .axLabel("크게 보기 닫기")
        }
        .fixedSize()
    }
}

/// Where the screens of the detail view go: side by side, at one scale.
private struct DetailLayout {
    static let padding: CGFloat = 24
    static let spacing: CGFloat = 32
    static let imageInfoGap: CGFloat = 12
    /// Never larger than 1 point for 2 display pixels
    static let maxScale: CGFloat = 0.5

    /// Display pixels to points, the same for every screen
    let scale: CGFloat
    /// Room for the readout under a narrow screen (less in a small window)
    let minColumnWidth: CGFloat
    /// The tallest screen
    let imageAreaHeight: CGFloat

    /// The readout puts the pixels on their own line
    var stacked: Bool { minColumnWidth < 280 }
    var infoHeight: CGFloat { stacked ? 156 : 120 }

    func columnWidth(_ capture: Capture) -> CGFloat {
        max(capture.displaySize.width * scale, minColumnWidth)
    }

    /// The largest scale at which every screen and its readout fit in the size.
    init(_ captures: [Capture], size: CGSize) {
        let spacing = Self.spacing * CGFloat(max(captures.count - 1, 0))
        let width = size.width - Self.padding * 2
        let minColumn = min(300, max(180, (width - spacing) / CGFloat(max(captures.count, 1))))
        let info: CGFloat = minColumn < 280 ? 156 : 120
        let height = size.height - Self.padding * 2 - Self.imageInfoGap - info
        let tallest = captures.map(\.displaySize.height).max() ?? 1

        func totalWidth(_ scale: CGFloat) -> CGFloat {
            captures.map { max($0.displaySize.width * scale, minColumn) }.reduce(0, +) + spacing
        }
        var high = min(Self.maxScale, max(height, 1) / max(tallest, 1))
        if totalWidth(high) > width {
            var low: CGFloat = 0.005
            for _ in 0..<24 {
                let mid = (low + high) / 2
                if totalWidth(mid) <= width {
                    low = mid
                } else {
                    high = mid
                }
            }
            high = low
        }
        scale = high
        minColumnWidth = minColumn
        imageAreaHeight = tallest * high
    }
}

/// The unfolded and folded screens of one device, large, at the same
/// display-pixels-to-points scale (as in the gallery: a wide screen looks
/// wider), with the size, density and window size classes under each.
struct CaptureDetailView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        let captures = state.detailCaptures
        GeometryReader { geo in
            let layout = DetailLayout(captures, size: geo.size)
            HStack(alignment: .top, spacing: DetailLayout.spacing) {
                ForEach(captures) { capture in
                    DetailPane(capture: capture, layout: layout)
                }
            }
            .padding(DetailLayout.padding)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityElement(children: .contain)
        .axLabel("\(state.detailTitle) 크게 보기")
    }
}

private struct DetailPane: View {
    let capture: Capture
    let layout: DetailLayout

    var body: some View {
        let screen = capture.screen

        VStack(spacing: DetailLayout.imageInfoGap) {
            Image(nsImage: capture.image)
                .resizable()
                .interpolation(.high)
                .frame(width: capture.displaySize.width * layout.scale,
                       height: capture.displaySize.height * layout.scale)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14)))
                .frame(height: layout.imageAreaHeight, alignment: .bottom)
                .accessibilityLabel("\(capture.deviceLabel) \(capture.stateLabel) 화면")

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(capture.presetID == nil ? "직접 지정" : capture.stateLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Spacer(minLength: 4)
                    if capture.isDownscaled {
                        DownscaleNote(text: "영상 축소됨 \(capture.imagePixelText)")
                    }
                }
                ScreenStats(screen: screen, stacked: layout.stacked)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline))
            .frame(height: layout.infoHeight, alignment: .top)
            .accessibilityElement(children: .combine)
            .axLabel("\(capture.deviceLabel) \(capture.stateLabel)")
            .accessibilityValue("\(screen.pixelText) px, \(screen.dpPlainText) dp, \(String(screen.dpi)) dpi, "
                + "너비 \(screen.widthClass.rawValue), 높이 \(screen.heightClass.rawValue)"
                + (capture.isDownscaled ? ", 영상 축소됨 \(capture.imagePixelText)" : ""))
        }
        .frame(width: layout.columnWidth(capture))
    }
}
