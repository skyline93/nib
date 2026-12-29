import Foundation

public enum NetworkScale {
    /// Bar fill 0...1 for a transfer rate. With a known link speed the bar
    /// is link utilisation; without one it is share of the recent window's
    /// peak, floored at 1 MB/s so an idle link doesn't amplify noise.
    public static func fraction(rate: Double, linkSpeedBps: UInt64, windowPeak: Double) -> Double {
        guard rate.isFinite, rate > 0 else { return 0 }
        if linkSpeedBps > 0 {
            return min(1, rate * 8 / Double(linkSpeedBps))
        }
        return min(1, rate / max(windowPeak, 1_048_576))
    }
}
