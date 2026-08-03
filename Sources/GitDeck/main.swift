import AppKit

let application = NSApplication.shared
let applicationDelegate = AppDelegate()
application.setActivationPolicy(AppLaunchOptions.isHeadlessSmoke ? .prohibited : .regular)
application.delegate = applicationDelegate
application.run()
