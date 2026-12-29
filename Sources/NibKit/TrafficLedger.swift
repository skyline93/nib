import Foundation

/// Traffic since local midnight, persisted in UserDefaults.
public final class TrafficLedger {

    private enum Keys {
        static let day = "nib.ledger.day"
        static let download = "nib.ledger.download"
        static let upload = "nib.ledger.upload"
    }

    /// UserDefaults writes are batched: one flush per this many ticks.
    private static let flushEvery = 30

    private let defaults: UserDefaults
    private let dayFormatter: DateFormatter
    private var day: String
    private var download: UInt64
    private var upload: UInt64
    private var pending = 0

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.dateFormat = "yyyy-MM-dd"
        day = dayFormatter.string(from: Date())
        if defaults.string(forKey: Keys.day) == day {
            download = Self.uint(defaults, Keys.download)
            upload = Self.uint(defaults, Keys.upload)
        } else {
            download = 0
            upload = 0
        }
    }

    public var todayDownload: UInt64 {
        rollIfNeeded()
        return download
    }

    public var todayUpload: UInt64 {
        rollIfNeeded()
        return upload
    }

    /// Feed one tick's deltas.
    public func record(download: UInt64, upload: UInt64) {
        rollIfNeeded()
        self.download += download
        self.upload += upload
        pending += 1
        if pending >= Self.flushEvery {
            flush()
        }
    }

    /// Write the totals out. Called on the batch cadence and at quit.
    public func flush() {
        defaults.set(day, forKey: Keys.day)
        defaults.set(Int(exactly: download) ?? 0, forKey: Keys.download)
        defaults.set(Int(exactly: upload) ?? 0, forKey: Keys.upload)
        pending = 0
    }

    private func rollIfNeeded() {
        let today = dayFormatter.string(from: Date())
        guard today != day else { return }
        day = today
        download = 0
        upload = 0
    }

    private static func uint(_ defaults: UserDefaults, _ key: String) -> UInt64 {
        guard let value = defaults.object(forKey: key) as? Int else { return 0 }
        return UInt64(max(0, value))
    }
}
