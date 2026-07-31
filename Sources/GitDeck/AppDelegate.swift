import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let localizer = Localizer()
    private var mainWindowController: MainWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = MainWindowController(localizer: localizer)
        controller.onLanguageChanged = { [weak self] in
            self?.buildMainMenu()
        }
        mainWindowController = controller
        buildMainMenu()

        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)

        let repositoryPaths = Array(CommandLine.arguments.dropFirst())
        if !repositoryPaths.isEmpty {
            controller.loadRepositories(paths: repositoryPaths)
        } else {
            DispatchQueue.main.async {
                controller.openRepository(nil)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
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
            withTitle: localizer.text("menu.copy"),
            action: #selector(NSText.copy(_:)),
            keyEquivalent: "c"
        )
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }
}
