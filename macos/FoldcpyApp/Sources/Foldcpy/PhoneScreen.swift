import AppKit
import FoldcpyShim
import IOSurface
import QuartzCore
import SwiftUI

// MARK: - Frame file

/// Reads the video frames which the engine writes to a shared file
/// (--fold-embed, see app/src/fold_control.h).
///
/// Layout (little endian): magic "FCPYFRM1", u32 version (1), u32 header size
/// (pixels start there), u32 width, u32 height, u32 stride, u32 format
/// (1: BGRA8), u64 seq at offset 32 (odd while being written, 0 before the
/// first frame). The file may grow, never shrinks.
///
/// The file is polled at 60 Hz on a background queue: reading the sequence
/// number costs nothing when the screen does not change. A new frame is
/// copied into one of three IOSurfaces, which a CALayer displays without
/// another copy.
final class FrameReader {
    private static let magic = Array("FCPYFRM1".utf8)
    private static let minHeader = 64

    let path: String
    private let queue = DispatchQueue(label: "foldcpy.frames", qos: .userInteractive)
    private var timer: DispatchSourceTimer?

    // Accessed on the queue only
    private var fd: Int32 = -1
    private var map: UnsafeMutableRawPointer?
    private var mapSize = 0
    private var lastSeq: UInt64 = 0
    private var surfaces: [IOSurface] = []
    private var surfaceWidth = 0
    private var surfaceHeight = 0
    private var nextSurface = 0
    /// A frame is on its way to the main thread
    private var delivering = false
    /// Frames are copied only while a view shows them
    private var active = false

    /// Called on the main thread with each new frame.
    var onFrame: ((IOSurface, Int, Int) -> Void)?

    init(path: String) {
        self.path = path
    }

    deinit {
        timer?.cancel()
        unmap()
    }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .nanoseconds(16_666_667), leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in
            self?.poll()
        }
        timer.resume()
        self.timer = timer
    }

    func stop() {
        timer?.cancel()
        timer = nil
        queue.async { [self] in
            unmap()
            surfaces.removeAll()
        }
    }

    /// Start or stop copying the frames. When started, the current frame is
    /// delivered again (for a view which has just appeared).
    func setActive(_ on: Bool) {
        queue.async { [self] in
            active = on
            if on {
                lastSeq = 0
            }
        }
    }

    // MARK: Queue

    private func unmap() {
        if let map {
            munmap(map, mapSize)
        }
        map = nil
        mapSize = 0
        if fd >= 0 {
            close(fd)
        }
        fd = -1
    }

    /// Open the file (the engine creates it after it starts), or map it again
    /// if it has grown.
    private func mapFile() -> Bool {
        if fd < 0 {
            fd = open(path, O_RDONLY)
            if fd < 0 {
                return false
            }
        }
        var info = stat()
        guard fstat(fd, &info) == 0 else { return false }
        let size = Int(info.st_size)
        guard size >= Self.minHeader else { return false }
        if map != nil && size <= mapSize {
            return true
        }
        if let map {
            munmap(map, mapSize)
            self.map = nil
            mapSize = 0
        }
        let pointer = mmap(nil, size, PROT_READ, MAP_SHARED, fd, 0)
        guard let pointer, pointer != MAP_FAILED else { return false }
        map = pointer
        mapSize = size
        return true
    }

    private func poll() {
        guard active, !delivering else { return }
        if map == nil && !mapFile() {
            return
        }
        guard let base = map else { return }

        let seq = foldcpy_load_acquire_u64(base + 32)
        guard seq != 0, seq & 1 == 0, seq != lastSeq else { return }

        for (index, byte) in Self.magic.enumerated() where base.load(fromByteOffset: index, as: UInt8.self) != byte {
            return
        }
        func u32(_ offset: Int) -> Int {
            Int(UInt32(littleEndian: base.load(fromByteOffset: offset, as: UInt32.self)))
        }
        let version = u32(8)
        let header = u32(12)
        let width = u32(16)
        let height = u32(20)
        let stride = u32(24)
        let format = u32(28)
        guard version == 1, format == 1, header >= Self.minHeader,
              width > 0, height > 0, width <= 16384, height <= 16384, stride >= width * 4
        else {
            return
        }
        let needed = header + stride * height
        if needed > mapSize {
            // The file has grown: map it again, and read the frame at the
            // next poll
            _ = mapFile()
            return
        }

        if width != surfaceWidth || height != surfaceHeight || surfaces.isEmpty {
            surfaces = (0..<3).compactMap { _ in Self.makeSurface(width: width, height: height) }
            surfaceWidth = width
            surfaceHeight = height
            nextSurface = 0
            guard surfaces.count == 3 else {
                surfaces.removeAll()
                return
            }
        }
        let surface = surfaces[nextSurface]

        surface.lock(options: [], seed: nil)
        let destination = surface.baseAddress
        let destinationStride = surface.bytesPerRow
        let rowBytes = width * 4
        let source = UnsafeRawPointer(base + header)
        if destinationStride == stride {
            memcpy(destination, source, stride * height)
        } else {
            for row in 0..<height {
                memcpy(destination + row * destinationStride, source + row * stride, rowBytes)
            }
        }
        surface.unlock(options: [], seed: nil)

        // Discard the copy if the engine has written meanwhile
        foldcpy_fence_acquire()
        guard foldcpy_load_acquire_u64(base + 32) == seq else { return }

        lastSeq = seq
        nextSurface = (nextSurface + 1) % surfaces.count
        delivering = true
        DispatchQueue.main.async { [weak self] in
            self?.onFrame?(surface, width, height)
            self?.queue.async {
                self?.delivering = false
            }
        }
    }

    private static let colorSpace: CFData? = CGColorSpace(name: CGColorSpace.sRGB)?.copyICCData()

    private static func makeSurface(width: Int, height: Int) -> IOSurface? {
        let properties: [IOSurfacePropertyKey: Any] = [
            .width: width,
            .height: height,
            .bytesPerElement: 4,
            // 'BGRA'
            .pixelFormat: UInt32(0x4247_5241),
        ]
        guard let surface = IOSurface(properties: properties) else { return nil }
        if let colorSpace {
            // Android renders in sRGB: without this, the colours would be
            // those of the Mac display
            IOSurfaceSetValue(unsafeBitCast(surface, to: IOSurfaceRef.self), "IOSurfaceColorSpace" as CFString, colorSpace)
        }
        return surface
    }
}

