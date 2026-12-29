// Uptime, load averages and thermal state — the small readings the CPU
// panel lists under its usage bars.

import Foundation

public enum HostSampler {

    /// Wall-clock uptime from kern.boottime (ProcessInfo.systemUptime stops
    /// while the machine sleeps, which reads oddly next to `uptime`).
    public static func readUptime() -> TimeInterval {
        var boottime = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &boottime, &size, nil, 0) == 0,
              boottime.tv_sec > 0
        else {
            return ProcessInfo.processInfo.systemUptime
        }
        let booted = TimeInterval(boottime.tv_sec)
        return max(0, Date().timeIntervalSince1970 - booted)
    }

    public static func readLoadAverages() -> [Double] {
        var loads = [Double](repeating: 0, count: 3)
        guard getloadavg(&loads, 3) == 3 else { return [] }
        return loads
    }

    public static func readThermalState() -> ThermalState {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .nominal
        }
    }
}
