import AppKit

final class AppSettingsView: NSView, NSTableViewDataSource, NSTableViewDelegate, NSTextViewDelegate {
    private let localizer: Localizer
    private let fontSizeButton = NSPopUpButton()
    private let previewBody = NSTextField(labelWithString: "")
    private let previewSecondary = NSTextField(labelWithString: "")
    private let previewTitle = NSTextField(labelWithString: "")
    private let authorsTable = NSTableView()
    private let authorInput = NSTextView()
    private let addButton = NSButton()
    private let removeButton = NSButton()
    private let emptyAuthors = NSTextField(labelWithString: "")
    private var names: [String]
    private let globalName = NSTextField()
    private let globalEmail = NSTextField()
    private let repositoryName = NSTextField()
    private let repositoryEmail = NSTextField()
    let fetchView: ScheduledFetchSettingsView?
    let initialGlobalIdentity: GitIdentity
    let initialRepositoryIdentity: GitIdentity?

    var fontSize: Int { fontSizeButton.selectedItem?.tag ?? 13 }
    var authorNames: [String] { AppPreferences.normalizedAuthors(names + [authorInput.string]) }
    var globalIdentity: (name: String, email: String) { identity(globalName, globalEmail) }
    var repositoryIdentity: (name: String, email: String) { identity(repositoryName, repositoryEmail) }
    var globalIdentityChanged: Bool { differs(globalIdentity, from: initialGlobalIdentity) }
    var repositoryIdentityChanged: Bool {
        initialRepositoryIdentity.map { differs(repositoryIdentity, from: $0) } ?? false
    }

    init(localizer: Localizer, global: GitIdentity, repository: GitIdentity?, repositoryTitle: String?, fetchView: ScheduledFetchSettingsView?) {
        self.localizer = localizer
        self.initialGlobalIdentity = global
        self.initialRepositoryIdentity = repository
        self.fetchView = fetchView
        names = AppPreferences.shared.highlightedAuthors
        super.init(frame: NSRect(x: 0, y: 0, width: 650, height: 510))
        let tabs = NSTabView()
        tabs.font = AppTypography.font()
        tabs.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tabs)
        NSLayoutConstraint.activate([
            tabs.leadingAnchor.constraint(equalTo: leadingAnchor),
            tabs.trailingAnchor.constraint(equalTo: trailingAnchor),
            tabs.topAnchor.constraint(equalTo: topAnchor),
            tabs.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        addTab(tabs, key: "settings.appearance", views: appearanceViews())
        addTab(tabs, key: "settings.authors", views: authorViews())
        addTab(tabs, key: "settings.identity", views: identityViews(repositoryTitle: repositoryTitle))
        var fetchViews: [NSView] = [text(repositoryTitle ?? localizer.text("settings.noRepository"), weight: .semibold)]
        if let fetchView {
            fetchViews.append(text(localizer.text("settings.scheduledFetch.description", arguments: ["repository": repositoryTitle ?? ""]), secondary: true))
            fetchViews.append(fetchView)
        }
        addTab(tabs, key: "settings.fetch", views: fetchViews)
    }

    required init?(coder: NSCoder) { nil }

    private func identity(_ name: NSTextField, _ email: NSTextField) -> (name: String, email: String) {
        (name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), email.stringValue.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func differs(_ value: (name: String, email: String), from initial: GitIdentity) -> Bool {
        value.name != (initial.name ?? "") || value.email != (initial.email ?? "")
    }

    var validationKey: String? {
        if (globalIdentityChanged && (globalIdentity.name.isEmpty || globalIdentity.email.isEmpty))
            || (repositoryIdentityChanged && (repositoryIdentity.name.isEmpty || repositoryIdentity.email.isEmpty)) {
            return "settings.identity.required"
        }
        if let fetchView, fetchView.isEnabled && fetchView.intervalMinutes == nil {
            return "settings.scheduledFetch.invalidInterval"
        }
        return nil
    }

    private func text(_ value: String, secondary: Bool = false, weight: NSFont.Weight = .regular) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: value)
        field.font = AppTypography.font(secondary ? .secondary : .body, weight: weight)
        field.textColor = secondary ? .secondaryLabelColor : .labelColor
        return field
    }