// MARK: - Input

/// Commands of the phone screen view, sent to the engine by AppState.
enum PhoneInput {
    case touch(String, Int, Int)
    case scroll(Int, Int, Double, Double)
    case key(Bool, Int, Int)
    case text(String)
    case back
    case home

    var command: String {
        switch self {
        case .touch(let action, let x, let y):
            return "touch \(action) \(x) \(y)"
        case .scroll(let x, let y, let h, let v):
            return "scroll \(x) \(y) \(Self.format(h)) \(Self.format(v))"
        case .key(let down, let code, let meta):
            return "key \(down ? "down" : "up") \(code)" + (meta != 0 ? " \(meta)" : "")
        case .text(let text):
            return "text \(text)"
        case .back:
            return "back"
        case .home:
            return "home"
        }
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.4f", value)
    }
}

// MARK: - View

/// The live phone screen: aspect-fit in the view, mouse and keyboard go to
/// the phone. Takes the keyboard focus when clicked; Cmd shortcuts still go
/// to the menus.
final class PhoneScreenNSView: NSView {
    /// Set while the window is saved as a PNG (FOLDCPY_SNAPSHOT): the image
    /// of a layer is not drawn by cacheDisplay, so draw it by hand
    static var snapshotting = false

    weak var state: AppState?

    private let imageLayer = CALayer()
    private let borderLayer = CALayer()
    private var surface: IOSurface?
    /// The size of the video, in pixels
    private(set) var videoSize: CGSize?
    private var touching = false
    /// Special keys which are down, to send their release
    private var keysDown: Set<UInt16> = []

