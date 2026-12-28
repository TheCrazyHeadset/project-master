import SwiftUI

/// The system's own colors and corners, so the app follows light, dark and the Mac's accent color.
enum Style {
    static let radius: CGFloat = 7, group: CGFloat = 10

    static let back = dynamic(0xF3F3F5, 0x1C1C1E)
    static let panel = dynamic(0xFFFFFF, 0x28282A)
    static let track = Color(nsColor: .tertiarySystemFill)
    static let line = Color(nsColor: .separatorColor)
    static let edge = Color(nsColor: .tertiaryLabelColor)
    static let text = Color(nsColor: .labelColor)
    static let muted = Color(nsColor: .secondaryLabelColor)
    static let accent = Color.accentColor
    static let selected = Color.accentColor.opacity(0.16)
    static let complete = Color(nsColor: .systemGreen)
    static let high = dynamic(0xC4271D, 0xFF6961)

    private static func dynamic(_ light: Int, _ dark: Int) -> Color {
        func ns(_ v: Int) -> NSColor {
            NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255,
                    blue: CGFloat(v & 255) / 255, alpha: 1)
        }
        return Color(nsColor: NSColor(name: nil) {
            $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? ns(dark) : ns(light)
        })
    }

    /// For words. A little darker than the bars in light mode, so they stay easy to read.
    static func color(_ s: Status) -> Color {
        switch s {
        case .ready: dynamic(0x0A6C80, 0x6AC4DC)
        case .working: accent
        case .blocked: dynamic(0x9A5200, 0xFFB340)
        case .done: dynamic(0x1C7340, 0x62D26F)
        }
    }

    static func bar(_ s: Status) -> Color {
        switch s {
        case .ready: Color(nsColor: .systemTeal)
        case .working: accent
        case .blocked: Color(nsColor: .systemOrange)
        case .done: complete
        }
    }

    static func bar(_ p: Priority) -> Color {
        switch p {
        case .high: Color(nsColor: .systemRed)
        case .normal: Color(nsColor: .systemBlue)
        case .low: Color(nsColor: .systemGray)
        }
    }
}

/// Plain text that acts as a link or row.
struct BareButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle()).opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension View {
    /// The standard Mac push button.
    @ViewBuilder func nativeButton(primary: Bool = false) -> some View {
        if primary { buttonStyle(.borderedProminent).controlSize(.large) } else { buttonStyle(.bordered).controlSize(.large) }
    }

    func box(_ radius: CGFloat = Style.radius, focused: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Style.panel, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Style.line))
            .overlay { if focused { shape.inset(by: -1.5).stroke(Style.accent.opacity(0.55), lineWidth: 3) } }
    }
}

struct FlatField: View {
    let prompt: String
    @Binding var text: String
    var size: CGFloat = 13
    var weight: Font.Weight = .regular
    var onSubmit: () -> Void = {}
    @FocusState private var focused: Bool

    var body: some View {
        TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(Style.muted))
            .textFieldStyle(.plain)
            .font(.system(size: size, weight: weight))
            .foregroundStyle(Style.text)
            .focused($focused)
            .onSubmit(onSubmit)
            .padding(.horizontal, 8)
            .frame(height: size + 15)
            .box(focused: focused)
    }
}

struct Rule: View {
    var vertical = false
    var body: some View {
        Style.line.frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

/// A Mac segmented control. The system one cannot dim a single choice, which the status picker needs.
struct Segments<T: Hashable>: View {
    let options: [T]
    let selection: T
    var fill = false
    let label: (T) -> String
    var count: (T) -> Int? = { _ in nil }
    var enabled: (T) -> Bool = { _ in true }
    let pick: (T) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { o in
                let on = o == selection
                Button { pick(o) } label: {
                    HStack(spacing: 4) {
                        Text(label(o)).fontWeight(on ? .medium : .regular)
                            .foregroundStyle(on ? Color.white : Style.text)
                        if let n = count(o) {
                            Text("\(n)").monospacedDigit().foregroundStyle(on ? Color.white : Style.muted)
                        }
                    }
                    .font(.system(size: 12))
                    .opacity(enabled(o) || on ? 1 : 0.4)
                    .fixedSize()
                    .padding(.horizontal, fill ? 5 : 10)
                    .frame(maxWidth: fill ? .infinity : nil, maxHeight: .infinity)
                    .background { if on { RoundedRectangle(cornerRadius: Style.radius - 2, style: .continuous).fill(Style.accent) } }
                }
                .buttonStyle(BareButton())
                .disabled(!enabled(o))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .frame(height: 28)
        .fixedSize(horizontal: !fill, vertical: true)
        .background(Style.track, in: RoundedRectangle(cornerRadius: Style.radius, style: .continuous))
    }
}
