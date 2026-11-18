import AppKit

enum AppLaunchOptions {
    static let headlessSmokeArgument = "--gitdeck-headless-smoke"
    static let terminateRunningApplicationArgument = "--gitdeck-terminate-running-application"
    static let restoreRepositorySessionArgument = "--gitdeck-restore-repository-session"

    static var isHeadlessSmoke: Bool {
        CommandLine.arguments.contains(headlessSmokeArgument)
    }

    static var repositorySessionFallbackPath: String? {
        let arguments = CommandLine.arguments
        guard let argumentIndex = arguments.firstIndex(of: restoreRepositorySessionArgument),
              arguments.indices.contains(argumentIndex + 1) else {
            return nil
        }
        return arguments[argumentIndex + 1]
    }

    static var repositoryPaths: [String] {
        let arguments = CommandLine.arguments
        var paths: [String] = []
        var argumentIndex = 1
        while argumentIndex < arguments.count {
            let argument = arguments[argumentIndex]
            if argument == restoreRepositorySessionArgument {
                argumentIndex += 2
                continue
            }
            if argument != headlessSmokeArgument && !argument.hasPrefix("-psn_") {
                paths.append(argument)
            }
            argumentIndex += 1
        }
        return paths
    }
}

struct SavedRepositorySession: Codable {
    let roots: [String]?
    let activeRoot: String?

    static func capturePendingUpdate(bundle: Bundle = .main) throws {
        let directory = bundle.bundleURL.deletingLastPathComponent()
        guard directory.lastPathComponent == ".GitDeck-update",
              bundle.object(forInfoDictionaryKey: "GitDeckBuildChannel") as? String == "rolling",
              let id = bundle.object(forInfoDictionaryKey: "GitDeckInstallID") as? String,
              try String(contentsOf: directory.appendingPathComponent("id"), encoding: .utf8) == id + "\n"
        else { throw CocoaError(.fileWriteInvalidFileName) }
        let saved = Self(roots: UserDefaults.standard.stringArray(forKey: RepositorySessionDefaults.rootsKey),
                         activeRoot: UserDefaults.standard.string(forKey: RepositorySessionDefaults.activeRootKey))
        try JSONEncoder().encode(saved).write(to: directory.appendingPathComponent("session.json"), options: .atomic)
    }
}

// A rolling installer accepts a receipt only from the installed transaction
// and a live PID. The launch arguments never specify a writable file path.
struct RollingSessionReceipt {
    let directory: URL
    let token: String

    init?(bundle: Bundle = .main) {
        guard bundle.bundleURL.lastPathComponent == "GitDeck.app",
              bundle.object(forInfoDictionaryKey: "GitDeckBuildChannel") as? String == "rolling",
              let id = bundle.object(forInfoDictionaryKey: "GitDeckInstallID") as? String,
              UUID(uuidString: id) != nil else { return nil }
        directory = bundle.bundleURL.deletingLastPathComponent().appendingPathComponent(".GitDeck-update")
        guard let recorded = try? String(contentsOf: directory.appendingPathComponent("id"), encoding: .utf8),
              recorded == id + "\n" else { return nil }
        token = id
    }

