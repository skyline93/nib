// Real-time network state from public APIs only: getifaddrs for per-interface
// byte counters, addresses and link speed, and SCDynamicStore for which
// interface carries the default route and whether it is Wi-Fi.
//
// Scope is physical interfaces (`en*`) that are up, running and hold a
// routable address. VPN and tunnel interfaces (utun*) are left out on
// purpose: their traffic is already counted on the physical interface
// underneath, so including them would double-count.

import Darwin
import Foundation
import SystemConfiguration

/// One physical interface's raw (32-bit, wrapping) kernel counters.
struct InterfaceCounters: Equatable {
    var name: String
    var rx: UInt32
    var tx: UInt32
    var baudrate: UInt64
    /// First routable address, IPv4 preferred.
    var ip: String?
}

public struct NetworkSampler {

    /// Monotonic byte totals for one interface.
    public struct Totals: Equatable, Sendable {
        public var rx: UInt64
        public var tx: UInt64

        public init(rx: UInt64, tx: UInt64) {
            self.rx = rx
            self.tx = tx
        }
    }

    public struct Reading: Equatable, Sendable {
        public var downloadRate: Double
        public var uploadRate: Double
        public var downloadDelta: UInt64
        public var uploadDelta: UInt64
    }

    /// How the default route is reached right now.
    public struct Link: Equatable, Sendable {
        public var isConnected: Bool
        public var interfaceName: String?
        public var kind: SystemSnapshot.InterfaceKind
        public var ipAddress: String?
        public var linkSpeedBps: UInt64
    }

    private struct RawCounters {
        var rx: UInt32
        var tx: UInt32
    }

    /// Link details change rarely; refresh them every few ticks instead of
    /// asking configd on every sample.
    private static let linkRefreshTicks = 5

    private var previous: [String: Totals] = [:]
    private var previousRaw: [String: RawCounters] = [:]
    private var wrapOffsets: [String: Totals] = [:]
    private var previousTime: TimeInterval?
    private var previousNames: Set<String> = []
    private var link = Link(
        isConnected: false, interfaceName: nil, kind: .none, ipAddress: nil, linkSpeedBps: 0
    )
    private var ticksUntilLinkRefresh = 0
    private let store = SCDynamicStoreCreate(nil, "Nib" as CFString, nil, nil)

    public init() {}

    /// The state of the default route, refreshed at most every few ticks.
    public var currentLink: Link { link }

    public mutating func sample() -> Reading {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = previousTime.map { now - $0 } ?? 0
        previousTime = now

        let interfaces = Self.scanInterfaces()
        var current: [String: Totals] = [:]
        var downloadDelta: UInt64 = 0
        var uploadDelta: UInt64 = 0

        for interface in interfaces {
            let raw = RawCounters(rx: interface.rx, tx: interface.tx)
            let lastRaw = previousRaw[interface.name]
            var offset = wrapOffsets[interface.name] ?? Totals(rx: 0, tx: 0)
            let rx = Self.unwrap(interface.rx, previous: lastRaw?.rx, offset: offset.rx)
            let tx = Self.unwrap(interface.tx, previous: lastRaw?.tx, offset: offset.tx)
            offset = Totals(rx: rx.offset, tx: tx.offset)
            wrapOffsets[interface.name] = offset
            previousRaw[interface.name] = raw

            let totals = Totals(rx: rx.total, tx: tx.total)
            let delta = Self.delta(previous: previous[interface.name], current: totals)
            downloadDelta += delta.rx
            uploadDelta += delta.tx
            current[interface.name] = totals
        }
        previous = current

        let names = Set(interfaces.map(\.name))
        ticksUntilLinkRefresh -= 1
        if ticksUntilLinkRefresh <= 0 || names != previousNames {
            link = Self.readLink(store: store, interfaces: interfaces)
            ticksUntilLinkRefresh = Self.linkRefreshTicks
            previousNames = names
        }

        return Reading(
            downloadRate: dt > 0 ? Double(downloadDelta) / dt : 0,
            uploadRate: dt > 0 ? Double(uploadDelta) / dt : 0,
            downloadDelta: downloadDelta,
            uploadDelta: uploadDelta
        )
    }

    // MARK: - Pure helpers

    /// Fold a raw 32-bit kernel counter into a monotonic 64-bit total. The
    /// counters wrap every 4 GiB; the accumulated wrap offset is returned so
    /// the caller can keep it for the next reading.
    static func unwrap(
        _ raw: UInt32, previous: UInt32?, offset: UInt64
    ) -> (total: UInt64, offset: UInt64) {
        var offset = offset
        if let previous, raw < previous {
            offset &+= UInt64(UInt32.max) + 1
        }
        return (offset &+ UInt64(raw), offset)
    }

    /// Bytes transferred since the previous reading. An interface seen for
    /// the first time (or a counter that went backwards) reports 0 rather
    /// than a catch-up spike.
    static func delta(previous: Totals?, current: Totals) -> Totals {
        guard let previous else { return Totals(rx: 0, tx: 0) }
        return Totals(
            rx: current.rx >= previous.rx ? current.rx - previous.rx : 0,
            tx: current.tx >= previous.tx ? current.tx - previous.tx : 0
        )
    }

    // MARK: - Kernel scan

