import Foundation
import Testing
@testable import NibKit

@Suite struct FormatTests {

    @Test func percent() {
        #expect(Format.percent(nil) == "–")
        #expect(Format.percent(.nan) == "–")
        #expect(Format.percent(0.153) == "15%")
        #expect(Format.percent(1.4) == "100%")
        #expect(Format.percent(-0.2) == "0%")
    }

    @Test func memorySizes() {
        #expect(Format.wholeGiB(51_539_607_552) == "48")
        #expect(Format.gib(31_000_000_000) == "28.9")
        #expect(Format.decimalBytes(13_700_792_320) == "13.70 GB")
        #expect(Format.decimalBytes(730_000_000) == "730 MB")
    }

    @Test func rate() {
        #expect(Format.rate(0) == "0 B/s")
        #expect(Format.rate(512) == "512 B/s")
        #expect(Format.rate(2048) == "2.0 KB/s")
        #expect(Format.rate(12_897_484) == "12.3 MB/s")
        #expect(Format.rate(-5) == "0 B/s")
    }

    @Test func total() {
        #expect(Format.total(1_288_490_188) == "1.2 GB")
        #expect(Format.total(356_515_840) == "340.0 MB")
        #expect(Format.total(900) == "900 B")
    }

    @Test func linkSpeed() {
        #expect(Format.linkSpeed(0) == "–")
        #expect(Format.linkSpeed(466_560_000) == "467 Mbps")
        #expect(Format.linkSpeed(1_000_000_000) == "1.0 Gbps")
    }

    @Test func uptime() {
        #expect(Format.uptime(10 * 86400 + 3 * 3600) == "10d 3h")
        #expect(Format.uptime(5 * 3600 + 12 * 60) == "5h 12m")
        #expect(Format.uptime(42 * 60) == "42m")
    }

    @Test func window() {
        #expect(Format.window(sampleCount: 60, interval: 1) == "60s")
        #expect(Format.window(sampleCount: 60, interval: 0.5) == "30s")
        #expect(Format.window(sampleCount: 1, interval: 1) == "")
    }
}

@Suite struct CPUSamplerTests {

    private typealias Ticks = CPUSampler.Ticks

    @Test func clusterUsageTreatsFirstCoresAsEfficiency() {
        let previous = Array(repeating: Ticks(busy: 0, total: 0), count: 4)
        let current = [
            Ticks(busy: 50, total: 100),    // E, half busy
            Ticks(busy: 50, total: 100),    // E, half busy
            Ticks(busy: 100, total: 100),   // P, saturated
            Ticks(busy: 100, total: 100),   // P, saturated
        ]
        let usage = CPUSampler.clusterUsage(
            previous: previous, current: current, efficiencyCoreCount: 2
        )
        #expect(usage?.efficiency == 0.5)
        #expect(usage?.performance == 1.0)
        #expect(usage?.total == 0.75)
    }

    @Test func withoutEfficiencyCoresEverythingCountsAsPerformance() {
        let previous = [Ticks(busy: 0, total: 0)]
        let current = [Ticks(busy: 25, total: 100)]
        let usage = CPUSampler.clusterUsage(
            previous: previous, current: current, efficiencyCoreCount: 0
        )
        #expect(usage?.efficiency == 0)
        #expect(usage?.performance == 0.25)
    }

    @Test func wrappedCounterYieldsNoReading() {
        let previous = [Ticks(busy: 100, total: 200)]
        let current = [Ticks(busy: 10, total: 20)]
        #expect(
            CPUSampler.clusterUsage(
                previous: previous, current: current, efficiencyCoreCount: 0
            ) == nil
        )
    }

    @Test func mismatchedCoreCountsYieldNoReading() {
        let previous = [Ticks(busy: 0, total: 0)]
        let current = [Ticks(busy: 1, total: 2), Ticks(busy: 1, total: 2)]
        #expect(
            CPUSampler.clusterUsage(
                previous: previous, current: current, efficiencyCoreCount: 0
            ) == nil
        )
    }

    @Test func perCoreUsage() {
        let previous = [Ticks(busy: 0, total: 0), Ticks(busy: 10, total: 50)]
        let current = [Ticks(busy: 30, total: 100), Ticks(busy: 60, total: 100)]
        #expect(CPUSampler.perCoreUsage(previous: previous, current: current) == [0.3, 1.0])
    }
}

@Suite struct NetworkSamplerTests {

    @Test func unwrapFoldsCounterWraps() {
        #expect(NetworkSampler.unwrap(10, previous: nil, offset: 0).total == 10)
        #expect(NetworkSampler.unwrap(20, previous: 10, offset: 0).total == 20)

        let wrap = UInt64(UInt32.max) + 1
        let wrapped = NetworkSampler.unwrap(5, previous: UInt32.max - 4, offset: 0)
        #expect(wrapped.total == wrap + 5)
        #expect(wrapped.offset == wrap)
    }

