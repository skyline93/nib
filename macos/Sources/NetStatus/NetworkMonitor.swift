import Foundation
import Darwin
import Combine

/// One physical-interface sample from the kernel: raw (32-bit, wrapping)
/// counters plus whether a routable IPv4 address is currently assigned.
struct IfaceCounters {
    let name: String
    let rx: UInt32
    let tx: UInt32
    let hasAddress: Bool
}

/// Per-interface sample. Rates in bytes/sec; totals are cumulative-since-boot.
struct InterfaceStats {
    let name: String
    let rxRate: Double
    let txRate: Double
    let rxTotal: UInt64
    let txTotal: UInt64

    var totalRate: Double { rxRate + txRate }
}

/// Everything the UI needs for one refresh tick.
struct Snapshot {
    let timestamp: Date
    let uptime: TimeInterval     // seconds this monitor instance has run
    let sampleCount: Int
    let rxRate: Double
    let txRate: Double
    let rxTotal: UInt64         // cumulative since boot (monitored ifaces)
    let txTotal: UInt64
    let rxPeak: Double
    let txPeak: Double
    let rxDelta: UInt64         // bytes added this frame → feeds TrafficLedger
    let txDelta: UInt64
    let rxHistory: [Double]
    let txHistory: [Double]
    let interfaces: [InterfaceStats]
}

/// Samples kernel interface counters and derives transfer rates.
///
/// Data source is `getifaddrs()` — the same counters psutil exposes, so the
/// numbers are directly comparable with the Python TUI (PLAN.md §10).
/// Scope is physical interfaces only (`en*`, `IFF_RUNNING`); VPN/tunnel
/// interfaces are excluded because their traffic is already counted on the
/// underlying physical interface (F2 / stats-scope decision).
final class NetworkMonitor: ObservableObject {
    @Published var snapshot: Snapshot?
    @Published var isPaused: Bool = false

    /// Called after each live sample (not the priming sample). Used by
    /// AppModel to feed the ledger and threshold notifier.
    var onSample: ((Snapshot) -> Void)?

    static let historyLength = 60

    private let settings: Settings
    private var cancellables = Set<AnyCancellable>()

    /// Totals (wrap offset included) of the previous frame, per interface.
    private var prevCounters: [String: (rx: UInt64, tx: UInt64)] = [:]
    /// Raw counters of the previous frame — needed to detect 32-bit wraps.
    private var lastRaw: [String: (rx: UInt32, tx: UInt32)] = [:]
    /// Accumulated 2^32 per observed wrap, per interface. Never cleared, so
    /// boot totals stay correct across pause/resume and interface switches.
    private var wrapOffsets: [String: (rx: UInt64, tx: UInt64)] = [:]
    private var prevTime: TimeInterval?
    private var rxHistory: [Double] = []
    private var txHistory: [Double] = []
    private var rxPeak: Double = 0
    private var txPeak: Double = 0
    private var sampleCount: Int = 0
    private var timer: Timer?
    private let start = ProcessInfo.processInfo.systemUptime

    init(settings: Settings) {
        self.settings = settings

        // Refresh-interval changes rebuild the timer (F4).
        settings.$interval
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in self?.restartTimer() }
            .store(in: &cancellables)

