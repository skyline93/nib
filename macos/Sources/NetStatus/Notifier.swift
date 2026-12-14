import Foundation
import UserNotifications

/// Threshold speed alerts (F10): fire a system notification when the larger
/// of download/upload crosses the configured MB/s threshold, throttled to
/// once per 60s so bursts don't spam.
final class Notifier: ObservableObject {
    @Published var permissionDenied = false

    private let settings: Settings
    private var lastFired: Date?
    private let throttleInterval: TimeInterval = 60

    init(settings: Settings) {
        self.settings = settings
    }

    /// Ask for notification permission (no-op once decided). Called when the
    /// user enables alerts and on each check while enabled.
    func requestPermissionIfNeeded() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { s in
            switch s.authorizationStatus {
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    DispatchQueue.main.async { self.permissionDenied = !granted }
                }
            case .denied:
                DispatchQueue.main.async { self.permissionDenied = true }
            default:
                break
            }
        }
    }

    func check(rxRate: Double, txRate: Double) {
        guard settings.thresholdEnabled else { return }
        requestPermissionIfNeeded()

        let mbps = max(rxRate, txRate) / 1_000_000
        guard mbps >= settings.thresholdMBps else { return }

        let now = Date()
        if let last = lastFired, now.timeIntervalSince(last) < throttleInterval {
            return
        }
        lastFired = now
        post(body: String(
            format: "%@ %@ reached %@ MB/s (threshold %@ MB/s)",
            rxRate >= txRate ? "Download" : "Upload",
            Formatting.compactRate(max(rxRate, txRate)),
            String(format: "%.1f", mbps),
            String(format: "%.0f", settings.thresholdMBps)
        ))
    }

    private func post(body: String) {
        let content = UNMutableNotificationContent()
        content.title = "NetStatus"
        content.body = body
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 0.1, repeats: false)
        let request = UNNotificationRequest(
            identifier: UUID().uuidString, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }
}
