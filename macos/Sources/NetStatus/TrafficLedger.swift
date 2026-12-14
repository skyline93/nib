import Foundation

/// Cumulative traffic accounting (F8).
///
/// Three scopes:
/// - session: since app launch (memory only)
/// - today:   per calendar day, persisted in UserDefaults, resettable
/// - boot:    read live from kernel counters (Snapshot.rxTotal/txTotal)
final class TrafficLedger: ObservableObject {
    @Published private(set) var sessionRx: UInt64 = 0
    @Published private(set) var sessionTx: UInt64 = 0
    @Published private(set) var todayRx: UInt64 = 0
    @Published private(set) var todayTx: UInt64 = 0

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let day = "ns.ledger.day"
        static let rx = "ns.ledger.rx"
        static let tx = "ns.ledger.tx"
    }

    init() {
        // Restore today's totals if we're still on the same calendar day.
        if defaults.string(forKey: Keys.day) == Self.dayString() {
            todayRx = Self.int(defaults, Keys.rx)
            todayTx = Self.int(defaults, Keys.tx)
        }
    }

    /// Feed one frame's deltas. Called from the monitor's onSample hook.
    func record(rx: UInt64, tx: UInt64) {
        rollIfNeeded()
        sessionRx += rx
        sessionTx += tx
        todayRx += rx
        todayTx += tx
        persist()
    }

    func resetToday() {
        todayRx = 0
        todayTx = 0
        persist()
    }

    // MARK: - Internals

    private func rollIfNeeded() {
        let today = Self.dayString()
        if defaults.string(forKey: Keys.day) != today {
            todayRx = 0
            todayTx = 0
        }
        defaults.set(today, forKey: Keys.day)
    }

    private func persist() {
        defaults.set(Int(exactly: todayRx) ?? 0, forKey: Keys.rx)
        defaults.set(Int(exactly: todayTx) ?? 0, forKey: Keys.tx)
    }

    private static func dayString() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private static func int(_ d: UserDefaults, _ key: String) -> UInt64 {
        guard let v = d.object(forKey: key) as? Int else { return 0 }
        return UInt64(max(0, v))
    }
}
