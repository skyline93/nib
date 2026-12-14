import SwiftUI

// MARK: - Chart primitives

/// Area + line sparkline drawn with Canvas (PLAN.md §5.1 — the Charts framework
/// is too old on macOS 13 for this; Canvas is dependency-free and fully
/// controllable). Always draws: a flat baseline when the window is all zeros,
/// so the card never looks "broken" while idle.
struct Sparkline: View {
    let values: [Double]
    var color: Color = .cyan
    var height: CGFloat = 30

    var body: some View {
        Canvas { ctx, size in
            guard !values.isEmpty else { return }
            let hi = max(values.max() ?? 0, 1.0)
            let n = values.count
            let inset: CGFloat = 1.5   // keep stroke off the edges

            var line = Path()
            if n < 2 {
                line.move(to: CGPoint(x: 0, y: size.height - inset))
                line.addLine(to: CGPoint(x: size.width, y: size.height - inset))
            } else {
                let step = (size.width - inset) / CGFloat(n - 1)
                for (i, v) in values.enumerated() {
                    let x = inset + CGFloat(i) * step
                    let frac = max(0, min(1, v / hi))
                    let y = size.height - inset - CGFloat(frac) * (size.height - 2 * inset)
                    if i == 0 {
                        line.move(to: CGPoint(x: x, y: y))
                    } else {
                        line.addLine(to: CGPoint(x: x, y: y))
                    }
                }
            }

            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            area.closeSubpath()

            ctx.fill(
                area,
                with: .linearGradient(
                    Gradient(colors: [color.opacity(0.30), color.opacity(0.02)]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
            ctx.stroke(
                line, with: .color(color),
                style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
            )
        }
        .frame(height: height)
    }
}

/// Thin capacity bar scaled to the running peak — steadier look than `Gauge`
/// and tinted per direction.
struct CapacityBar: View {
    let rate: Double
    let peak: Double
    var color: Color = .cyan

    var body: some View {
        GeometryReader { geo in
            let frac = peak > 0 ? min(rate / peak, 1.0) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.15))
                if frac > 0 {
                    Capsule()
                        .fill(color)
                        .frame(width: max(geo.size.width * CGFloat(frac), 4))
                }
            }
        }
        .frame(height: 5)
        .animation(.linear(duration: 0.2), value: rate)
    }
}

/// One direction (download/upload) as a tinted card: big rate, capacity bar,
/// sparkline, peak readout.
struct DirectionCard: View {
    let title: String
    let symbol: String
    let color: Color
    let rate: Double
    let peak: Double
    let history: [Double]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(color)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(Formatting.rate(rate))
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)

            CapacityBar(rate: rate, peak: peak, color: color)
            Sparkline(values: history, color: color)

            HStack {
                Text("Peak")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Text(Formatting.rate(peak))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(color.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(color.opacity(0.25), lineWidth: 1)
        )
    }
}

// MARK: - Panel

/// Dropdown detail panel (F7). Native macOS styling: system containers,
/// SF Symbols, secondary-color sublabels — no ASCII borders or block glyphs.
///
/// IMPORTANT (the old "UI never updates" bug): this view must observe
/// `NetworkMonitor` and `TrafficLedger` *directly*. `AppModel` itself never
/// publishes anything, so observing it alone froze the panel on first paint.
struct StatusPanelView: View {
    let settings: Settings
    let notifier: Notifier
    @ObservedObject var monitor: NetworkMonitor
    @ObservedObject var ledger: TrafficLedger
    @StateObject private var ui = PanelUI()

    init(model: AppModel) {
        self.settings = model.settings
        self.notifier = model.notifier
        self._monitor = ObservedObject(wrappedValue: model.monitor)
        self._ledger = ObservedObject(wrappedValue: model.ledger)
    }

    var body: some View {
        Group {
            if ui.showSettings {
                SettingsView(settings: settings, notifier: notifier, ui: ui) {
                    ui.showSettings = false
                }
            } else {
                dashboard
            }
        }
        .frame(width: 360)
        .padding(14)
    }

    // MARK: Dashboard

    private var dashboard: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if let snap = monitor.snapshot {
                HStack(spacing: 10) {
                    DirectionCard(
                        title: "Download", symbol: "arrow.down", color: .cyan,
                        rate: snap.rxRate, peak: snap.rxPeak, history: snap.rxHistory)
                    DirectionCard(
                        title: "Upload", symbol: "arrow.up", color: .green,
                        rate: snap.txRate, peak: snap.txPeak, history: snap.txHistory)
                }

                if !snap.interfaces.isEmpty {
                    sectionLabel("Interfaces")
                    ForEach(snap.interfaces, id: \.name) { iface in
                        interfaceRow(iface)
                    }
                }

                sectionLabel("Traffic")
                ledgerRows(snap)
            } else {
                Text("Waiting for first sample…")
                    .foregroundStyle(.secondary)
            }

            Divider()

            footer
        }
    }

    private var header: some View {
        let snap = monitor.snapshot
        return HStack(alignment: .firstTextBaseline) {
            Text("NetStatus")
                .font(.headline)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(snap.map { Formatting.uptime($0.uptime) } ?? "—")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Text("\(snap?.sampleCount ?? 0) samples")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func interfaceRow(_ iface: InterfaceStats) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "network")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text(iface.name)
                .font(.caption)
                .lineLimit(1)
            Spacer()
            ratePill(symbol: "arrow.down", text: Formatting.rate(iface.rxRate), color: .cyan)
            ratePill(symbol: "arrow.up", text: Formatting.rate(iface.txRate), color: .green)
            Text(Formatting.bytes(iface.rxTotal) + " / " + Formatting.bytes(iface.txTotal))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .monospacedDigit()
                .lineLimit(1)
        }
    }

    private func ratePill(symbol: String, text: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(color)
            Text(text)
                .foregroundStyle(color)
                .monospacedDigit()
        }
        .font(.caption)
    }

    private func ledgerRows(_ snap: Snapshot) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ledgerRow("Today", rx: ledger.todayRx, tx: ledger.todayTx, showReset: true)
            ledgerRow("Session", rx: ledger.sessionRx, tx: ledger.sessionTx)
            ledgerRow("Boot", rx: snap.rxTotal, tx: snap.txTotal)
        }
    }

    private func ledgerRow(_ label: String, rx: UInt64, tx: UInt64, showReset: Bool = false) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .leading)
            ratePill(symbol: "arrow.down", text: Formatting.bytes(rx), color: .cyan)
            ratePill(symbol: "arrow.up", text: Formatting.bytes(tx), color: .green)
            Spacer()
            if showReset {
                Button("Reset") { ledger.resetToday() }
                    .controlSize(.mini)
                    .buttonStyle(.borderless)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button {
                monitor.setPaused(!monitor.isPaused)
            } label: {
                Label(
                    monitor.isPaused ? "Resume" : "Pause",
                    systemImage: monitor.isPaused ? "play.fill" : "pause.fill")
            }
            Button {
                ui.showSettings = true
            } label: {
                Label("Settings", systemImage: "gearshape")
            }
            Spacer()
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .controlSize(.small)
    }
}