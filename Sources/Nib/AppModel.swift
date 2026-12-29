import Combine
import Foundation
import NibKit

/// Composition root: owns preferences, the sampler and the sampling timer,
/// and publishes each tick for the popover.
final class AppModel: ObservableObject {

    let preferences: Preferences
    let popover = PopoverState()

    @Published private(set) var snapshot = SystemSnapshot()
    @Published private(set) var launchAtLogin = LaunchAtLogin.isEnabled

    /// Called on the main thread after every sample, for the status item.
    var onSample: ((SystemSnapshot) -> Void)?

    private let sampler = SystemSampler()
    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()

    init(preferences: Preferences = Preferences()) {
        self.preferences = preferences
        preferences.$interval
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in self?.restartTimer() }
            .store(in: &cancellables)
    }

    func start() {
        tick()   // primes the tick counters and interface baselines
        restartTimer()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        sampler.flush()
    }

    func refreshLaunchAtLogin() {
        launchAtLogin = LaunchAtLogin.isEnabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        LaunchAtLogin.set(enabled)
        launchAtLogin = LaunchAtLogin.isEnabled
    }

    private func restartTimer() {
        timer?.invalidate()
        let interval = preferences.interval
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.tick()
        }
        // Let the system coalesce wake-ups: a status readout tolerates a
        // slightly late tick far better than it costs to be punctual.
        timer.tolerance = interval * 0.15
        // Common mode keeps sampling while the popover is tracking.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        let snapshot = sampler.sample()
        self.snapshot = snapshot
        onSample?(snapshot)
    }
}

/// UI state that only matters while the popover is open.
final class PopoverState: ObservableObject {
    @Published var showsSettings = false
}