    private static let noActions: [String: CAAction] = [
        "contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "frame": NSNull(),
        "borderColor": NSNull(), "borderWidth": NSNull(), "hidden": NSNull(),
    ]

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        imageLayer.contentsGravity = .resize
        imageLayer.magnificationFilter = .linear
        imageLayer.minificationFilter = .linear
        imageLayer.backgroundColor = NSColor.black.cgColor
        imageLayer.actions = Self.noActions
        imageLayer.isHidden = true
        borderLayer.actions = Self.noActions
        borderLayer.cornerRadius = 5
        borderLayer.borderWidth = 1
        borderLayer.isHidden = true
        layer?.addSublayer(borderLayer)
        layer?.addSublayer(imageLayer)
        updateBorder()
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("폰 화면")
        setAccessibilityIdentifier("폰 화면")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }
    // The frames are layer contents: nothing to draw (see draw(_:))
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {}
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func show(_ surface: IOSurface, width: Int, height: Int) {
        self.surface = surface
        let size = CGSize(width: width, height: height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.contents = surface
        imageLayer.isHidden = false
        borderLayer.isHidden = false
        if size != videoSize {
            videoSize = size
            layoutImage()
        }
        CATransaction.commit()
    }

    func clear() {
        surface = nil
        videoSize = nil
        imageLayer.contents = nil
        imageLayer.isHidden = true
        borderLayer.isHidden = true
    }

    /// The image, aspect-fit, centered, with a margin.
    var imageRect: CGRect {
        guard let videoSize, videoSize.width > 0, videoSize.height > 0 else { return .zero }
        let area = bounds.insetBy(dx: 16, dy: 16)
        guard area.width > 0, area.height > 0 else { return .zero }
        let scale = min(area.width / videoSize.width, area.height / videoSize.height)
        let width = (videoSize.width * scale).rounded()
        let height = (videoSize.height * scale).rounded()
        return CGRect(x: (area.midX - width / 2).rounded(), y: (area.midY - height / 2).rounded(),
                      width: width, height: height)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layoutImage()
        CATransaction.commit()
    }

    private func layoutImage() {
        let rect = imageRect
        imageLayer.frame = rect
        borderLayer.frame = rect.insetBy(dx: -3, dy: -3)
    }

    private func updateBorder() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let focused = window?.firstResponder === self && window?.isKeyWindow == true
        borderLayer.borderColor = focused
            ? NSColor(red: 0.51, green: 0.49, blue: 1.0, alpha: 0.75).cgColor
            : NSColor.white.withAlphaComponent(0.09).cgColor
        borderLayer.borderWidth = focused ? 1.5 : 1
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        if let window {
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(windowKeyChanged),
                                                       name: name, object: window)
            }
        }
        updateBorder()
    }

    @objc private func windowKeyChanged(_ notification: Notification) {
        updateBorder()
        reportFocus()
    }

    override func becomeFirstResponder() -> Bool {
        DispatchQueue.main.async { [weak self] in
            self?.updateBorder()
            self?.reportFocus()
        }
        return true
    }

    override func resignFirstResponder() -> Bool {
        releaseInput()
        DispatchQueue.main.async { [weak self] in
            self?.updateBorder()
            self?.reportFocus()
        }
        return true
    }

    private func reportFocus() {
        let focused = window?.firstResponder === self && window?.isKeyWindow == true
        if state?.phoneFocused != focused {
            state?.phoneFocused = focused
        }
    }

    /// Release a touch or keys still down (focus lost, view removed).
    func releaseInput() {
        if touching {
            touching = false
            if let last = lastTouch {
                state?.sendPhoneInput(.touch("up", last.0, last.1))
            }
        }
        for code in keysDown {
            if let android = Self.specialKeys[code] {
                state?.sendPhoneInput(.key(false, android, 0))
            }
        }
        keysDown.removeAll()
    }

    // MARK: Mouse

    private var lastTouch: (Int, Int)?

    /// The point of the video under the pointer (clamped to the image), and
    /// whether the pointer is over the image.
    private func videoPoint(_ event: NSEvent) -> (x: Int, y: Int, inside: Bool)? {
        guard let videoSize else { return nil }
        let rect = imageRect
        guard rect.width > 0, rect.height > 0 else { return nil }
        let point = convert(event.locationInWindow, from: nil)
        let x = (point.x - rect.minX) / rect.width * videoSize.width
        let y = (point.y - rect.minY) / rect.height * videoSize.height
        let clampedX = Int(min(max(x, 0), videoSize.width - 1))
        let clampedY = Int(min(max(y, 0), videoSize.height - 1))
        return (clampedX, clampedY, rect.contains(point))
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let point = videoPoint(event), point.inside else { return }
        touching = true
        lastTouch = (point.x, point.y)
        state?.sendPhoneInput(.touch("down", point.x, point.y))
    }

    private var lastMoveTime: TimeInterval = 0

    override func mouseDragged(with event: NSEvent) {
        guard touching, let point = videoPoint(event) else { return }
        guard lastTouch.map({ $0 != (point.x, point.y) }) ?? true else { return }
        // At most one move per 8 ms: the device may drop events sent in
        // bursts (the release carries the last position anyway)
        guard event.timestamp - lastMoveTime >= 0.008 else { return }
        lastMoveTime = event.timestamp
        lastTouch = (point.x, point.y)
        state?.sendPhoneInput(.touch("move", point.x, point.y))
    }

    override func mouseUp(with event: NSEvent) {
        guard touching else { return }
        touching = false
        let point = videoPoint(event).map { ($0.x, $0.y) } ?? lastTouch
        if let point {
            state?.sendPhoneInput(.touch("up", point.0, point.1))
        }
        lastTouch = nil
    }

    override func rightMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if videoPoint(event)?.inside == true {
            state?.sendPhoneInput(.back)
        }
    }

    override func otherMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if event.buttonNumber == 2, videoPoint(event)?.inside == true {
            state?.sendPhoneInput(.home)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard let point = videoPoint(event), point.inside, let videoSize else { return }
        var h = Double(-event.scrollingDeltaX)
        var v = Double(event.scrollingDeltaY)
        if event.hasPreciseScrollingDeltas {
            // A trackpad gives points: make the content follow the fingers.
            // One scroll unit moves the content by about 64 dp on Android.
            let pixelsPerPoint = Double(videoSize.width / max(imageRect.width, 1))
            let dpi = Double(state?.currentScreen?.dpi ?? 420)
            let pixelsPerUnit = 64 * dpi / 160
            let factor = pixelsPerPoint / pixelsPerUnit
            h *= factor
            v *= factor
        }
        guard h != 0 || v != 0 else { return }
        state?.sendPhoneInput(.scroll(point.x, point.y, h, v))
    }

    // MARK: Keyboard

    /// Mac key code → Android key code
    private static let specialKeys: [UInt16: Int] = [
        36: 66, 76: 66,     // Return, keypad Enter → ENTER
        51: 67,             // Delete → DEL (backspace)
        117: 112,           // Forward delete → FORWARD_DEL
        48: 61,             // Tab
        126: 19, 125: 20, 123: 21, 124: 22, // arrows
        116: 92, 121: 93,   // page up/down
        115: 122, 119: 123, // Home, End → MOVE_HOME, MOVE_END
    ]

    private static func metaState(_ flags: NSEvent.ModifierFlags) -> Int {
        var meta = 0
        if flags.contains(.shift) { meta |= 0x1 | 0x40 }       // SHIFT_ON | SHIFT_LEFT_ON
        if flags.contains(.option) { meta |= 0x2 | 0x10 }      // ALT_ON | ALT_LEFT_ON
        if flags.contains(.control) { meta |= 0x1000 | 0x2000 } // CTRL_ON | CTRL_LEFT_ON
        return meta
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) {
            // Not a menu shortcut
            super.keyDown(with: event)
            return
        }
        if event.keyCode == 53 {
            // Escape
            if !event.isARepeat {
                state?.sendPhoneInput(.back)
            }
            return
        }
        if let code = Self.specialKeys[event.keyCode] {
            keysDown.insert(event.keyCode)
            state?.sendPhoneInput(.key(true, code, Self.metaState(flags)))
            return
        }
        // Control + letter: a key with the Ctrl meta state (Ctrl+A, Ctrl+C...)
        if flags.contains(.control), let letter = event.charactersIgnoringModifiers?.lowercased().unicodeScalars.first,
           ("a"..."z").contains(letter) {
            let code = 29 + Int(letter.value - Character("a").unicodeScalars.first!.value)
            let meta = Self.metaState(flags)
            state?.sendPhoneInput(.key(true, code, meta))
            state?.sendPhoneInput(.key(false, code, meta))
            return
        }
        let text = Self.printable(event.characters ?? "")
        if !text.isEmpty {
            state?.sendPhoneInput(.text(text))
        }
    }

    override func keyUp(with event: NSEvent) {
        guard keysDown.remove(event.keyCode) != nil, let code = Self.specialKeys[event.keyCode] else { return }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        state?.sendPhoneInput(.key(false, code, Self.metaState(flags)))
    }

    /// Without control characters and the private characters of the
    /// function keys (F1, Help...).
    private static func printable(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { scalar in
            scalar.value >= 0x20 && scalar.value != 0x7F && !(0xF700...0xF8FF).contains(scalar.value)
        }))
    }

    /// Cmd+V: type the text of the clipboard on the phone.
    @objc func paste(_ sender: Any?) {
        guard let string = NSPasteboard.general.string(forType: .string) else { return }
        let lines = string.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
        for (index, line) in lines.enumerated() {
            if index > 0 {
                state?.sendPhoneInput(.key(true, 66, 0))
                state?.sendPhoneInput(.key(false, 66, 0))
            }
            let text = Self.printable(String(line))
            if !text.isEmpty {
                state?.sendPhoneInput(.text(text))
            }
        }
    }

    // MARK: Snapshot

    override func draw(_ dirtyRect: NSRect) {
        guard Self.snapshotting, let surface, let context = NSGraphicsContext.current?.cgContext else { return }
        let image = CIImage(ioSurface: surface)
        guard let cgImage = CIContext().createCGImage(image, from: image.extent) else { return }
        let rect = imageRect
        context.saveGState()
        // The view is flipped: draw the image upright
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(cgImage, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
        let border = NSBezierPath(roundedRect: rect.insetBy(dx: -3, dy: -3), xRadius: 5, yRadius: 5)
        NSColor(cgColor: borderLayer.borderColor ?? NSColor.clear.cgColor)?.setStroke()
        border.lineWidth = borderLayer.borderWidth
        border.stroke()
    }
}

