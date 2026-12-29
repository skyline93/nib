import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {

    private let model = AppModel()
    private lazy var statusItem = StatusItemController(model: model)

    func applicationDidFinishLaunching(_ notification: Notification) {
        // `Nib --sample` prints readings to stdout instead of starting the UI.
        if let request = Diagnostics.request(from: CommandLine.arguments) {
            Diagnostics.run(request)
        }
        model.start()
        statusItem.activate()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }
}
