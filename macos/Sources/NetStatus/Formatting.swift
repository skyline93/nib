import Foundation

/// Human-readable byte formatting. Native-style compact strings for the
/// menubar ("12.3 MB") and full strings with unit suffix for the panel.
/// Units are fixed to bytes (F5 decision: no bits option).
enum Formatting {
    /// Compact rate for the menubar, e.g. "12.3 MB". Omits "/s" — the arrow
    /// symbols plus panel context carry the meaning.
    static func compactRate(_ bytesPerSec: Double) -> String {
        compactBytes(bytesPerSec)
    }

    /// Rate for the menubar slot, e.g. "2.0 KB" or "12.3 MB".
    ///
    /// The number keeps its natural length — a 2 KB rate reads "2.0 KB",
    /// never "002.0 KB". Width stability does not come from padding the
    /// digits; it comes from the *slot* the text is drawn in (see
    /// `MenuBarLabel`), which reserves a fixed width regardless of the
    /// string's length.
    ///
    /// To keep that slot's worst case bounded, the unit is promoted at
    /// 999.95 rather than 1000: at exactly 1000 the rounded value would be
    /// "1000.0" (six characters) and spill past the eight-character slot.
    /// Every unit is two letters, so "999.9 MB" is the widest string the
    /// slot ever has to hold and it never has to grow.
    static func menubarRate(_ bytesPerSec: Double) -> String {
        var value = max(0, bytesPerSec) / 1024.0
        var unit = "KB"
        let units = ["MB", "GB", "TB", "PB"]
        var i = 0
        while value >= 999.95 && i < units.count {
            value /= 1024.0
            unit = units[i]
            i += 1
        }
        if value >= 999.95 { value = 999.9 }   // beyond PB: clamp, never widen
        return String(format: "%.1f %@", value, unit)
    }

    /// Full rate for the panel, e.g. "12.3 MB/s".
    static func rate(_ bytesPerSec: Double) -> String {
        compactBytes(bytesPerSec) + "/s"
    }

    /// Cumulative byte counts, e.g. "1.1 GB".
    static func bytes(_ count: UInt64) -> String {
        compactBytes(Double(count))
    }

    private static func compactBytes(_ value: Double) -> String {
        let v = max(0.0, value)
        let units = ["B", "KB", "MB", "GB", "TB"]
        var scaled = v
        var idx = 0
        while scaled >= 1024.0 && idx < units.count - 1 {
            scaled /= 1024.0
            idx += 1
        }
        // One decimal below 100, none at/above — keeps menubar text stable.
        if scaled >= 100.0 || idx == 0 {
            return String(format: "%.0f %@", scaled, units[idx])
        }
        return String(format: "%.1f %@", scaled, units[idx])
    }

    /// "hh:mm:ss" uptime, same as the Python TUI.
    static func uptime(_ seconds: TimeInterval) -> String {
        let s = Int(seconds)
        return String(format: "%02d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }
}
