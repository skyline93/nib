import NibKit
import SwiftUI

struct MemoryPanel: View {
    let snapshot: SystemSnapshot

    var body: some View {
        let memory = snapshot.memory
        VStack(alignment: .leading, spacing: 6) {
            PanelHeader(title: "内存")
            HStack {
                Text("\(Format.gib(memory.usedBytes)) / \(Format.wholeGiB(memory.totalBytes)) GB")
                    .font(Typeface.mono(MetricSize.callout, weight: .semibold))
                    .foregroundStyle(Palette.text)
                Spacer()
                Text(Format.percent(memory.usedFraction))
                    .font(Typeface.mono(MetricSize.callout))
                    .foregroundStyle(Palette.textSecondary)
            }
            SegmentedUsageBar(
                total: memory.totalBytes,
                segments: [
                    (memory.wiredBytes, Palette.blue),
                    (memory.activeBytes, Palette.red),
                    (memory.compressedBytes, Palette.purple),
                ]
            )
            legendRow(color: Palette.blue, label: "已锁定", bytes: memory.wiredBytes)
            legendRow(color: Palette.red, label: "活跃", bytes: memory.activeBytes)
            legendRow(color: Palette.purple, label: "已压缩", bytes: memory.compressedBytes)
            legendRow(color: Palette.textTertiary.opacity(0.4), label: "空闲", bytes: memory.freeBytes)
        }
        .panelBox()
    }

    private func legendRow(color: Color, label: String, bytes: UInt64) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .font(Typeface.text(MetricSize.label))
                .foregroundStyle(Palette.textSecondary)
            Spacer()
            Text("\(Format.gib(bytes)) GB")
                .font(Typeface.mono(MetricSize.label))
                .foregroundStyle(Palette.text)
        }
    }
}