/// The phone screen in SwiftUI. The frames come from AppState's reader.
struct PhoneScreenView: NSViewRepresentable {
    @EnvironmentObject private var state: AppState

    func makeNSView(context: Context) -> PhoneScreenNSView {
        let view = PhoneScreenNSView()
        view.state = state
        state.attachPhoneView(view)
        return view
    }

    func updateNSView(_ view: PhoneScreenNSView, context: Context) {}

    static func dismantleNSView(_ view: PhoneScreenNSView, coordinator: ()) {
        view.releaseInput()
        view.state?.detachPhoneView(view)
    }
}

// MARK: - Screen tab

struct ScreenToolbar: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        HStack(spacing: 8) {
            if let screen = state.currentScreen, state.screenTabShowsPhone {
                // Less detail when the window is narrow
                ViewThatFits(in: .horizontal) {
                    info(screen, detail: 3)
                    info(screen, detail: 2)
                    info(screen, detail: 1)
                    title.truncationMode(.middle)
                }
            }
            Spacer(minLength: 8)
            if state.screenTabShowsPhone {
                IconButton(symbol: "chevron.backward", label: "뒤로 (오른쪽 클릭, esc)") {
                    state.perform(.phoneBack)
                }
                .disabled(!state.isEnabled(.phoneBack))
                IconButton(symbol: "circle", label: "홈 (가운데 버튼 클릭)") {
                    state.perform(.phoneHome)
                }
                .disabled(!state.isEnabled(.phoneHome))
                Button {
                    state.captureCurrent()
                } label: {
                    Label("캡처", systemImage: "camera")
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(!state.canCapture)
                .help("지금 보이는 화면 한 장을 비교에 추가합니다 (⌘⇧C)")
                .axLabel("현재 화면 캡처")
            }
        }
    }

    private var title: some View {
        Text(state.currentScreenTitle)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Theme.text)
            .lineLimit(1)
    }

    /// Detail 1: dp; 2: px and dp; 3: px, dp, dpi and the width class.
    private func info(_ screen: Screen, detail: Int) -> some View {
        HStack(spacing: 8) {
            title.fixedSize()
            HStack(spacing: 6) {
                if detail >= 2 {
                    Text("\(screen.pixelText) px")
                }
                Text(screen.dpText)
                if detail >= 3 {
                    Text("\(String(screen.dpi))dpi")
                    SizeClassBadge(sizeClass: screen.widthClass, compact: true)
                }
            }
            .font(Theme.digits)
            .foregroundStyle(Theme.text2)
            .lineLimit(1)
            .fixedSize()
        }
        .accessibilityElement(children: .combine)
        .axLabel("현재 화면")
    }
}

