import NibKit
import SwiftUI

struct GPUPanel: View {
    let snapshot: SystemSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PanelHeader(title: "GPU")
            UsageBarRow(
                label: "GPU",
                value: Format.percent(snapshot.gpuUsage),
                fraction: snapshot.gpuUsage ?? 0,
                color: Palette.green
            )
            UsageBarRow(
                label: "GPU 内存",
                value: snapshot.gpuMemoryInUseBytes
                    .map { "\(Format.decimalBytes($0)) 使用中" } ?? "–",
                fraction: gpuMemoryFraction,
                color: Palette.cyan
            )
            PanelCaption(text: "GPU（绿色）/ GPU 内存（青色）", window: "")
            Sparkline(values: snapshot.gpuHistory, color: Palette.green, domain: 0...1)
        }
        .panelBox()
    }

    /// GPU memory is carved out of system memory, so its bar is its share
    /// of the machine total.
    private var gpuMemoryFraction: Double {
        guard let inUse = snapshot.gpuMemoryInUseBytes,
              snapshot.memory.totalBytes > 0
        else {
            return 0
        }
        return min(1, Double(inUse) / Double(snapshot.memory.totalBytes))
    }
}
