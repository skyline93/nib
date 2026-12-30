import AppKit
import NibKit
import SwiftUI

/// The Settings scene's content: a standard grouped macOS form. Every change
/// applies at once — the status item and the sampler observe the same objects
/// this view does, so there is nothing to confirm.
struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var preferences: Preferences

    var body: some View {
        Form {
            Section {
                ForEach(StatusSegment.allCases, id: \.self) { segment in
                    Toggle(title(for: segment), isOn: isOn(segment))
                }
            } header: {
                Text("状态栏显示")
            } footer: {
                Text("状态栏图标和弹出面板只显示勾选的指标。全部关闭时，状态栏只显示图标。")
            }

            Section("刷新间隔") {
                Picker("刷新间隔", selection: $preferences.interval) {
                    ForEach(Preferences.intervalChoices, id: \.self) { choice in
                        Text(intervalLabel(choice)).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            Section("开机自启") {
                Toggle("登录时启动 Nib", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        // The Settings window stays alive between openings, so `onAppear`
        // fires only the first time. Becoming key again means the user may
        // have changed login items in System Settings in the meantime.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            model.refreshLaunchAtLogin()
        }
    }

    private func title(for segment: StatusSegment) -> String {
        switch segment {
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .memory: return "内存"
        case .network: return "网络"
        }
    }

    private func intervalLabel(_ interval: TimeInterval) -> String {
        interval < 1 ? String(format: "%.1f 秒", interval) : "\(Int(interval)) 秒"
    }

    private func isOn(_ segment: StatusSegment) -> Binding<Bool> {
        Binding(
            get: { preferences.segments.contains(segment) },
            set: { isOn in
                var segments = preferences.segments
                if isOn {
                    segments.insert(segment)
                } else {
                    segments.remove(segment)
                }
                preferences.segments = segments
            }
        )
    }
}

/// Opens the Settings scene from SwiftUI. `SettingsLink` needs macOS 14; on
/// 13 the same scene answers the AppKit action instead.
struct OpenSettingsButton: View {
    var body: some View {
        if #available(macOS 14.0, *) {
            SettingsLink {
                Text("打开设置…")
            }
        } else {
            Button("打开设置…") {
                NSApp.showSettings()
            }
        }
    }
}
