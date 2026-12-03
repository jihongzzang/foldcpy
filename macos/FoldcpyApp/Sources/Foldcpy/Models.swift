import AppKit
import Foundation

/// One screen of a device: pixel size and density.
struct Screen: Hashable {
    var width: Int
    var height: Int
    var dpi: Int

    /// Pixels to dp, rounded like Android does (Configuration.screenWidthDp):
    /// (int) (px / density + 0.5f), with density = dpi * (1 / 160f).
    static func dp(px: Int, dpi: Int) -> Int {
        let density = Float(max(dpi, 1)) * (1.0 / 160.0 as Float)
        return Int(Float(px) / density + 0.5)
    }

    /// The pixel size for which Android reports the requested dp size. If no
    /// pixel size gives exactly that dp at this density, the closest one.
    static func px(dp: Int, dpi: Int) -> Int {
        let ideal = Int((Double(dp) * Double(dpi) / 160.0).rounded())
        var best = max(ideal, 1)
        var bestError = Int.max
        for candidate in [ideal, ideal - 1, ideal + 1, ideal - 2, ideal + 2] where candidate > 0 {
            let error = abs(Screen.dp(px: candidate, dpi: dpi) - dp)
            if error < bestError {
                best = candidate
                bestError = error
            }
        }
        return best
    }

    var dpWidth: Int { Screen.dp(px: width, dpi: dpi) }
    var dpHeight: Int { Screen.dp(px: height, dpi: dpi) }

    var widthClass: SizeClass { .width(dp: dpWidth) }
    var heightClass: SizeClass { .height(dp: dpHeight) }

    // Plain strings: no thousands separators
    var pixelText: String { "\(width)×\(height)" }
    var dpText: String { "\(dpWidth)×\(dpHeight)dp" }
    var dpPlainText: String { "\(dpWidth)×\(dpHeight)" }
}

/// Android window size classes (Material 3 breakpoints).
enum SizeClass: String {
    case compact = "Compact"
    case medium = "Medium"
    case expanded = "Expanded"

    static func width(dp: Int) -> SizeClass {
        dp < 600 ? .compact : dp < 840 ? .medium : .expanded
    }

    static func height(dp: Int) -> SizeClass {
        dp < 480 ? .compact : dp < 900 ? .medium : .expanded
    }
}

struct Preset: Identifiable, Hashable {
    let id: String
    let label: String
    let main: Screen
    let cover: Screen
    /// false when some values (typically the density) are estimates
    let verified: Bool

    func screen(cover isCover: Bool) -> Screen { isCover ? cover : main }

    /// Parse the output of `foldcpy-bin --fold=list`.
    static func parseList(_ text: String) -> [Preset] {
        let pattern = #"^(\S+)\s+(.+?)\s+(\d+)x(\d+)/(\d+)\s+(\d+)x(\d+)/(\d+)\s+(\w+)\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var presets: [Preset] = []
        for line in text.split(separator: "\n") {
            let s = String(line)
            let range = NSRange(s.startIndex..., in: s)
            guard let m = regex.firstMatch(in: s, range: range) else { continue }
            func str(_ i: Int) -> String {
                Range(m.range(at: i), in: s).map { String(s[$0]) } ?? ""
            }
            func int(_ i: Int) -> Int { Int(str(i)) ?? 0 }
            presets.append(Preset(
                id: str(1),
                label: str(2),
                main: Screen(width: int(3), height: int(4), dpi: int(5)),
                cover: Screen(width: int(6), height: int(7), dpi: int(8)),
                verified: str(9) == "verified"
            ))
        }
        return presets
    }
}

struct AdbDevice: Identifiable, Hashable {
    let serial: String
    let state: String
    let model: String

    var id: String { serial }
    var isReady: Bool { state == "device" }

    var title: String {
        let name = model.isEmpty ? serial : "\(model) (\(serial))"
        switch state {
        case "device": return name
        case "offline": return "\(name) · 오프라인"
        case "unauthorized": return "\(name) · 폰에서 허용 필요"
        default: return "\(name) · \(state)"
        }
    }

    /// Parse the output of `adb devices -l`.
    static func parseList(_ text: String) -> [AdbDevice] {
        var devices: [AdbDevice] = []
        for line in text.split(separator: "\n").dropFirst() {
            let fields = line.split(separator: " ", omittingEmptySubsequences: true)
            guard fields.count >= 2 else { continue }
            let model = fields
                .first { $0.hasPrefix("model:") }
                .map { String($0.dropFirst(6)).replacingOccurrences(of: "_", with: " ") } ?? ""
            devices.append(AdbDevice(serial: String(fields[0]), state: String(fields[1]), model: model))
        }
        return devices
    }
}

/// A screenshot of the app on one fold screen.
struct Capture: Identifiable {
    let id = UUID()
    let deviceLabel: String
    let stateLabel: String
    let screen: Screen
    let url: URL
    let image: NSImage
    /// Size of the PNG file (the video size)
    let pixelSize: CGSize

    /// The size of the display, oriented like the image (the app may have
    /// rotated the display).
    var displaySize: CGSize {
        let landscapeImage = pixelSize.width > pixelSize.height
        let landscapeScreen = screen.width > screen.height
        return landscapeImage == landscapeScreen
            ? CGSize(width: screen.width, height: screen.height)
            : CGSize(width: screen.height, height: screen.width)
    }

    /// The device could not encode this screen at its full size: the image
    /// has fewer pixels than the display (a 1-pixel alignment does not count).
    var isDownscaled: Bool {
        pixelSize.width < displaySize.width - 2 || pixelSize.height < displaySize.height - 2
    }

    var imagePixelText: String { "\(Int(pixelSize.width))×\(Int(pixelSize.height))" }
}
