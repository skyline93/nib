import SwiftUI

/// Fixed width of every panel, and of the popover that stacks them.
let panelWidth: CGFloat = 280

/// System colours throughout, so the panels follow light/dark appearance
/// and the user's accent colour without Nib defining a palette of its own.
enum Palette {
    static let text = Color(nsColor: .labelColor)
    static let textSecondary = Color(nsColor: .secondaryLabelColor)
    static let textTertiary = Color(nsColor: .tertiaryLabelColor)
    static let accent = Color(nsColor: .controlAccentColor)
    static let separator = Color(nsColor: .separatorColor)
    static let track = Color(nsColor: .tertiaryLabelColor).opacity(0.18)

    static let orange = Color(nsColor: .systemOrange)
    static let blue = Color(nsColor: .systemBlue)
    static let green = Color(nsColor: .systemGreen)
    static let cyan = Color(nsColor: .systemCyan)
    static let red = Color(nsColor: .systemRed)
    static let purple = Color(nsColor: .systemPurple)
}

enum Typeface {
    static func text(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    /// Monospaced digits and units, so values keep their columns as they change.
    static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

enum MetricSize {
    static let caption: CGFloat = 10
    static let footnote: CGFloat = 9.5
    static let callout: CGFloat = 12
    static let label: CGFloat = 11.5
}

extension View {
    /// Standard panel box: fixed width, 14 pt side padding, 8 pt vertical.
    func panelBox() -> some View {
        padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(width: panelWidth)
    }
}