        // Interface selection changes drop the baseline so the first frame
        // after a switch reports 0 rather than a huge catch-up rate (F3).
        settings.$selectedInterfaces
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in self?.resetBaseline() }
            .store(in: &cancellables)

        // Prime the baseline and publish it right away so the menubar label
        // and panel show "0 B/s" instead of a placeholder on first paint.
        snapshot = sample()
        startTimer()
    }

    // MARK: - Kernel interface scan

    /// One `getifaddrs` walk over all `en*` interfaces that are up + running:
    /// raw counters (from AF_LINK entries), plus whether a routable IPv4
    /// address is assigned (from AF_INET entries).
    ///
    /// Note: `IFF_RUNNING` alone is NOT enough to identify a live NIC — on
    /// current Macs the inactive built-in port groups (en1…en6) also carry
    /// UP+RUNNING. The address check is what separates them, matching the
    /// Python version's auto-detection semantics.
    static func scanInterfaces() -> [IfaceCounters] {
        var ptr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ptr) == 0, let first = ptr else { return [] }
        defer { freeifaddrs(first) }

        struct Acc {
            var rx: UInt32 = 0
            var tx: UInt32 = 0
            var up = false
            var running = false
            var hasAddress = false
        }
        var order: [String] = []
        var acc: [String: Acc] = [:]

        var cur: UnsafeMutablePointer<ifaddrs>? = first
        while let node = cur {
            let ifa = node.pointee
            cur = ifa.ifa_next
            guard let namePtr = ifa.ifa_name else { continue }
            let name = String(cString: namePtr)
            guard name.hasPrefix("en") else { continue }

            var a = acc[name] ?? Acc()
            if acc[name] == nil { order.append(name) }

            let flags = Int32(ifa.ifa_flags)
            if flags & IFF_UP != 0 { a.up = true }
            if flags & IFF_RUNNING != 0 { a.running = true }

            // Counters only come on AF_LINK entries (ifa_data != nil); an
            // interface can have several address entries, hence the merge.
            if let dataPtr = ifa.ifa_data {
                let d = dataPtr.assumingMemoryBound(to: if_data.self).pointee
                a.rx = d.ifi_ibytes
                a.tx = d.ifi_obytes
            }

            // Routable = not 0.0.0.0, not 127.x (loopback), not 169.254.x
            // (link-local). s_addr is network byte order; on little-endian
            // Macs the first octets land in the low bytes.
            if let addrPtr = ifa.ifa_addr {
                let raw = UnsafeRawPointer(addrPtr)
                if raw.assumingMemoryBound(to: sockaddr.self).pointee.sa_family == UInt8(AF_INET) {
                    let s = raw.assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr.s_addr
                    if s != 0 && (s & 0xff) != 127 && (s & 0xffff) != 0xfea9 {
                        a.hasAddress = true
                    }
                }
            }

            acc[name] = a
        }

        return order.compactMap { name in
            guard let a = acc[name], a.up, a.running else { return nil }
            return IfaceCounters(name: name, rx: a.rx, tx: a.tx, hasAddress: a.hasAddress)
        }
    }

    /// Names of active physical interfaces (routable IPv4 assigned) —
    /// what the settings page offers for manual selection.
    static func activeInterfaceNames() -> [String] {
        scanInterfaces().filter { $0.hasAddress }.map(\.name).sorted()
    }

    // MARK: - Timer control

    private func startTimer() {
        stopTimer()
        let t = Timer.scheduledTimer(
            withTimeInterval: settings.interval, repeats: true
        ) { [weak self] _ in
            self?.tick()
        }
        // Keep sampling while menus/popovers are tracking on the main runloop.
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func restartTimer() {
        guard !isPaused else { return }
        startTimer()
    }

    private func resetBaseline() {
        prevCounters = [:]
        lastRaw = [:]
        prevTime = nil
        snapshot = sample()   // publish immediately: rates restart at 0
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        if paused {
            stopTimer()
        } else {
            resetBaseline()   // the gap must not inflate a rate
            startTimer()
        }
    }

    /// 2^32 — one full turn of the 32-bit kernel counters.
    static let counterWrapStep: UInt64 = UInt64(UInt32.max) + 1

    private func tick() {
        guard !isPaused else { return }
        let snap = sample()
        snapshot = snap
        onSample?(snap)
    }

    // MARK: - Sampling

    private func sample() -> Snapshot {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = prevTime.map { now - $0 } ?? 0

        let all = Self.scanInterfaces()
        let counters: [IfaceCounters]
        if settings.selectedInterfaces.isEmpty {
            // Auto mode: only the physical NICs that actually carry traffic
            // (routable IPv4 assigned). Excludes inactive built-in port
            // groups that still report IFF_RUNNING.
            counters = all.filter { $0.hasAddress }
        } else {
            // Manual selection wins — show exactly what was picked.
            let wanted = Set(settings.selectedInterfaces)
            counters = all.filter { wanted.contains($0.name) }
        }

        var interfaces: [InterfaceStats] = []
        var newPrev: [String: (rx: UInt64, tx: UInt64)] = [:]
        var rxDelta: UInt64 = 0
        var txDelta: UInt64 = 0
        var rxTotal: UInt64 = 0
        var txTotal: UInt64 = 0
        var rxRate: Double = 0
        var txRate: Double = 0

        for entry in counters {
            let name = entry.name
            let rxRaw = entry.rx
            let txRaw = entry.tx
            // Kernel counters are 32-bit (if_data.ifi_ibytes/obytes) and wrap
            // every 4 GiB. Track the accumulated wraps per interface so totals
            // and deltas stay correct past the wrap point.
            var off = wrapOffsets[name] ?? (rx: 0, tx: 0)
            if let raw = lastRaw[name] {
                if rxRaw < raw.rx { off.rx &+= Self.counterWrapStep }
                if txRaw < raw.tx { off.tx &+= Self.counterWrapStep }
            }
            wrapOffsets[name] = off
            lastRaw[name] = (rxRaw, txRaw)

            let rx = off.rx + UInt64(rxRaw)
            let tx = off.tx + UInt64(txRaw)

            // An interface appearing mid-run (or after a baseline reset) has
            // no previous frame → report 0 rather than a catch-up spike.
            // Counter resets are guarded with max(Δ, 0).
            let prev = prevCounters[name]
            let dRx = prev.map { rx >= $0.rx ? rx - $0.rx : 0 } ?? 0
            let dTx = prev.map { tx >= $0.tx ? tx - $0.tx : 0 } ?? 0
            let rRate = dt > 0 ? Double(dRx) / dt : 0
            let tRate = dt > 0 ? Double(dTx) / dt : 0

            rxRate += rRate
            txRate += tRate
            rxDelta += dRx
            txDelta += dTx
            rxTotal += rx
            txTotal += tx
            interfaces.append(
                InterfaceStats(name: name, rxRate: rRate, txRate: tRate, rxTotal: rx, txTotal: tx))
            newPrev[name] = (rx, tx)
        }

        prevCounters = newPrev
        prevTime = now

        rxHistory.append(rxRate)
        txHistory.append(txRate)
        if rxHistory.count > Self.historyLength { rxHistory.removeFirst() }
        if txHistory.count > Self.historyLength { txHistory.removeFirst() }
        rxPeak = max(rxPeak, rxRate)
        txPeak = max(txPeak, txRate)
        sampleCount += 1

        interfaces.sort { $0.totalRate > $1.totalRate }

        return Snapshot(
            timestamp: Date(),
            uptime: now - start,
            sampleCount: sampleCount,
            rxRate: rxRate,
            txRate: txRate,
            rxTotal: rxTotal,
            txTotal: txTotal,
            rxPeak: rxPeak,
            txPeak: txPeak,
            rxDelta: rxDelta,
            txDelta: txDelta,
            rxHistory: rxHistory,
            txHistory: txHistory,
            interfaces: interfaces
        )
    }
}
