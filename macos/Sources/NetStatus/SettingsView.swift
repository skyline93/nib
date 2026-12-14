import SwiftUI
import ServiceManagement

/// Settings page (F3 / F4 / F9 / F10), system-settings-style rows:
/// title + gray sublabel, native controls only.
///
/// Observes `settings`, `notifier` and the shared `PanelUI` directly — never
/// `AppModel` (it publishes nothing; observing it alone would freeze this page).
struct SettingsView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var notifier: Notifier
    @ObservedObject var ui: PanelUI
    let onBack: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Settings")
                .font(.headline)

            // F4 — refresh interval
            VStack(alignment: .leading, spacing: 4) {
                Text("Refresh interval")
                Picker("", selection: $settings.interval) {
                    Text("0.5s").tag(0.5)
                    Text("1s").tag(1.0)
                    Text("2s").tag(2.0)
                    Text("5s").tag(5.0)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            // F3 — interface selection (empty = auto)
            VStack(alignment: .leading, spacing: 4) {
                Text("Interfaces")
                Text("Nothing selected = monitor all active physical interfaces.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if ui.interfaceNames.isEmpty {
                    Text("No physical interfaces found.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(ui.interfaceNames, id: \.self) { name in
                                Toggle(name, isOn: interfaceBinding(name))
                                    .toggleStyle(.checkbox)
                                    .font(.caption)
                            }
                        }
                    }
                    .frame(maxHeight: 90)
                }
            }
            .onAppear {
                // Enumerated once per page visit, not on every render tick.
                ui.interfaceNames = NetworkMonitor.activeInterfaceNames()
            }

            // F9 — launch at login
            Toggle(isOn: $ui.launchAtLogin) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Launch at Login")
                    Text("Start NetStatus automatically when you log in.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .onChange(of: ui.launchAtLogin) { newValue in
                LaunchAtLogin.set(newValue)
            }

            // F10 — threshold alerts
            Toggle(isOn: $settings.thresholdEnabled) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Speed Alert")
                    Text("Notify when speed crosses the threshold.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .onChange(of: settings.thresholdEnabled) { enabled in
                if enabled { notifier.requestPermissionIfNeeded() }
            }

            if settings.thresholdEnabled {
                HStack {
                    Text("Threshold")
                    Spacer()
                    TextField(
                        "", value: $settings.thresholdMBps, format: .number.precision(.fractionLength(0))
                    )
                    .frame(width: 60)
                    .multilineTextAlignment(.trailing)
                    Text("MB/s")
                        .foregroundStyle(.secondary)
                }
                .font(.caption)

                if notifier.permissionDenied {
                    Text("Notifications are denied. Enable them in System Settings → Notifications → NetStatus.")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }

            Divider()

            HStack {
                Button("Back", action: onBack)
                Spacer()
                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .keyboardShortcut("q")
            }
            .controlSize(.small)
        }
    }

    private func interfaceBinding(_ name: String) -> Binding<Bool> {
        Binding(
            get: { settings.selectedInterfaces.contains(name) },
            set: { on in
                if on {
                    if !settings.selectedInterfaces.contains(name) {
                        settings.selectedInterfaces.append(name)
                    }
                } else {
                    settings.selectedInterfaces.removeAll { $0 == name }
                }
            }
        )
    }
}

/// Launch-at-login state via SMAppService (F9). Status reflects the real
/// system state, so it stays in sync if the user changes it in System
/// Settings. Only works from a proper .app bundle (PLAN.md §11).
enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func set(_ enabled: Bool) {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
        } catch {
            // Registration failures (e.g. unsigned dev builds) are non-fatal;
            // the toggle will simply revert to the real status on next open.
        }
    }
}