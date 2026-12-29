import AppKit
import NibKit
import SwiftUI

/// The whole popover: CPU, GPU, memory and network panels stacked with
/// section rules, a settings drawer and a footer. Value-driven from
/// `AppModel`, which the status item feeds once per sample.
struct PopoverView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CPUPanel(snapshot: model.snapshot, interval: model.preferences.interval)
            SectionRule()
            GPUPanel(snapshot: model.snapshot)
            SectionRule()
            MemoryPanel(snapshot: model.snapshot)
            SectionRule()
            NetworkPanel(snapshot: model.snapshot, interval: model.preferences.interval)
            SectionRule()
            if model.popover.showsSettings {
                SettingsSection(model: model)
                SectionRule()
            }
            footer
        }
        // Pin the stack to the panel width. Without this, any width-flexible
        // child (a divider) makes the hosting controller's fitting width
        // echo whatever the popover proposed, leaving a dead right margin.
        .frame(width: panelWidth)
        .padding(.vertical, 4)
    }

    private var footer: some View {
        HStack(spacing: 4) {
            Button {
                model.popover.showsSettings.toggle()
            } label: {
                Label(
                    model.popover.showsSettings ? "收起" : "设置",
                    systemImage: model.popover.showsSettings ? "chevron.up" : "gearshape"
                )
            }
            Spacer()
            Button {
                NSApp.terminate(nil)
            } label: {
                Label("退出", systemImage: "power")
            }
        }
        .font(Typeface.text(MetricSize.label))
        .foregroundStyle(Palette.textSecondary)
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }
}

/// Inline settings: which metrics the status item shows, how often Nib
/// samples, and whether it starts at login.
private struct SettingsSection: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PanelHeader(title: "设置")
            HStack {
                Text("状态栏显示")
                    .font(Typeface.text(MetricSize.callout))
                    .foregroundStyle(Palette.textSecondary)
                Spacer()
                HStack(spacing: 4) {
                    ForEach(StatusSegment.allCases, id: \.self) { segment in
                        ChipToggle(
                            title: title(for: segment),
                            isOn: model.preferences.segments.contains(segment)
                        ) {
                            toggle(segment)
                        }
                    }
                }
            }
            HStack {
                Text("刷新间隔")
                    .font(Typeface.text(MetricSize.callout))
                    .foregroundStyle(Palette.textSecondary)
                Spacer()
                Picker("刷新间隔", selection: Binding(
                    get: { model.preferences.interval },
                    set: { model.preferences.interval = $0 }
                )) {
                    ForEach(Preferences.intervalChoices, id: \.self) { choice in
                        Text(intervalLabel(choice)).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
            }
            HStack {
                Text("开机自启")
                    .font(Typeface.text(MetricSize.callout))
                    .foregroundStyle(Palette.textSecondary)
                Spacer()
                Toggle("开机自启", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
            }
        }
        .panelBox()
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

    private func toggle(_ segment: StatusSegment) {
        var segments = model.preferences.segments
        if segments.contains(segment) {
            segments.remove(segment)
        } else {
            segments.insert(segment)
        }
        model.preferences.segments = segments
    }
}

/// A small pill that reads as pressed when its metric is shown.
private struct ChipToggle: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Typeface.text(MetricSize.label, weight: .medium))
                .foregroundStyle(isOn ? Palette.accent : Palette.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(isOn ? Palette.accent.opacity(0.16) : Palette.track)
                )
        }
        .buttonStyle(.plain)
    }
}
