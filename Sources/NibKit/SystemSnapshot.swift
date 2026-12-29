// One tick of host state. Pure value type: the sampler produces it, and
// both the status-item glyph and the popover panels render it.

import Foundation

public struct SystemSnapshot: Equatable, Sendable {

    // MARK: - Memory

    public struct Memory: Equatable, Sendable {
        public var totalBytes: UInt64 = 0
        public var wiredBytes: UInt64 = 0
        public var activeBytes: UInt64 = 0
        public var compressedBytes: UInt64 = 0
        /// Derived as total − (wired + active + compressed) so the four
        /// legend rows always sum to the machine total.
        public var freeBytes: UInt64 = 0

        public var usedBytes: UInt64 { wiredBytes + activeBytes + compressedBytes }
        public var usedFraction: Double {
            totalBytes > 0 ? Double(usedBytes) / Double(totalBytes) : 0
        }

        public init() {}
    }

    // MARK: - Network

    public enum InterfaceKind: String, Equatable, Sendable {
        case wifi
        case ethernet
        case other
        case none
    }

    public struct Network: Equatable, Sendable {
        public var isConnected = false
        /// BSD name of the interface carrying the default route ("en0").
        public var interfaceName: String?
        public var interfaceKind: InterfaceKind = .none
        public var ipAddress: String?
        /// Negotiated link speed in bit/s; 0 when the driver reports none.
        public var linkSpeedBps: UInt64 = 0
        /// Bytes per second, averaged over the last tick.
        public var downloadRate: Double = 0
        public var uploadRate: Double = 0
        /// Bytes since the app launched.
        public var sessionDownload: UInt64 = 0
        public var sessionUpload: UInt64 = 0
        /// Bytes since local midnight, persisted across launches.
        public var todayDownload: UInt64 = 0
        public var todayUpload: UInt64 = 0
        public var peakDownload: Double = 0
        public var peakUpload: Double = 0
        public var downloadHistory: [Double] = []
        public var uploadHistory: [Double] = []

        public init() {}
    }

    // MARK: - Readings

    /// Fractions 0...1; nil while a reading is unavailable.
    public var efficiencyUsage: Double?
    public var performanceUsage: Double?
    /// All-core average, for the single-bar CPU status item.
    public var cpuUsage: Double?
    public var gpuUsage: Double?
    public var gpuMemoryInUseBytes: UInt64?
    public var memory = Memory()
    public var loadAverages: [Double] = []
    public var uptimeSeconds: TimeInterval = 0
    public var thermalState: ThermalState = .nominal
    public var network = Network()

    public var efficiencyHistory: [Double] = []
    public var performanceHistory: [Double] = []
    public var gpuHistory: [Double] = []

    public init() {}
}

/// `ProcessInfo.ThermalState` restated so snapshots stay plain values.
public enum ThermalState: Int, Equatable, Sendable {
    case nominal = 0
    case fair = 1
    case serious = 2
    case critical = 3
}
