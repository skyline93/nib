import AppKit
import NibKit

/// One metric in the status item: a vertical three-letter tag followed by
/// its bar(s).
struct GlyphSegment {
    let tag: String
    /// One fill fraction per bar; nil draws the empty track.
    let bars: [Double?]
}

/// The status-item readout: stacked tag + vertical bar per metric, drawn
/// side by side into one image. Each bar fills bottom-up against a
/// full-height track, 100% = full glyph height.
///
/// The image is a template, so the menu bar tints it for whatever is behind
/// it (light or dark wallpaper, translucent menu bar) without Nib having to
/// guess. Assigning an image re-composites the status item, so callers gate
/// assignments with `signature`, which captures the only inputs that can
/// change the pixels.
///
/// Adapted from omlx (apps/omlx-mac/Sources/Menubar/MenubarMetricGlyph.swift,
/// Apache-2.0).
enum StatusGlyph {

    /// Standard menu bar content height in points.
    static let height: CGFloat = 18

    /// Bar fill resolution: one step per Retina pixel row of the 18 pt
    /// glyph. The signature quantizes to this grid so sub-pixel jitter
    /// never forces a re-raster the eye couldn't see anyway.
    static let barLevelSteps = 36

    private static let tagGap: CGFloat = 3
    private static let barsWidth: CGFloat = 8
    private static let barSpacing: CGFloat = 2
    private static let groupGap: CGFloat = 6
    private static let radius: CGFloat = 2

    /// nil / non-finite → -1 (empty track).
    static func quantizedLevel(_ fraction: Double?) -> Int {
        guard let fraction, fraction.isFinite else { return -1 }
        return Int((min(1, max(0, fraction)) * Double(barLevelSteps)).rounded())
    }

    /// Cheap pixel-change detector: same signature ⇒ identical glyph.
    static func signature(_ segments: [GlyphSegment]) -> String {
        segments
            .map { segment in
                segment.tag + ":" + segment.bars.map { "\(quantizedLevel($0))" }.joined(separator: ",")
            }
            .joined(separator: "|")
    }

    static func image(_ segments: [GlyphSegment]) -> NSImage {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 6.5, weight: .bold),
            .foregroundColor: NSColor.black.withAlphaComponent(0.85),
        ]
        let columns = segments.map { segment -> (characters: [NSString], width: CGFloat) in
            let characters = segment.tag.map { String($0) as NSString }
            let width = characters
                .map { ceil($0.size(withAttributes: attributes).width) }
                .max() ?? 6
            return (characters, width)
        }
        let segmentWidths = zip(columns, segments).map { column, segment in
            column.width + tagGap + barsWidth(for: segment)
        }
        let width = segmentWidths.reduce(0, +)
            + groupGap * CGFloat(max(0, segments.count - 1)) + 2

        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            var originX: CGFloat = 0
            for (index, segment) in segments.enumerated() {
                drawTag(columns[index], attributes: attributes, originX: originX)

                let barWidth = singleBarWidth(for: segment)
                let barsLeft = originX + columns[index].width + tagGap
                for (barIndex, fraction) in segment.bars.enumerated() {
                    let barX = barsLeft + CGFloat(barIndex) * (barWidth + barSpacing)
                    NSColor.black.withAlphaComponent(0.18).setFill()
                    NSBezierPath(
                        roundedRect: NSRect(x: barX, y: 0, width: barWidth, height: height),
                        xRadius: radius,
                        yRadius: radius
                    ).fill()

                    let level = quantizedLevel(fraction)
                    guard level >= 0 else { continue }
                    let fillHeight = max(
                        1.5, height * CGFloat(level) / CGFloat(barLevelSteps)
                    )
                    NSColor.black.withAlphaComponent(0.9).setFill()
                    NSBezierPath(
                        roundedRect: NSRect(
                            x: barX, y: 0, width: barWidth, height: fillHeight
                        ),
                        xRadius: radius,
                        yRadius: radius
                    ).fill()
                }
                originX += segmentWidths[index] + groupGap
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    /// One character per equal vertical slot, top to bottom.
    private static func drawTag(
        _ column: (characters: [NSString], width: CGFloat),
        attributes: [NSAttributedString.Key: Any],
        originX: CGFloat
    ) {
        let slotHeight = height / CGFloat(max(1, column.characters.count))
        for (index, character) in column.characters.enumerated() {
            let size = character.size(withAttributes: attributes)
            let slotBottom = height - CGFloat(index + 1) * slotHeight
            character.draw(
                at: NSPoint(
                    x: originX + (column.width - size.width) / 2,
                    y: slotBottom + (slotHeight - size.height) / 2
                ),
                withAttributes: attributes
            )
        }
    }

    private static func barsWidth(for segment: GlyphSegment) -> CGFloat {
        let count = max(1, segment.bars.count)
        return CGFloat(count) * singleBarWidth(for: segment)
            + CGFloat(count - 1) * barSpacing
    }

    private static func singleBarWidth(for segment: GlyphSegment) -> CGFloat {
        let count = max(1, segment.bars.count)
        return (barsWidth - CGFloat(count - 1) * barSpacing) / CGFloat(count)
    }
}
