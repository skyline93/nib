import AppKit
import Combine
import NibKit
import SwiftUI

/// Owns the status item, its popover and its right-click menu. Every enabled
/// metric renders as one tag+bar segment inside a single status item, so
/// enabling several doesn't scatter them across the menu bar. The glyph
/// re-rasters only when a pixel-quantized bar level changes, and the popover's
/// hosting controller exists only while it is open — a closed popover costs no
/// SwiftUI updates at all.
final class StatusItemController: NSObject, NSPopoverDelegate {

    private let model: AppModel
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private lazy var menu = makeMenu()
    private var signature: String?
    private var lastClosed: Date?
    private var cancellables = Set<AnyCancellable>()

    init(model: AppModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusButtonClicked(_:))
            // Left click toggles the popover; right click — or Control-click,
            // the Mac's other secondary click — opens the menu instead.
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.setAccessibilityLabel("Nib 系统状态")
        }

        popover.behavior = .transient
        popover.delegate = self

        model.onSample = { [weak self] snapshot in
            self?.render(snapshot)
        }
        model.preferences.$segments
            .removeDuplicates()
            .sink { [weak self] _ in
                guard let self else { return }
                self.render(self.model.snapshot)
            }
            .store(in: &cancellables)
    }

    /// Attach to the menu bar and paint the first frame.
    func activate() {
        render(model.snapshot)
    }

    // MARK: - Glyph

    private func render(_ snapshot: SystemSnapshot) {
        guard let button = statusItem.button else { return }
        let enabled = model.preferences.orderedSegments
        guard !enabled.isEmpty else {
            if signature != "icon" {
                button.image = NSImage(
                    systemSymbolName: "gauge.with.dots.needle.50percent",
                    accessibilityDescription: "Nib"
                )
                button.toolTip = "Nib"
                signature = "icon"
            }
            return
        }

        let segments = glyphSegments(for: snapshot)
        let current = StatusGlyph.signature(segments)
        guard current != signature else { return }
        button.image = StatusGlyph.image(segments)
        button.toolTip = "Nib · " + enabled
            .map { tooltip(for: $0, snapshot: snapshot) }
            .joined(separator: " · ")
        signature = current
    }

    /// The enabled metrics as glyph segments, in display order.
    func glyphSegments(for snapshot: SystemSnapshot) -> [GlyphSegment] {
        model.preferences.orderedSegments.map { segment in
            GlyphSegment(tag: segment.tag, bars: bars(for: segment, snapshot: snapshot))
        }
    }

    private func tooltip(for segment: StatusSegment, snapshot: SystemSnapshot) -> String {
        switch segment {
        case .cpu:
            return "CPU \(Format.percent(snapshot.cpuUsage))"
        case .gpu:
            return "GPU \(Format.percent(snapshot.gpuUsage))"
        case .memory:
            return "MEM \(Format.percent(snapshot.memory.usedFraction))"
        case .network:
            let network = snapshot.network
            return "NET ↓ \(Format.rate(network.downloadRate)) ↑ \(Format.rate(network.uploadRate))"
        }
    }

    private func bars(for segment: StatusSegment, snapshot: SystemSnapshot) -> [Double?] {
        switch segment {
        case .cpu:
            return [snapshot.cpuUsage]
        case .gpu:
            return [snapshot.gpuUsage]
        case .memory:
            return [snapshot.memory.totalBytes > 0 ? snapshot.memory.usedFraction : nil]
        case .network:
            let network = snapshot.network
            return [
                NetworkScale.fraction(
                    rate: network.downloadRate,
                    linkSpeedBps: network.linkSpeedBps,
                    windowPeak: network.downloadHistory.max() ?? 0
                ),
                NetworkScale.fraction(
                    rate: network.uploadRate,
                    linkSpeedBps: network.linkSpeedBps,
                    windowPeak: network.uploadHistory.max() ?? 0
                ),
            ]
        }
    }

    // MARK: - Menu

    /// The right-click menu: the only place for settings and quit. The
    /// popover itself shows nothing but metrics.
    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let settings = NSMenuItem(
            title: "设置…",
            action: #selector(openSettings(_:)),
            keyEquivalent: ""
        )
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        // No target: the action travels the responder chain to NSApp.
        menu.addItem(NSMenuItem(
            title: "退出 Nib",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: ""
        ))
        return menu
    }

    @objc private func openSettings(_ sender: Any?) {
        model.refreshLaunchAtLogin()
        NSApp.showSettings()
    }

    // MARK: - Popover

    @objc private func statusButtonClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isSecondary = event?.type == .rightMouseUp
            || event?.modifierFlags.contains(.control) == true
        if isSecondary {
            showMenu(relativeTo: sender)
            return
        }

        if popover.isShown {
            popover.performClose(nil)
            return
        }
        // A click outside a transient popover closes it and then reaches
        // this action; reopening here would make the toggle impossible.
        if let lastClosed, Date().timeIntervalSince(lastClosed) < 0.4 {
            return
        }
        show(relativeTo: sender)
    }

    private func showMenu(relativeTo button: NSStatusBarButton) {
        // The transient popover would close anyway once the menu or the
        // Settings window takes focus; closing it here keeps that deliberate.
        if popover.isShown {
            popover.performClose(nil)
        }
        menu.popUp(
            positioning: nil,
            at: NSPoint(x: 0, y: button.bounds.maxY + 5),
            in: button
        )
    }

    private func show(relativeTo button: NSStatusBarButton) {
        let hosting = NSHostingController(
            rootView: PopoverView(model: model, preferences: model.preferences)
        )
        // Track the SwiftUI fitting size so the popover follows the fixed
        // panel width instead of the default frame it opens with.
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
        popover.contentSize = hosting.sizeThatFits(in: NSSize(width: 1_000, height: 2_000))
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        lastClosed = Date()
        popover.contentViewController = nil
    }
}
