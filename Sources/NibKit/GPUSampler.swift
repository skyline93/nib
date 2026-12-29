import Foundation
import IOKit

/// Reads the accelerator's PerformanceStatistics dictionary (public IOKit
/// registry, no entitlements). Apple Silicon exposes one AGX service
/// conforming to IOAccelerator with "Device Utilization %" and "In use
/// system memory". The matching service is looked up once and kept, so a
/// tick is a single property read.
public struct GPUSampler {

    public struct Reading: Equatable, Sendable {
        public var usage: Double?
        public var memoryInUseBytes: UInt64?
    }

    private var service: io_service_t = 0

    public init() {}

    public mutating func sample() -> Reading? {
        if service == 0 {
            service = Self.findAccelerator()
        }
        guard service != 0 else { return nil }
        if let reading = Self.read(service) {
            return reading
        }
        // The entry went away (driver reload, GPU switch): look again next tick.
        IOObjectRelease(service)
        service = 0
        return nil
    }

    private static func findAccelerator() -> io_service_t {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOAccelerator"),
            &iterator
        ) == KERN_SUCCESS else {
            return 0
        }
        defer { IOObjectRelease(iterator) }

        while true {
            let candidate = IOIteratorNext(iterator)
            guard candidate != 0 else { break }
            if let reading = read(candidate), reading.usage != nil || reading.memoryInUseBytes != nil {
                return candidate   // caller owns the retain from IOIteratorNext
            }
            IOObjectRelease(candidate)
        }
        return 0
    }

    private static func read(_ service: io_service_t) -> Reading? {
        var propertiesRef: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(
            service, &propertiesRef, kCFAllocatorDefault, 0
        ) == KERN_SUCCESS,
            let properties = propertiesRef?.takeRetainedValue() as? [String: Any],
            let statistics = properties["PerformanceStatistics"] as? [String: Any]
        else {
            return nil
        }
        let usage = (statistics["Device Utilization %"] as? NSNumber)
            .map { min(1, max(0, $0.doubleValue / 100)) }
        let memory = (statistics["In use system memory"] as? NSNumber)
            .map { UInt64(truncating: $0) }
        return Reading(usage: usage, memoryInUseBytes: memory)
    }
}