    @Test func delta() {
        let totals = NetworkSampler.Totals(rx: 100, tx: 50)
        #expect(
            NetworkSampler.delta(previous: nil, current: totals)
                == NetworkSampler.Totals(rx: 0, tx: 0)
        )
        #expect(
            NetworkSampler.delta(
                previous: totals, current: NetworkSampler.Totals(rx: 150, tx: 40)
            ) == NetworkSampler.Totals(rx: 50, tx: 0)
        )
    }

    @Test func routableAddresses() {
        #expect(NetworkSampler.isRoutableIPv4("192.168.1.23"))
        #expect(!NetworkSampler.isRoutableIPv4("0.0.0.0"))
        #expect(!NetworkSampler.isRoutableIPv4("127.0.0.1"))
        #expect(!NetworkSampler.isRoutableIPv4("169.254.3.4"))
        #expect(!NetworkSampler.isRoutableIPv4("garbage"))

        #expect(NetworkSampler.isRoutableIPv6("2001:db8::1"))
        #expect(NetworkSampler.isRoutableIPv6("fd12:3456::1"))
        #expect(!NetworkSampler.isRoutableIPv6("::"))
        #expect(!NetworkSampler.isRoutableIPv6("::1"))
        #expect(!NetworkSampler.isRoutableIPv6("fe80::1c2b:aaff:fe00:1"))
    }
}

@Suite struct NetworkScaleTests {

    @Test func usesLinkSpeedWhenKnown() {
        let oneGbps = UInt64(1_000_000_000)
        #expect(
            abs(NetworkScale.fraction(
                rate: 12_500_000, linkSpeedBps: oneGbps, windowPeak: 0
            ) - 0.1) < 1e-9
        )
        #expect(
            abs(NetworkScale.fraction(
                rate: 1_000_000_000, linkSpeedBps: oneGbps, windowPeak: 0
            ) - 1) < 1e-9
        )
    }

    @Test func fallsBackToWindowPeakWithFloor() {
        #expect(NetworkScale.fraction(rate: 0, linkSpeedBps: 0, windowPeak: 100) == 0)
        // 1 MB/s floor: half a megabyte is half the bar even with a tiny peak.
        #expect(
            abs(NetworkScale.fraction(
                rate: 524_288, linkSpeedBps: 0, windowPeak: 100
            ) - 0.5) < 1e-9
        )
        #expect(
            abs(NetworkScale.fraction(
                rate: 2_097_152, linkSpeedBps: 0, windowPeak: 4_194_304
            ) - 0.5) < 1e-9
        )
    }
}

@Suite struct HistoryTests {

    @Test func keepsTheNewestSamples() {
        var series: [Double] = []
        for value in 1...5 {
            History.append(&series, Double(value), capacity: 3)
        }
        #expect(series == [3, 4, 5])
    }
}

@Suite struct TrafficLedgerTests {

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "nib.tests.\(UUID().uuidString)")!
    }

    @Test func totalsSurviveARelaunchOnTheSameDay() {
        let defaults = makeDefaults()
        let ledger = TrafficLedger(defaults: defaults)
        ledger.record(download: 100, upload: 40)
        ledger.flush()

        let restored = TrafficLedger(defaults: defaults)
        #expect(restored.todayDownload == 100)
        #expect(restored.todayUpload == 40)
    }

    @Test func totalsFromAnotherDayAreDropped() {
        let defaults = makeDefaults()
        defaults.set("2000-01-01", forKey: "nib.ledger.day")
        defaults.set(999, forKey: "nib.ledger.download")

        let ledger = TrafficLedger(defaults: defaults)
        #expect(ledger.todayDownload == 0)
    }
}

@Suite struct PreferencesTests {

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "nib.tests.\(UUID().uuidString)")!
    }

    @Test func defaultsToEverySegmentAtOneSecond() {
        let preferences = Preferences(defaults: makeDefaults())
        #expect(preferences.orderedSegments == StatusSegment.allCases)
        #expect(preferences.interval == 1)
    }

    @Test func selectionAndIntervalPersist() {
        let defaults = makeDefaults()
        let preferences = Preferences(defaults: defaults)
        preferences.segments = [.network]
        preferences.interval = 2

        let restored = Preferences(defaults: defaults)
        #expect(restored.orderedSegments == [.network])
        #expect(restored.interval == 2)
    }

    @Test func unknownIntervalFallsBackToOneSecond() {
        let defaults = makeDefaults()
        defaults.set(7.0, forKey: "nib.interval")
        #expect(Preferences(defaults: defaults).interval == 1)
    }
}
