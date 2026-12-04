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
    /// The preset and fold state, nil for a custom size
    let presetID: String?
    let isCover: Bool?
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

    /// The device name without the common prefix, for narrow cards.
    var shortDeviceLabel: String {
        for prefix in ["Galaxy Z ", "Galaxy "] where deviceLabel.hasPrefix(prefix) {
            return String(deviceLabel.dropFirst(prefix.count))
        }
        return deviceLabel
    }

    /// Load a PNG saved by the app or by a script. The file name says which
    /// screen it is: "<preset id>-<main|cover>.png" ("fold8-main.png"), or the
    /// name the app gives ("03 Galaxy Z Fold8 펼침.png"). Nil for other files,
    /// and for custom sizes (the name does not give the density).
    static func load(url: URL, presets: [Preset]) -> Capture? {
        guard url.pathExtension.lowercased() == "png" else { return nil }
        // Korean file names may be decomposed (NFD)
        let name = url.deletingPathExtension().lastPathComponent.precomposedStringWithCanonicalMapping
        var match: (preset: Preset, cover: Bool)?
        if let dash = name.lastIndex(of: "-") {
            let id = String(name[..<dash])
            let side = String(name[name.index(after: dash)...])
            if side == "main" || side == "cover", let preset = presets.first(where: { $0.id == id }) {
                match = (preset, side == "cover")
            }
        }
        if match == nil {
            // "NN <label> <펼침|접힘>"
            var words = name.split(separator: " ").map(String.init)
            if words.count >= 3, words[0].allSatisfy(\.isNumber) {
                let side = words.removeLast()
                let label = words.dropFirst().joined(separator: " ")
                if side == "펼침" || side == "접힘", let preset = presets.first(where: { $0.label == label }) {
                    match = (preset, side == "접힘")
                }
            }
        }
        guard let match, let image = NSImage(contentsOf: url) else { return nil }
        let rep = image.representations.first
        let pixelSize = CGSize(width: rep?.pixelsWide ?? Int(image.size.width),
                               height: rep?.pixelsHigh ?? Int(image.size.height))
        guard pixelSize.width > 0, pixelSize.height > 0 else { return nil }
        return Capture(deviceLabel: match.preset.label, stateLabel: match.cover ? "접힘" : "펼침",
                       presetID: match.preset.id, isCover: match.cover,
                       screen: match.preset.screen(cover: match.cover),
                       url: url, image: image, pixelSize: pixelSize)
    }
}
