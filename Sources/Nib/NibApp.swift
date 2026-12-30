import AppKit
import SwiftUI

/// Nib is an accessory app: no Dock icon and no window at launch — just a
/// status item and its popover. The Settings scene is its only window, and
/// the status item's right-click menu opens it.
@main
struct NibApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings {
            SettingsView(model: delegate.model, preferences: delegate.model.preferences)
        }
    }
}

extension NSApplication {
    /// Open the Settings scene from AppKit, where `SettingsLink` can't be
    /// used: a status item's menu is an `NSMenu`, not a SwiftUI view. The
    /// scene answers this action from macOS 13 on.
    func showSettings() {
        activate(ignoringOtherApps: true)
        sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }
}
