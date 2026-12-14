import Foundation
import Combine

/// User-facing settings, persisted in UserDefaults (PLAN.md §3).
/// Units are fixed to MB/s by decision (F5) — there is deliberately no
/// unit switch here.
final class Settings: ObservableObject {
    @Published var interval: Double {
        didSet { UserDefaults.standard.set(interval, forKey: Keys.interval) }
    }
    /// Explicitly selected physical interfaces. Empty = auto (all active).
    @Published var selectedInterfaces: [String] {
        didSet { UserDefaults.standard.set(selectedInterfaces, forKey: Keys.interfaces) }
    }
    @Published var thresholdEnabled: Bool {
        didSet { UserDefaults.standard.set(thresholdEnabled, forKey: Keys.thresholdEnabled) }
    }
    @Published var thresholdMBps: Double {
        didSet { UserDefaults.standard.set(thresholdMBps, forKey: Keys.thresholdMBps) }
    }

    private enum Keys {
        static let interval = "ns.interval"
        static let interfaces = "ns.interfaces"
        static let thresholdEnabled = "ns.thresholdEnabled"
        static let thresholdMBps = "ns.thresholdMBps"
    }

    init() {
        let d = UserDefaults.standard
        interval = d.object(forKey: Keys.interval) as? Double ?? 1.0
        selectedInterfaces = d.stringArray(forKey: Keys.interfaces) ?? []
        thresholdEnabled = d.bool(forKey: Keys.thresholdEnabled)
        thresholdMBps = d.object(forKey: Keys.thresholdMBps) as? Double ?? 50.0
    }
}
