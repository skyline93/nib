import NibKit
import SwiftUI

struct CPUPanel: View {
    let snapshot: SystemSnapshot
    let interval: TimeInterval

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PanelHeader(title: "CPU")
            UsageBarRow(
                label: "E 核",
                value: Format.percent(snapshot.efficiencyUsage),
                fraction: snapshot.efficiencyUsage ?? 0,
                color: Palette.orange
            )
            UsageBarRow(
                label: "P 核",
                value: Format.percent(snapshot.performanceUsage),
                fraction: snapshot.performanceUsage ?? 0,
                color: Palette.blue
            )
            PanelCaption(
                text: "E（琥珀色）/ P（蓝色）使用率",
                window: Format.window(
                    sampleCount: snapshot.efficiencyHistory.count, interval: interval
                )
            )
            ZStack {
                Sparkline(values: snapshot.performanceHistory, color: Palette.blue, domain: 0...1)
                Sparkline(values: snapshot.efficiencyHistory, color: Palette.orange, domain: 0...1)
            }
            Divider()
            ValueRow(label: "热量", value: thermalLabel)
            ValueRow(label: "平均负载", value: Format.loadAverages(snapshot.loadAverages))
            ValueRow(label: "运行时长", value: Format.uptime(snapshot.uptimeSeconds))
        }
        .panelBox()
    }

    private var thermalLabel: String {
        switch snapshot.thermalState {
        case .nominal: return "正常"
        case .fair: return "轻微"
        case .serious: return "偏高"
        case .critical: return "严重"
        }
    }
}
