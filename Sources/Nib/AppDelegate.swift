import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {

    /// Composition root: the Settings scene shows the same model the status
    /// item renders from, so a change in one is live in the other.
    let model = AppModel()
    private lazy var statusItem = StatusItemController(model: model)

    func applicationWillFinishLaunching(_ notification: Notification) {
        // LSUIElement already makes the bundled app an accessory; this keeps
        // a bare executable (`swift run`) from putting an icon in the Dock.
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // `Nib --sample` prints readings to stdout instead of starting the UI.
        if let request = Diagnostics.request(from: CommandLine.arguments) {
            Diagnostics.run(request)
        }
        model.start()
        statusItem.activate()
        closeSettingsOpenedAtLaunch()
    }

    /// SwiftUI opens the Settings scene at launch when it is the app's only
    /// scene. Nib starts with nothing but its status item, so the window is
    /// closed again; it stays available through the menu.
    private func closeSettingsOpenedAtLaunch() {
        for window in NSApp.windows where window.isVisible && window.level == .normal {
            window.close()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }
}
