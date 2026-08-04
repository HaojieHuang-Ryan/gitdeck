import AppKit
import Darwin

private func handleInternalLaunchRequest() {
    let arguments = CommandLine.arguments
    guard let argumentIndex = arguments.firstIndex(
        of: AppLaunchOptions.terminateRunningApplicationArgument
    ) else {
        return
    }
    guard argumentIndex == 1,
          arguments.count == 3,
          let processIdentifier = pid_t(arguments[2]),
          processIdentifier > 1,
          processIdentifier != getpid()
    else {
        exit(2)
    }
    guard let runningApplication = NSRunningApplication(
        processIdentifier: processIdentifier
    ) else {
        exit(3)
    }
    guard let bundleIdentifier = Bundle.main.bundleIdentifier,
          runningApplication.bundleIdentifier == bundleIdentifier
    else {
        exit(3)
    }
    exit(runningApplication.terminate() ? EXIT_SUCCESS : 4)
}

handleInternalLaunchRequest()

let application = NSApplication.shared
let applicationDelegate = AppDelegate()
application.setActivationPolicy(AppLaunchOptions.isHeadlessSmoke ? .prohibited : .regular)
application.delegate = applicationDelegate
application.run()
