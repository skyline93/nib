import AppKit
import NibKit
import SwiftUI

/// The whole popover: the panels of the metrics enabled in settings, stacked
/// with section rules. Value-driven from `AppModel`, which the status item
/// feeds once per sample. Settings and quit live in the status item's
/// right-click menu, not here.
struct PopoverView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var preferences: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let segments = preferences.orderedSegments
            if segments.isEmpty {
                NoMetrics()
            } else {
                ForEach(Array(segments.enumerated()), id: \.element) { index, segment in
                    if index > 0 {
                        SectionRule()
                    }
                    panel(for: segment)
                }
            }
        }
        // Pin the stack to the panel width. Without this, any width-flexible
        // child (a divider) makes the hosting controller's fitting width
        // echo whatever the popover proposed, leaving a dead right margin.
        .frame(width: panelWidth)
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func panel(for segment: StatusSegment) -> some View {
        switch segment {
        case .cpu:
            CPUPanel(snapshot: model.snapshot, interval: preferences.interval)
        case .gpu:
            GPUPanel(snapshot: model.snapshot)
        case .memory:
            MemoryPanel(snapshot: model.snapshot)
        case .network:
            NetworkPanel(snapshot: model.snapshot, interval: preferences.interval)
        }
    }
}

/// Shown when every metric is switched off, so the popover has no panel.
private struct NoMetrics: View {
    var body: some View {
        VStack(spacing: 8) {
            Text("未选择任何指标")
                .font(Typeface.text(MetricSize.callout, weight: .medium))
                .foregroundStyle(Palette.text)
            Text("状态栏和弹出面板只显示设置里勾选的指标")
                .font(Typeface.text(MetricSize.label))
                .foregroundStyle(Palette.textSecondary)
            OpenSettingsButton()
                .controlSize(.small)
        }
        .multilineTextAlignment(.center)
        .frame(width: panelWidth)
        .padding(.vertical, 16)
    }
}