struct ScreenTabView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Group {
            if state.screenTabShowsPhone {
                live
            } else if state.separateWindow {
                message(symbol: "macwindow.on.rectangle",
                        title: "폰 화면이 별도 창에 뜹니다",
                        detail: state.running
                            ? "폰 화면 창에서 앱을 조작하세요. 이 창에서 보려면 중지한 뒤 앱 · 기기에서 ‘폰 화면을 별도 창으로’를 끄세요."
                            : "앱 · 기기의 ‘폰 화면을 별도 창으로’가 켜져 있습니다. 끄면 이 자리에 폰 화면이 뜹니다.")
            } else {
                message(symbol: "rectangle.split.2x1",
                        title: "시작하면 폰 화면이 여기에 뜹니다",
                        detail: startHint)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.22))
    }

    private var startHint: String {
        if state.emulatorStarting {
            return "에뮬레이터를 켜는 중입니다. 켜지면 ⏎ 로 시작하세요."
        }
        if !state.hasReadyDevice {
            return state.devices.contains { $0.state == "unauthorized" }
                ? "폰에서 USB 디버깅을 허용한 뒤 앱 · 기기에서 새로고침하세요."
                : "폰을 USB로 연결하거나 앱 · 기기에서 에뮬레이터를 켜세요."
        }
        if state.running {
            return "폰에 연결하는 중입니다…"
        }
        return "왼쪽에서 기종을 고르고 ⏎ 로 시작하세요. 화면을 클릭하면 마우스와 키보드로 조작할 수 있습니다."
    }

    private var live: some View {
        VStack(spacing: 0) {
            ZStack {
                PhoneScreenView()
                if !state.phoneHasFrame {
                    VStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(state.running && !state.ready ? "폰에 연결하는 중입니다…" : "화면을 기다리는 중입니다…")
                            .font(Theme.small)
                            .foregroundStyle(Theme.text2)
                    }
                    .allowsHitTesting(false)
                }
            }
            Hairline()
            focusHint
        }
    }

    private var focusHint: some View {
        HStack(spacing: 8) {
            Image(systemName: "keyboard")
                .font(.system(size: 11))
                .foregroundStyle(state.phoneFocused ? Theme.accent : Theme.text3)
            Text(state.phoneFocused
                 ? "키보드 입력이 폰으로 갑니다. ⌘ 단축키는 앱이 받습니다."
                 : "화면을 클릭하면 마우스와 키보드로 폰을 조작합니다.")
                .foregroundStyle(state.phoneFocused ? Theme.text : Theme.text3)
                .lineLimit(1)
            Spacer(minLength: 8)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    keyHint(["esc"], "뒤로")
                    Text("오른쪽 클릭 뒤로 · 가운데 클릭 홈")
                        .foregroundStyle(Theme.text3)
                        .lineLimit(1)
                        .fixedSize()
                }
                keyHint(["esc"], "뒤로")
                Color.clear.frame(width: 0, height: 0)
            }
        }
        .font(Theme.caption)
        .padding(.horizontal, 12)
        .frame(height: 28)
        .animation(Theme.fade, value: state.phoneFocused)
        .accessibilityElement(children: .combine)
        .axLabel("키보드 입력 상태")
    }

    private func keyHint(_ keys: [String], _ title: String) -> some View {
        HStack(spacing: 4) {
            Keycaps(keys: keys)
            Text(title).foregroundStyle(Theme.text3)
        }
        .fixedSize()
    }

    private func message(symbol: String, title: String, detail: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.text3)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(detail)
                    .font(Theme.small)
                    .foregroundStyle(Theme.text2)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 420)
            }
        }
        .padding(24)
    }
}