    /// One `getifaddrs` walk over all `en*` interfaces that are up, running
    /// and hold a routable address.
    ///
    /// `IFF_RUNNING` alone is not enough to identify a live NIC — on current
    /// Macs the inactive built-in port groups (en1…en6) also carry
    /// UP+RUNNING. The address check is what separates them.
    static func scanInterfaces() -> [InterfaceCounters] {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return [] }
        defer { freeifaddrs(first) }

        struct Accumulator {
            var rx: UInt32 = 0
            var tx: UInt32 = 0
            var baudrate: UInt64 = 0
            var up = false
            var running = false
            var ipv4: String?
            var ipv6: String?
        }
        var order: [String] = []
        var accumulators: [String: Accumulator] = [:]

        var node: UnsafeMutablePointer<ifaddrs>? = first
        while let current = node {
            let ifa = current.pointee
            node = ifa.ifa_next

            guard let namePointer = ifa.ifa_name else { continue }
            let name = String(cString: namePointer)
            guard name.hasPrefix("en") else { continue }

            var entry = accumulators[name] ?? Accumulator()
            if accumulators[name] == nil { order.append(name) }

            let flags = Int32(ifa.ifa_flags)
            if flags & IFF_UP != 0 { entry.up = true }
            if flags & IFF_RUNNING != 0 { entry.running = true }

            guard let address = ifa.ifa_addr else { continue }
            let family = address.pointee.sa_family
            let raw = UnsafeRawPointer(address)

            if family == UInt8(AF_LINK), let data = ifa.ifa_data {
                // Counters only come on AF_LINK entries; an interface can
                // have several address entries, hence the merge.
                let counters = data.assumingMemoryBound(to: if_data.self).pointee
                entry.rx = counters.ifi_ibytes
                entry.tx = counters.ifi_obytes
                entry.baudrate = UInt64(counters.ifi_baudrate)
            } else if family == UInt8(AF_INET) {
                let offset = MemoryLayout<sockaddr_in>.offset(of: \.sin_addr) ?? 0
                let text = Self.addressText(family: AF_INET, address: raw.advanced(by: offset))
                if let text, Self.isRoutableIPv4(text) { entry.ipv4 = entry.ipv4 ?? text }
            } else if family == UInt8(AF_INET6) {
                let offset = MemoryLayout<sockaddr_in6>.offset(of: \.sin6_addr) ?? 0
                let text = Self.addressText(family: AF_INET6, address: raw.advanced(by: offset))
                if let text, Self.isRoutableIPv6(text) { entry.ipv6 = entry.ipv6 ?? text }
            }

            accumulators[name] = entry
        }

        return order.compactMap { name in
            guard let entry = accumulators[name], entry.up, entry.running,
                  let ip = entry.ipv4 ?? entry.ipv6
            else {
                return nil
            }
            return InterfaceCounters(
                name: name, rx: entry.rx, tx: entry.tx, baudrate: entry.baudrate, ip: ip
            )
        }
    }

    private static func addressText(
        family: Int32, address: UnsafeRawPointer
    ) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        guard inet_ntop(family, address, &buffer, socklen_t(buffer.count)) != nil else {
            return nil
        }
        return String(cString: buffer)
    }

    /// Not unspecified (0.0.0.0), not loopback (127/8), not link-local (169.254/16).
    static func isRoutableIPv4(_ text: String) -> Bool {
        let parts = text.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        if parts[0] == 0 || parts[0] == 127 { return false }
        if parts[0] == 169 && parts[1] == 254 { return false }
        return true
    }

    /// Not unspecified (::), not loopback (::1), not link-local (fe80::/10).
    static func isRoutableIPv6(_ text: String) -> Bool {
        let lower = text.lowercased()
        if lower == "::" || lower == "::1" { return false }
        return !lower.hasPrefix("fe8") && !lower.hasPrefix("fe9")
            && !lower.hasPrefix("fea") && !lower.hasPrefix("feb")
    }

    // MARK: - Default route

    static func readLink(store: SCDynamicStore?, interfaces: [InterfaceCounters]) -> Link {
        let primary = primaryInterfaceName(store: store)
        // A VPN can own the default route; the physical interface underneath
        // is the one whose counters we follow, so fall back to it.
        let interface = interfaces.first { $0.name == primary } ?? interfaces.first
        guard let interface else {
            return Link(
                isConnected: false, interfaceName: nil, kind: .none, ipAddress: nil, linkSpeedBps: 0
            )
        }
        let kind: SystemSnapshot.InterfaceKind =
            isWiFi(store: store, name: interface.name) ? .wifi : .ethernet
        return Link(
            isConnected: true,
            interfaceName: interface.name,
            kind: kind,
            ipAddress: interface.ip,
            linkSpeedBps: interface.baudrate
        )
    }

    private static func primaryInterfaceName(store: SCDynamicStore?) -> String? {
        for key in ["State:/Network/Global/IPv4", "State:/Network/Global/IPv6"] {
            let global = SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any]
            if let name = global?["PrimaryInterface"] as? String {
                return name
            }
        }
        return nil
    }

    private static func isWiFi(store: SCDynamicStore?, name: String) -> Bool {
        let key = "State:/Network/Interface/\(name)/AirPort" as CFString
        return SCDynamicStoreCopyValue(store, key) != nil
    }
}
