import SwiftUI

// NOTE: must NOT be named main.swift — Swift reserves that filename for
// top-level code, and `@main` is rejected inside it (see PLAN.md §11).

/// Composition root: owns settings, sampling, accounting and notifications,
/// and wires the monitor's sample hook into ledger + notifier.
final class AppModel: ObservableObject {
    let settings = Settings()
    let ledger = TrafficLedger()
    let monitor: NetworkMonitor
    let notifier: Notifier

    init() {
        notifier = Notifier(settings: settings)
        monitor = NetworkMonitor(settings: settings)
        monitor.onSample = { [weak self] snap in
            guard let self else { return }
            self.ledger.record(rx: snap.rxDelta, tx: snap.txDelta)
            self.notifier.check(rxRate: snap.rxRate, txRate: snap.txRate)
        }
    }
}

/// Small UI state holder. NOTE: `@State`/`@Binding` are macros in recent
/// SDKs and the CommandLineTools toolchain ships no SwiftUI macro plugin,
/// so we use property-wrapper-based state (`@StateObject`) instead —
/// see PLAN.md §11.
final class PanelUI: ObservableObject {
    @Published var showSettings = false
    @Published var launchAtLogin = LaunchAtLogin.isEnabled
    /// Physical interface names for the settings page; refreshed on appear
    /// (avoids running getifaddrs on every render).
    @Published var interfaceNames: [String] = []
}

@main
struct NetStatusApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            StatusPanelView(model: model)
        } label: {
            MenuBarLabel(monitor: model.monitor)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Native menubar label: SF Symbol arrows + monospaced numbers.
/// Observes the monitor directly (AppModel publishes nothing). Paused state
/// shows a pause symbol instead (F1 / F11).
///
/// Width stability: each rate is drawn inside a *fixed-width slot* sized to
/// the widest possible string ("999.9 MB"). The number keeps its natural
/// length — "2.0 KB", not "002.0 KB" — and is right-aligned in the slot, so
/// the unit column stays aligned while the menubar item's width never
/// changes, whatever the rate does.
struct MenuBarLabel: View {
    /// Match the system menubar font size so the item lines up with other
    /// menubar entries (follows the user's Accessibility menubar size).
    static let fontSize = NSFont.menuBarFont(ofSize: 0).pointSize

    /// SF Mono for the whole readout: digits, dot, space and unit letters
    /// share a single advance width, so the columns line up exactly.
    static let font = Font(NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular))

    /// Width of the slot a rate is drawn in — the widest string it can hold
    /// ("999.9 MB", eight monospaced characters). Measured from the font
    /// rather than hard-coded, so the slot stays correct for any menubar
    /// font size.
    static let slotWidth = slotWidthForWidestString()

    @ObservedObject var monitor: NetworkMonitor

    var body: some View {
        if monitor.isPaused {
            Image(systemName: "pause.fill")
        } else if let snap = monitor.snapshot {
            HStack(spacing: 3) {
                Image(systemName: "arrow.down")
                rateText(snap.rxRate)
                Image(systemName: "arrow.up")
                rateText(snap.txRate)
            }
        } else {
            Image(systemName: "network")
        }
    }

    /// One rate readout: natural-length text, right-aligned in a slot whose
    /// width is constant.
    private func rateText(_ rate: Double) -> some View {
        Text(Formatting.menubarRate(rate))
            .font(Self.font)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: true)
            .frame(width: Self.slotWidth, alignment: .trailing)
    }

    /// Measures the widest string the slot has to hold. One extra point of
    /// slack keeps SwiftUI's own text metrics from clipping the last glyph.
    private static func slotWidthForWidestString() -> CGFloat {
        let nsFont = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let probe = NSAttributedString(string: "999.9 MB", attributes: [.font: nsFont])
        return ceil(probe.size().width) + 1
    }
}
