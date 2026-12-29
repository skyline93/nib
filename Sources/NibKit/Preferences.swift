import Combine
import Foundation

/// A metric that can appear in the status-item glyph.
public enum StatusSegment: String, CaseIterable, Sendable {
    case cpu
    case gpu
    case memory
    case network

    /// Three-letter tag drawn beside the bar.
    public var tag: String {
        switch self {
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .memory: return "MEM"
        case .network: return "NET"
        }
    }
}

/// User-facing settings, persisted in UserDefaults.
public final class Preferences: ObservableObject {

    public static let intervalChoices: [TimeInterval] = [0.5, 1, 2, 5]

    private enum Keys {
        static let segments = "nib.segments"
        static let interval = "nib.interval"
    }

    /// Metrics shown in the status item. An empty set hides the bars (the
    /// item then falls back to a plain icon so the app stays reachable).
    @Published public var segments: Set<StatusSegment> {
        didSet { defaults.set(segments.map(\.rawValue), forKey: Keys.segments) }
    }

    /// Sampling period in seconds.
    @Published public var interval: TimeInterval {
        didSet { defaults.set(interval, forKey: Keys.interval) }
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.stringArray(forKey: Keys.segments)?
            .compactMap(StatusSegment.init(rawValue:))
        segments = saved.map(Set.init) ?? Set(StatusSegment.allCases)
        // Anything outside the offered set (a corrupt or older write) falls
        // back to 1 s so the sampler can neither stall nor spin.
        let raw = defaults.object(forKey: Keys.interval) as? Double ?? 1
        interval = Self.intervalChoices.contains(raw) ? raw : 1
    }

    /// Enabled segments in display order.
    public var orderedSegments: [StatusSegment] {
        StatusSegment.allCases.filter(segments.contains)
    }
}
