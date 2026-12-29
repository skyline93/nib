import Foundation

/// Fixed-capacity sample window behind the sparklines.
public enum History {

    /// Append one sample, dropping the oldest once the window is full.
    public static func append(_ series: inout [Double], _ value: Double, capacity: Int) {
        guard capacity > 0 else { return }
        series.append(value)
        let overflow = series.count - capacity
        if overflow > 0 {
            series.removeFirst(overflow)
        }
    }
}

/// Display formatting for every number the panels show. Pure, unit-tested.
public enum Format {

    /// 0.153 → "15%"; nil → "–"
    public static func percent(_ fraction: Double?) -> String {
        guard let fraction, fraction.isFinite else { return "–" }
        return "\(Int((min(1, max(0, fraction)) * 100).rounded()))%"
    }

    /// 51_539_607_552 → "48" (whole binary GiB for physical memory totals)
    public static func wholeGiB(_ bytes: UInt64) -> String {
        "\(Int((Double(bytes) / 1_073_741_824).rounded()))"
    }

    /// One decimal in binary GiB, e.g. "28.9".
    public static func gib(_ bytes: UInt64) -> String {
        String(format: "%.1f", Double(bytes) / 1_073_741_824)
    }

    /// "13.56 GB" / "730 MB" — decimal units, as macOS reports memory sizes.
    public static func decimalBytes(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_000_000_000
        if gb >= 1 {
            return String(format: "%.2f GB", gb)
        }
        return String(format: "%.0f MB", Double(bytes) / 1_000_000)
    }

    /// "12.3 MB/s"; below one kilobyte "0 B/s".
    public static func rate(_ bytesPerSecond: Double) -> String {
        let value = max(0, bytesPerSecond.isFinite ? bytesPerSecond : 0)
        if value < 1024 {
            return "\(Int(value.rounded())) B/s"
        }
        return scaled(value) + "/s"
    }

    /// "1.2 GB" / "340 MB"
    public static func total(_ bytes: UInt64) -> String {
        let value = Double(bytes)
        if value < 1024 {
            return "\(Int(value.rounded())) B"
        }
        return scaled(value)
    }

    /// "466 Mbps" / "1.0 Gbps"; 0 → "–" (driver reports no speed).
    public static func linkSpeed(_ bitsPerSecond: UInt64) -> String {
        guard bitsPerSecond > 0 else { return "–" }
        let mbps = Double(bitsPerSecond) / 1_000_000
        if mbps >= 1000 {
            return String(format: "%.1f Gbps", mbps / 1000)
        }
        return "\(Int(mbps.rounded())) Mbps"
    }

    /// "8d 18h" / "5h 12m" / "42m"
    public static func uptime(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds) / 60
        let hours = minutes / 60
        let days = hours / 24
        if days >= 1 {
            return "\(days)d \(hours % 24)h"
        }
        if hours >= 1 {
            return "\(hours)h \(minutes % 60)m"
        }
        return "\(max(0, minutes))m"
    }

    /// "3.50 · 2.67 · 2.33"
    public static func loadAverages(_ loads: [Double]) -> String {
        guard !loads.isEmpty else { return "–" }
        return loads.map { String(format: "%.2f", $0) }.joined(separator: " · ")
    }

    /// History window caption: 60 samples at 1 s → "60s"; at 0.5 s → "30s".
    /// Empty history → empty string (caption shows no window).
    public static func window(sampleCount: Int, interval: TimeInterval) -> String {
        guard sampleCount > 1, interval > 0 else { return "" }
        return "\(Int((Double(sampleCount) * interval).rounded()))s"
    }

    private static func scaled(_ value: Double) -> String {
        let units = ["KB", "MB", "GB", "TB", "PB"]
        var value = value / 1024
        var index = 0
        while value >= 1024, index < units.count - 1 {
            value /= 1024
            index += 1
        }
        return String(format: "%.1f %@", value, units[index])
    }
}