    private func addTab(_ tabs: NSTabView, key: String, views: [NSView]) {
        let item = NSTabViewItem(identifier: key)
        item.label = localizer.text(key)
        let container = NSView()
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -18)
        ])
        for view in views { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        item.view = container
        tabs.addTabViewItem(item)
    }

    private func appearanceViews() -> [NSView] {
        for size in AppPreferences.fontRange {
            fontSizeButton.addItem(withTitle: localizer.text("settings.font.value", arguments: ["size": String(size)]))
            fontSizeButton.lastItem?.tag = size
        }
        fontSizeButton.selectItem(withTag: AppPreferences.shared.bodyFontSize)
        fontSizeButton.font = AppTypography.font()
        fontSizeButton.setAccessibilityLabel(localizer.text("settings.font.label"))
        fontSizeButton.toolTip = localizer.text("settings.font.description")
        fontSizeButton.target = self
        fontSizeButton.action = #selector(updateFontPreview(_:))
        let reset = NSButton(title: localizer.text("settings.font.reset"), target: self, action: #selector(resetFont(_:)))
        reset.font = AppTypography.font()
        reset.toolTip = localizer.text("settings.font.reset")
        previewBody.stringValue = localizer.text("settings.font.previewBody")
        previewSecondary.stringValue = localizer.text("settings.font.previewSecondary")
        previewTitle.stringValue = localizer.text("settings.font.previewTitle")
        updateFontPreview(nil)
        return [text(localizer.text("settings.font.label"), weight: .semibold), fontSizeButton,
                text(localizer.text("settings.font.description"), secondary: true),
                previewTitle, previewBody, previewSecondary, reset]
    }

    @objc private func updateFontPreview(_ sender: Any?) {
        previewBody.font = AppTypography.font(baseSize: CGFloat(fontSize))
        previewSecondary.font = AppTypography.font(.secondary, baseSize: CGFloat(fontSize))
        previewTitle.font = AppTypography.font(.title, weight: .semibold, baseSize: CGFloat(fontSize))
    }

    @objc private func resetFont(_ sender: Any?) {
        fontSizeButton.selectItem(withTag: 13)
        updateFontPreview(nil)
    }

    private func authorViews() -> [NSView] {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("author"))
        column.resizingMask = .autoresizingMask
        authorsTable.addTableColumn(column)
        authorsTable.autoresizingMask = .width
        authorsTable.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        authorsTable.headerView = nil
        authorsTable.rowHeight = AppTypography.scaled(28)
        authorsTable.allowsMultipleSelection = true
        authorsTable.dataSource = self
        authorsTable.delegate = self
        authorsTable.setAccessibilityLabel(localizer.text("settings.authors"))
        let list = NSScrollView()
        list.documentView = authorsTable
        list.hasVerticalScroller = true
        list.borderType = .bezelBorder
        list.heightAnchor.constraint(equalToConstant: 130).isActive = true
        emptyAuthors.stringValue = localizer.text("settings.authors.empty")
        emptyAuthors.font = AppTypography.font(.secondary)
        emptyAuthors.textColor = .secondaryLabelColor
        authorInput.isRichText = false
        authorInput.font = AppTypography.font()
        authorInput.isAutomaticQuoteSubstitutionEnabled = false
        authorInput.textContainerInset = NSSize(width: 6, height: 6)
        authorInput.delegate = self
        authorInput.setAccessibilityLabel(localizer.text("settings.authors.input"))
        let inputScroll = NSScrollView()
        inputScroll.documentView = authorInput
        inputScroll.hasVerticalScroller = true
        inputScroll.borderType = .bezelBorder
        authorInput.autoresizingMask = .width
        authorInput.isHorizontallyResizable = false
        authorInput.textContainer?.widthTracksTextView = true
        inputScroll.heightAnchor.constraint(equalToConstant: 70).isActive = true
        for (button, key, action) in [
            (addButton, "settings.authors.add", #selector(addAuthors(_:))),
            (removeButton, "settings.authors.remove", #selector(removeAuthors(_:)))
        ] {
            button.title = localizer.text(key)
            button.toolTip = localizer.text(key + ".tooltip")
            button.font = AppTypography.font()
            button.bezelStyle = .rounded
            button.controlSize = .large
            button.target = self
            button.action = action
        }
        updateAuthorButtons()
        let buttons = NSStackView(views: [addButton, removeButton])
        buttons.spacing = 12
        return [text(localizer.text("settings.authors.description"), secondary: true),
                list, emptyAuthors, text(localizer.text("settings.authors.input")), inputScroll, buttons]
    }

    @objc private func addAuthors(_ sender: Any?) {
        names = authorNames
        authorInput.string = ""
        authorsTable.reloadData()
        updateAuthorButtons()
    }

    @objc private func removeAuthors(_ sender: Any?) {
        for index in authorsTable.selectedRowIndexes.reversed() { names.remove(at: index) }
        authorsTable.deselectAll(nil)
        authorsTable.reloadData()
        updateAuthorButtons()
    }

    private func updateAuthorButtons() {
        addButton.isEnabled = !AppPreferences.normalizedAuthors([authorInput.string]).isEmpty
        removeButton.isEnabled = !authorsTable.selectedRowIndexes.isEmpty
        emptyAuthors.isHidden = !names.isEmpty
    }

    func textDidChange(_ notification: Notification) { updateAuthorButtons() }
    func tableViewSelectionDidChange(_ notification: Notification) { updateAuthorButtons() }
    func numberOfRows(in tableView: NSTableView) -> Int { names.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("authorName")
        let cell: NSTableCellView
        if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView()
            cell.identifier = identifier
            let label = NSTextField(labelWithString: "")
            label.translatesAutoresizingMaskIntoConstraints = false
            label.lineBreakMode = .byTruncatingMiddle
            cell.textField = label
            cell.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
        }
        cell.textField?.stringValue = names[row]
        cell.textField?.font = AppTypography.font()
        cell.toolTip = names[row]
        cell.textField?.setAccessibilityLabel(names[row])
        return cell
    }

    private func identityViews(repositoryTitle: String?) -> [NSView] {
        func fields(_ name: NSTextField, _ email: NSTextField, identity: GitIdentity?) -> [NSView] {
            name.stringValue = identity?.name ?? ""
            email.stringValue = identity?.email ?? ""
            for (field, key) in [(name, "dialog.gitIdentity.name"), (email, "dialog.gitIdentity.email")] {
                field.font = AppTypography.font()
                field.isEnabled = identity != nil
                field.setAccessibilityLabel(localizer.text(key))
            }
            return [text(localizer.text("dialog.gitIdentity.name")), name, text(localizer.text("dialog.gitIdentity.email")), email]
        }
        return [text(localizer.text("dialog.gitIdentity.global.title"), weight: .semibold)]
            + fields(globalName, globalEmail, identity: initialGlobalIdentity)
            + [text(repositoryTitle.map { localizer.text("dialog.gitIdentity.repository.title", arguments: ["repository": $0]) }
                ?? localizer.text("settings.noRepository"), weight: .semibold)]
            + fields(repositoryName, repositoryEmail, identity: initialRepositoryIdentity)
    }
}
