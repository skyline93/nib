import Foundation

/// Produces one `SystemSnapshot` per tick by reading every sampler. The
/// cost of a tick is a handful of Mach / IOKit / BSD calls — no subprocesses,
/// no threads, no polling loops — so it can run for the whole login session
/// at one sample per second without registering in Activity Monitor.
public final class SystemSampler {

    /// Samples kept per series; at the default 1 s cadence the sparklines
    /// cover the last minute.
    public let historyCapacity: Int

    private let ledger: TrafficLedger
    private var cpu = CPUSampler()
    private var gpu = GPUSampler()
    private var network = NetworkSampler()

    private var efficiencyHistory: [Double] = []
    private var performanceHistory: [Double] = []
    private var gpuHistory: [Double] = []
    private var downloadHistory: [Double] = []
    private var uploadHistory: [Double] = []
    private var sessionDownload: UInt64 = 0
    private var sessionUpload: UInt64 = 0
    private var peakDownload = 0.0
    private var peakUpload = 0.0

    public init(historyCapacity: Int = 60, ledger: TrafficLedger = TrafficLedger()) {
        self.historyCapacity = historyCapacity
        self.ledger = ledger
    }

    public func sample() -> SystemSnapshot {
        var snapshot = SystemSnapshot()

        if let usage = cpu.sample() {
            snapshot.efficiencyUsage = usage.efficiency
            snapshot.performanceUsage = usage.performance
            snapshot.cpuUsage = usage.total
            History.append(&efficiencyHistory, usage.efficiency, capacity: historyCapacity)
            History.append(&performanceHistory, usage.performance, capacity: historyCapacity)
        }

        if let reading = gpu.sample() {
            snapshot.gpuUsage = reading.usage
            snapshot.gpuMemoryInUseBytes = reading.memoryInUseBytes
            if let usage = reading.usage {
                History.append(&gpuHistory, usage, capacity: historyCapacity)
            }
        }

        snapshot.memory = MemorySampler.read()
        snapshot.loadAverages = HostSampler.readLoadAverages()
        snapshot.uptimeSeconds = HostSampler.readUptime()
        snapshot.thermalState = HostSampler.readThermalState()

        let reading = network.sample()
        let link = network.currentLink
        sessionDownload += reading.downloadDelta
        sessionUpload += reading.uploadDelta
        peakDownload = max(peakDownload, reading.downloadRate)
        peakUpload = max(peakUpload, reading.uploadRate)
        ledger.record(download: reading.downloadDelta, upload: reading.uploadDelta)
        History.append(&downloadHistory, reading.downloadRate, capacity: historyCapacity)
        History.append(&uploadHistory, reading.uploadRate, capacity: historyCapacity)

        var network = SystemSnapshot.Network()
        network.isConnected = link.isConnected
        network.interfaceName = link.interfaceName
        network.interfaceKind = link.kind
        network.ipAddress = link.ipAddress
        network.linkSpeedBps = link.linkSpeedBps
        network.downloadRate = reading.downloadRate
        network.uploadRate = reading.uploadRate
        network.sessionDownload = sessionDownload
        network.sessionUpload = sessionUpload
        network.todayDownload = ledger.todayDownload
        network.todayUpload = ledger.todayUpload
        network.peakDownload = peakDownload
        network.peakUpload = peakUpload
        network.downloadHistory = downloadHistory
        network.uploadHistory = uploadHistory
        snapshot.network = network

        snapshot.efficiencyHistory = efficiencyHistory
        snapshot.performanceHistory = performanceHistory
        snapshot.gpuHistory = gpuHistory
        return snapshot
    }

    /// Persist the traffic ledger; call before the app quits.
    public func flush() {
        ledger.flush()
    }
}