    func finish(_ success: Bool) {
        let file = directory.appendingPathComponent(success ? "ready" : "failed")
        do {
            try "\(token) \(ProcessInfo.processInfo.processIdentifier)\n".write(to: file, atomically: true, encoding: .utf8)
        } catch {
            NSLog("GitDeck could not acknowledge rolling session restoration.")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let localizer = Localizer()
    private var mainWindowController: MainWindowController?
    private var pendingRepositoryPaths: [String] = []
    private var receivedOpenRequest = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = MainWindowController(localizer: localizer)
        controller.onLanguageChanged = { [weak self] in
            self?.buildMainMenu()
        }
        mainWindowController = controller
        buildMainMenu()

        if !AppLaunchOptions.isHeadlessSmoke {
            controller.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
        }

        let repositoryPaths = pendingRepositoryPaths + AppLaunchOptions.repositoryPaths
        pendingRepositoryPaths.removeAll()
        if AppLaunchOptions.isHeadlessSmoke {
            let profile = ProcessInfo.processInfo.environment["GITDECK_PROFILE_DETAILS"]
            guard repositoryPaths.count == 1,
                  let count = Int(profile ?? "1"), (1...50).contains(count) else { exit(2) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 120) {
                fputs("Headless repository read timed out.\n", stderr)
                exit(2)
            }
            controller.profileCommitDetails(path: repositoryPaths[0], count: count, requireSample: profile == nil)
            return
        }
        if let fallback = AppLaunchOptions.repositorySessionFallbackPath,
           let receipt = RollingSessionReceipt() {
            guard let data = try? Data(contentsOf: receipt.directory.appendingPathComponent("session.json")),
                  let saved = try? JSONDecoder().decode(SavedRepositorySession.self, from: data) else {
                receipt.finish(false)
                return
            }
            controller.restoreRollingSession(saved, fallback: fallback) { success in
                receipt.finish(success)
                if success && !repositoryPaths.isEmpty { controller.loadRepositories(paths: repositoryPaths) }
            }
            return
        }
        if !repositoryPaths.isEmpty {
            controller.loadRepositories(paths: repositoryPaths)
        } else if !AppLaunchOptions.isHeadlessSmoke,
                  controller.restoreRepositorySession(
                      fallbackPath: AppLaunchOptions.repositorySessionFallbackPath
                  ) {
            return
        } else if !AppLaunchOptions.isHeadlessSmoke {
            DispatchQueue.main.async { [weak self, weak controller] in
                guard let self, let controller, !self.receivedOpenRequest else { return }
                controller.openRepository(nil)
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard !AppLaunchOptions.isHeadlessSmoke else { return }
        mainWindowController?.refreshRepositories()
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        receivedOpenRequest = true
        if let mainWindowController {
            mainWindowController.loadRepositories(paths: filenames)
        } else {
            pendingRepositoryPaths.append(contentsOf: filenames)
        }
        sender.reply(toOpenOrPrint: .success)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        let settings = NSMenuItem(title: localizer.text("settings.title"),
            action: #selector(MainWindowController.showSettings(_:)), keyEquivalent: ",")
        settings.target = mainWindowController
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: localizer.text("menu.quit"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: localizer.text("menu.file"))
        let openItem = NSMenuItem(
            title: localizer.text("menu.openRepository"),
            action: #selector(MainWindowController.openRepository(_:)),
            keyEquivalent: "o"
        )
        openItem.target = mainWindowController
        fileMenu.addItem(openItem)
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: localizer.text("menu.edit"))
        editMenu.addItem(
            withTitle: localizer.text("menu.cut"),
            action: #selector(NSText.cut(_:)),
            keyEquivalent: "x"
        )
        editMenu.addItem(
            withTitle: localizer.text("menu.copy"),
            action: #selector(NSText.copy(_:)),
            keyEquivalent: "c"
        )
        editMenu.addItem(
            withTitle: localizer.text("menu.paste"),
            action: #selector(NSText.paste(_:)),
            keyEquivalent: "v"
        )
        editMenu.addItem(
            withTitle: localizer.text("menu.selectAll"),
            action: #selector(NSText.selectAll(_:)),
            keyEquivalent: "a"
        )
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: localizer.text("menu.view"))
        for (key, equivalent, action) in [
            ("menu.increaseFontSize", "+", #selector(MainWindowController.increaseFontSize(_:))),
            ("menu.decreaseFontSize", "-", #selector(MainWindowController.decreaseFontSize(_:)))
        ] {
            let item = NSMenuItem(title: localizer.text(key), action: action, keyEquivalent: equivalent)
            item.keyEquivalentModifierMask = .command
            item.target = mainWindowController
            item.toolTip = localizer.text(key + ".tooltip")
            viewMenu.addItem(item)
        }
        let increaseWithoutShift = NSMenuItem(title: localizer.text("menu.increaseFontSize"),
            action: #selector(MainWindowController.increaseFontSize(_:)), keyEquivalent: "=")
        increaseWithoutShift.keyEquivalentModifierMask = .command
        increaseWithoutShift.target = mainWindowController
        increaseWithoutShift.isHidden = true
        increaseWithoutShift.allowsKeyEquivalentWhenHidden = true
        viewMenu.addItem(increaseWithoutShift)
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        NSApp.mainMenu = mainMenu
    }
}
