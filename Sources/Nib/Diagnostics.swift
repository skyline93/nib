import Foundation
import NibKit

/// Text-mode readings for checking the samplers without the UI:
///
///     Nib --sample [--count 5] [--interval 1] [--per-core]
///
/// Prints one line per sample and exits. Uses the same `SystemSampler` as
/// the status item, so what it prints is what the panels show.
enum Diagnostics {

    struct Request {
        var count: Int
        var interval: TimeInterval
        var perCore: Bool
    }

    /// nil unless the arguments ask for sampling.
    static func request(from arguments: [String]) -> Request? {
        guard arguments.contains("--sample") else { return nil }
        var request = Request(count: 5, interval: 1, perCore: arguments.contains("--per-core"))
        if let index = arguments.firstIndex(of: "--count"), arguments.indices.contains(index + 1),
           let count = Int(arguments[index + 1]), count > 0 {
            request.count = count
        }
        if let index = arguments.firstIndex(of: "--interval"), arguments.indices.contains(index + 1),
           let interval = TimeInterval(arguments[index + 1]), interval > 0 {
            request.interval = interval
        }
        return request
    }

    static func run(_ request: Request) -> Never {
        let sampler = SystemSampler()
        var previousTicks = CPUSampler.readTicks()
        _ = sampler.sample()   // primes the counters and interface baselines

        for index in 1...request.count {
            Thread.sleep(forTimeInterval: request.interval)
            let snapshot = sampler.sample()
            let network = snapshot.network
            var line = [
                "#\(index)",
                "cpu E \(Format.percent(snapshot.efficiencyUsage))"
                    + " P \(Format.percent(snapshot.performanceUsage))"
                    + " all \(Format.percent(snapshot.cpuUsage))",
                "gpu \(Format.percent(snapshot.gpuUsage))"
                    + " vram \(snapshot.gpuMemoryInUseBytes.map(Format.decimalBytes) ?? "–")",
                "mem \(Format.gib(snapshot.memory.usedBytes))/\(Format.wholeGiB(snapshot.memory.totalBytes)) GB"
                    + " \(Format.percent(snapshot.memory.usedFraction))",
                "net ↓ \(Format.rate(network.downloadRate)) ↑ \(Format.rate(network.uploadRate))"
                    + " on \(network.interfaceName ?? "–") \(network.ipAddress ?? "–")"
                    + " \(Format.linkSpeed(network.linkSpeedBps))",
                "load \(Format.loadAverages(snapshot.loadAverages))"
                    + " up \(Format.uptime(snapshot.uptimeSeconds))"
                    + " thermal \(snapshot.thermalState.rawValue)",
            ]
            if request.perCore, let ticks = CPUSampler.readTicks() {
                if let last = previousTicks {
                    let usage = CPUSampler.perCoreUsage(previous: last, current: ticks)
                    line.append("cores " + usage.map { Format.percent($0) }.joined(separator: " "))
                }
                previousTicks = ticks
            }
            print(line.joined(separator: " | "))
            fflush(stdout)
        }
        exit(0)
    }
}
