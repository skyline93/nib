// Per-cluster CPU utilisation from Mach's per-CPU tick counters (public
// API; the E/P split comes from the hw.perflevel sysctls).
//
// The CPU, GPU and memory readers in this directory are adapted from
// omlx (apps/omlx-mac/Sources/Menubar/SystemStatsSampler.swift, Apache-2.0).

import Darwin.Mach
import Foundation

/// Per-cluster CPU utilisation from Mach's per-CPU tick counters.
public struct CPUSampler {

    public struct Ticks: Equatable, Sendable {
        public var busy: UInt64
        public var total: UInt64

        public init(busy: UInt64, total: UInt64) {
            self.busy = busy
            self.total = total
        }
    }

    public struct Usage: Equatable, Sendable {
        public var efficiency: Double
        public var performance: Double
        public var total: Double
    }

    private var previous: [Ticks]?
    public let efficiencyCoreCount: Int

    public init() {
        efficiencyCoreCount = Self.readEfficiencyCoreCount()
    }

    /// Returns nil on the first call (no baseline) and whenever the kernel
    /// counters are unavailable; every later call is a delta against the
    /// previous tick, so the first tick after a long gap still yields a
    /// valid average over that window.
    public mutating func sample() -> Usage? {
        guard let ticks = Self.readTicks() else { return nil }
        defer { previous = ticks }
        guard let previous else { return nil }
        return Self.clusterUsage(
            previous: previous, current: ticks, efficiencyCoreCount: efficiencyCoreCount
        )
    }

    /// Logical-CPU count of the efficiency cluster. Apple Silicon enumerates
    /// the E cluster first in Mach's per-CPU arrays; `hw.perflevel1` is the
    /// efficiency level whenever two performance levels exist. 0 (Intel or
    /// unknown) makes every core count as P.
    static func readEfficiencyCoreCount() -> Int {
        var levels: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("hw.nperflevels", &levels, &size, nil, 0) == 0,
              levels >= 2
        else {
            return 0
        }
        var count: Int32 = 0
        size = MemoryLayout<Int32>.size
        guard sysctlbyname("hw.perflevel1.logicalcpu", &count, &size, nil, 0) == 0 else {
            return 0
        }
        return Int(count)
    }

    /// Cumulative busy/total ticks per logical CPU, in kernel enumeration
    /// order (E cluster first on Apple Silicon).
    public static func readTicks() -> [Ticks]? {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &cpuCount,
            &info,
            &infoCount
        )
        guard result == KERN_SUCCESS, let info else { return nil }
        defer {
            vm_deallocate(
                mach_task_self_,
                vm_address_t(bitPattern: info),
                vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            )
        }

        let stride = Int(CPU_STATE_MAX)
        var ticks: [Ticks] = []
        ticks.reserveCapacity(Int(cpuCount))
        for cpu in 0..<Int(cpuCount) {
            let base = cpu * stride
            let user = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            let system = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            let nice = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            let idle = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            let busy = user &+ system &+ nice
            ticks.append(Ticks(busy: busy, total: busy &+ idle))
        }
        return ticks
    }

    /// Average busy fraction per cluster between two tick readings. The
    /// counters are 32-bit in the kernel and wrap; a wrapped or shrunk
    /// counter invalidates that CPU's delta, and a reading with no usable
    /// delta at all yields nil.
    public static func clusterUsage(
        previous: [Ticks],
        current: [Ticks],
        efficiencyCoreCount: Int
    ) -> Usage? {
        guard previous.count == current.count, !current.isEmpty else {
            return nil
        }
        var eBusy = 0.0, eTotal = 0.0
        var pBusy = 0.0, pTotal = 0.0
        for index in current.indices {
            let prev = previous[index]
            let cur = current[index]
            guard cur.total > prev.total, cur.busy >= prev.busy else { continue }
            let busy = Double(cur.busy - prev.busy)
            let total = Double(cur.total - prev.total)
            if index < efficiencyCoreCount {
                eBusy += busy
                eTotal += total
            } else {
                pBusy += busy
                pTotal += total
            }
        }
        let allBusy = eBusy + pBusy
        let allTotal = eTotal + pTotal
        guard allTotal > 0 else { return nil }
        return Usage(
            efficiency: eTotal > 0 ? min(1, eBusy / eTotal) : 0,
            performance: pTotal > 0 ? min(1, pBusy / pTotal) : 0,
            total: min(1, allBusy / allTotal)
        )
    }

    /// Busy fraction per logical CPU between two readings, in enumeration
    /// order. Diagnostic counterpart of `clusterUsage`.
    public static func perCoreUsage(previous: [Ticks], current: [Ticks]) -> [Double] {
        guard previous.count == current.count else { return [] }
        return zip(previous, current).map { prev, cur in
            guard cur.total > prev.total, cur.busy >= prev.busy else { return 0 }
            return min(1, Double(cur.busy - prev.busy) / Double(cur.total - prev.total))
        }
    }
}
