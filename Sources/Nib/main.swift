import AppKit

// Top-level entry point. Nib is an accessory app: no Dock icon, no menu
// bar menu — just a status item and its popover.

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
