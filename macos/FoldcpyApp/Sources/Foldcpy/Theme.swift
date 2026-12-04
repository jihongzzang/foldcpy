import AppKit
import SwiftUI

/// The look of the app: dark, translucent, one accent colour.
enum Theme {
    /// The colour of the app icon; used for the selection, the primary action
    /// and the focus only
    static let accent = Color(red: 0.51, green: 0.49, blue: 1.0)

    static let text = Color.white.opacity(0.92)
    static let text2 = Color.white.opacity(0.64)
    static let text3 = Color.white.opacity(0.46)

    static let hairline = Color.white.opacity(0.09)
    static let panel = Color.white.opacity(0.045)
    static let control = Color.white.opacity(0.075)
    static let controlHover = Color.white.opacity(0.12)
    static let hover = Color.white.opacity(0.055)
    static let selected = accent.opacity(0.28)

    static let warning = Color(red: 0.98, green: 0.76, blue: 0.36)
    static let danger = Color(red: 1.0, green: 0.48, blue: 0.45)
    static let ok = Color(red: 0.42, green: 0.84, blue: 0.56)

    static let body = Font.system(size: 13)
    static let small = Font.system(size: 12)
    static let caption = Font.system(size: 11)
    static let digits = Font.system(size: 11).monospacedDigit()

    static let fade = Animation.easeOut(duration: 0.16)
}

/// Blurred window background.
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blending: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.state = .active
        view.material = material
        view.blendingMode = blending
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blending
    }
}

struct Hairline: View {
    var vertical = false

    var body: some View {
        Rectangle()
            .fill(Theme.hairline)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

/// A keyboard shortcut drawn as small keycaps ("⌘", "⇧", "C").
struct Keycaps: View {
    let keys: [String]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(keys, id: \.self) { key in
                Text(key)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.text2)
                    .frame(minWidth: 12)
                    .padding(.horizontal, 4)
                    .frame(height: 18)
                    .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Buttons

/// Neutral button: quiet fill, brighter on hover.
struct QuietButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        Chrome(configuration: configuration, prominent: prominent)
    }

    private struct Chrome: View {
        let configuration: Configuration
        let prominent: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: prominent ? .semibold : .regular))
                .foregroundStyle(prominent ? Color.white : Theme.text)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(fill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.38)
                .contentShape(Rectangle())
                .onHover { hovered = $0 }
                .animation(Theme.fade, value: hovered)
        }

        private var fill: Color {
            if prominent {
                return Theme.accent.opacity(hovered && enabled ? 1 : 0.86)
            }
            return hovered && enabled ? Theme.controlHover : Theme.control
        }
    }
}

/// Icon-only button.
struct IconButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 8)
        }
        .buttonStyle(QuietButtonStyle())
        .help(label)
        .axLabel(label)
    }
}

/// Segmented switch.
struct Segmented<Value: Hashable>: View {
    let items: [(value: Value, title: String)]
    let selection: Value?
    var fill = false
    let label: String
    let onSelect: (Value) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.value) { item in
                let selected = item.value == selection
                Button {
                    onSelect(item.value)
                } label: {
                    Text(item.title)
                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Theme.text : Theme.text2)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .frame(maxWidth: fill ? .infinity : nil)
                        .frame(height: 22)
                        .background(selected ? Color.white.opacity(0.14) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .axLabel(item.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Theme.control, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .animation(Theme.fade, value: selection)
        .accessibilityElement(children: .contain)
        .axLabel(label)
    }
}

/// Text field on the dark surface.
struct DarkField: View {
    let placeholder: String
    @Binding var text: String
    var monospaced = false
    var label: String
    var onSubmit: () -> Void = {}

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(monospaced ? .system(size: 12).monospacedDigit() : Theme.small)
            .foregroundStyle(Theme.text)
            .autocorrectionDisabled()
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(Theme.control, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.hairline))
            .onSubmit(onSubmit)
            .axLabel(label)
    }
}

/// A setting that is on or off: title and switch on one line, the
/// explanation under them.
struct SwitchRow: View {
    let title: String
    let detail: String
    let isOn: Bool
    var enabled = true
    let onChange: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding(get: { isOn }, set: onChange)) {
                Text(title)
                    .font(Theme.small)
                    .foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .tint(Theme.accent)
            .disabled(!enabled)
            .axLabel(title)
            Text(detail)
                .font(Theme.caption)
                .foregroundStyle(Theme.text3)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .opacity(enabled ? 1 : 0.6)
    }
}

/// Window size class, in a quiet tint.
struct SizeClassBadge: View {
    let sizeClass: SizeClass
    /// Smaller, for the cards of the gallery
    var compact = false

    private var color: Color {
        switch sizeClass {
        case .compact: return Color(red: 0.50, green: 0.72, blue: 1.0)
        case .medium: return Color(red: 0.98, green: 0.76, blue: 0.40)
        case .expanded: return Color(red: 0.47, green: 0.86, blue: 0.62)
        }
    }

    var body: some View {
        Text(sizeClass.rawValue)
            .font(.system(size: compact ? 10 : 11, weight: .medium))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, compact ? 5 : 6)
            .frame(height: compact ? 15 : 18)
            .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

// MARK: - Command field

/// Borderless text field which reports the arrow keys, Return and Escape
/// (the search field and the field of the actions panel).
struct CommandField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    var fontSize: CGFloat = 15
    var label: String
    var focusOnAppear = false
    var onMove: (Int) -> Void
    var onSubmit: () -> Void
    var onCancel: () -> Void
    var onCreate: (NSTextField) -> Void = { _ in }

    final class Field: NSTextField {
        var focusOnAppear = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard focusOnAppear, let window else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window === window else { return }
                window.makeFirstResponder(self)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: CommandField

        init(_ parent: CommandField) {
            self.parent = parent
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)):
                parent.onMove(-1)
            case #selector(NSResponder.moveDown(_:)):
                parent.onMove(1)
            case #selector(NSResponder.insertNewline(_:)):
                parent.onSubmit()
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onCancel()
            default:
                return false
            }
            return true
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.delegate = context.coordinator
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: fontSize)
        field.textColor = NSColor.white.withAlphaComponent(0.92)
        field.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [
                .foregroundColor: NSColor.white.withAlphaComponent(0.4),
                .font: NSFont.systemFont(ofSize: fontSize),
            ]
        )
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.cell?.usesSingleLineMode = true
        field.focusOnAppear = focusOnAppear
        field.setAccessibilityLabel(label)
        field.setAccessibilityIdentifier(label)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        onCreate(field)
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text {
            field.stringValue = text
        }
    }
}

extension View {
    /// Name of a control for assistive technologies. It is also set as the
    /// identifier (AXIdentifier), which scripts can read as a plain string.
    func axLabel(_ label: String) -> some View {
        accessibilityLabel(label).accessibilityIdentifier(label)
    }
}
