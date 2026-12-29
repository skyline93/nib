import NibKit
import SwiftUI

struct NetworkPanel: View {
    let snapshot: SystemSnapshot
    let interval: TimeInterval

    var body: some View {
        let network = snapshot.network
        VStack(alignment: .leading, spacing: 6) {
            PanelHeader(title: "网络")
            UsageBarRow(
                label: "下载",
                value: Format.rate(network.downloadRate),
                fraction: fraction(rate: network.downloadRate, history: network.downloadHistory),
                color: Palette.blue
            )
            UsageBarRow(
                label: "上传",
                value: Format.rate(network.uploadRate),
                fraction: fraction(rate: network.uploadRate, history: network.uploadHistory),
                color: Palette.green
            )
            PanelCaption(
                text: "下载（蓝色）/ 上传（绿色）",
                window: Format.window(
                    sampleCount: network.downloadHistory.count, interval: interval
                )
            )
            ZStack {
                Sparkline(values: network.uploadHistory, color: Palette.green, domain: domain)
                Sparkline(values: network.downloadHistory, color: Palette.blue, domain: domain)
            }
            Divider()
            ValueRow(label: "接口", value: interfaceLabel)
            ValueRow(label: "IP 地址", value: network.ipAddress ?? "–")
            ValueRow(label: "链路速率", value: Format.linkSpeed(network.linkSpeedBps))
            ValueRow(
                label: "本次启动",
                value: "↓ \(Format.total(network.sessionDownload)) · ↑ \(Format.total(network.sessionUpload))"
            )
            ValueRow(
                label: "今日",
                value: "↓ \(Format.total(network.todayDownload)) · ↑ \(Format.total(network.todayUpload))"
            )
            ValueRow(
                label: "峰值",
                value: "↓ \(Format.rate(network.peakDownload)) · ↑ \(Format.rate(network.peakUpload))"
            )
        }
        .panelBox()
    }

    private func fraction(rate: Double, history: [Double]) -> Double {
        NetworkScale.fraction(
            rate: rate,
            linkSpeedBps: snapshot.network.linkSpeedBps,
            windowPeak: history.max() ?? 0
        )
    }

    /// Both series share one Y scale so the two lines are comparable; the
    /// floor keeps an idle link from amplifying byte-level noise.
    private var domain: ClosedRange<Double> {
        let peak = max(
            snapshot.network.downloadHistory.max() ?? 0,
            snapshot.network.uploadHistory.max() ?? 0
        )
        return 0...max(peak * 1.05, 1024)
    }

    private var interfaceLabel: String {
        let network = snapshot.network
        guard network.isConnected, let name = network.interfaceName else {
            return "未连接"
        }
        switch network.interfaceKind {
        case .wifi: return "Wi-Fi · \(name)"
        case .ethernet: return "以太网 · \(name)"
        case .other: return name
        case .none: return "未连接"
        }
    }
}
