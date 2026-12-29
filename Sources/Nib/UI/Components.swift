import SwiftUI

// Shared row and bar pieces of the stats panels.

// MARK: - Header and caption

struct PanelHeader: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(Typeface.text(MetricSize.caption, weight: .bold))
            .kerning(1)
            .foregroundStyle(Palette.accent)
            .frame(maxWidth: .infinity, alignment: .center)
    }
}

struct PanelCaption: View {
    let text: String
    let window: String

    var body: some View {
        Text(window.isEmpty ? text : "\(text) · \(window)")
            .font(Typeface.text(MetricSize.footnote))
            .foregroundStyle(Palette.textTertiary)
    }
}

// MARK: - Rows

/// Label and value over a thin capsule bar: label left, value right.
struct UsageBarRow: View {
    let label: String
    let value: String
    let fraction: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label)
                    .font(Typeface.text(MetricSize.callout, weight: .medium))
                    .foregroundStyle(Palette.text)
                Spacer()
                Text(value)
                    .font(Typeface.mono(MetricSize.callout))
                    .foregroundStyle(Palette.text)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Palette.track)
                    Capsule()
                        .fill(color)
                        .frame(width: max(4, geometry.size.width * min(1, max(0, fraction))))
                }
            }
            .frame(height: 5)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Label left, value right.
struct ValueRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .font(Typeface.text(MetricSize.callout))
                .foregroundStyle(Palette.textSecondary)
            Spacer()
            Text(value)
                .font(Typeface.mono(MetricSize.callout))
                .foregroundStyle(Palette.text)
        }
    }
}

/// Panel-width section rule (14 pt inset each side, like a padded Divider).
struct SectionRule: View {
    var body: some View {
        Rectangle()
            .fill(Palette.separator)
            .frame(width: panelWidth - 28, height: 1)
            .frame(width: panelWidth)
            .padding(.vertical, 4)
            .accessibilityHidden(true)
    }
}

// MARK: - Segmented bar

/// Stacked memory bar: one segment per category, sized by share of the total.
struct SegmentedUsageBar: View {
    let total: UInt64
    let segments: [(bytes: UInt64, color: Color)]

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 1) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                    let fraction = total > 0
                        ? Double(segment.bytes) / Double(total)
                        : 0
                    if fraction > 0.001 {
                        Rectangle()
                            .fill(segment.color)
                            .frame(width: max(2, geometry.size.width * fraction))
                    }
                }
                Spacer(minLength: 0)
            }
            .background(Palette.track)
            .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .frame(height: 9)
        .accessibilityHidden(true)
    }
}
