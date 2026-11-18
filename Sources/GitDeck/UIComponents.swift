import AppKit

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class ContextTableView: NSTableView {
    var contextMenuProvider: ((Int) -> NSMenu?)?

    override func menu(for event: NSEvent) -> NSMenu? {
        let location = convert(event.locationInWindow, from: nil)
        let targetRow = row(at: location)
        guard targetRow >= 0 else { return nil }
        if !selectedRowIndexes.contains(targetRow) {
            selectRowIndexes(IndexSet(integer: targetRow), byExtendingSelection: false)
        }
        return contextMenuProvider?(targetRow)
    }
}

final class CommitTableRowView: NSTableRowView {
    var tintColor: NSColor?

    override func drawBackground(in dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        dirtyRect.fill()
        if let tintColor {
            tintColor.setFill()
            dirtyRect.fill()
        }
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        let color = isEmphasized
            ? NSColor.selectedContentBackgroundColor
            : NSColor.unemphasizedSelectedContentBackgroundColor
        color.setFill()
        dirtyRect.fill()
    }
}

final class ContextOutlineView: NSOutlineView, NSMenuItemValidation {
    var contextMenuProvider: ((Int) -> NSMenu?)?
    var copyTextProvider: (() -> String?)?

    @objc func copy(_ sender: Any?) {
        guard let text = copyTextProvider?() else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(copy(_:)) {
            return copyTextProvider?() != nil
        }
        return true
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let location = convert(event.locationInWindow, from: nil)
        let targetRow = row(at: location)
        guard targetRow >= 0 else { return nil }
        selectRowIndexes(IndexSet(integer: targetRow), byExtendingSelection: false)
        return contextMenuProvider?(targetRow)
    }
}

enum SidebarNodeKind {
    case group
    case folder
    case branch
    case tag
    case worktree
}

final class SidebarNode: NSObject {
    let id: String
    let title: String
    let kind: SidebarNodeKind
    let reference: ReferenceSummary?
    let worktree: WorktreeSummary?
    let isFavorite: Bool
    var children: [SidebarNode]

    init(
        id: String,
        title: String,
        kind: SidebarNodeKind,
        reference: ReferenceSummary? = nil,
        worktree: WorktreeSummary? = nil,
        isFavorite: Bool = false,
        children: [SidebarNode] = []
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.reference = reference
        self.worktree = worktree
        self.isFavorite = isFavorite
        self.children = children
    }
}

final class MenuCommandPayload: NSObject {
    let sessionID: UUID
    let descriptor: CommandDescriptor
    let context: CommandContext
    let oids: [String]
    let reference: ReferenceSummary?
    let worktree: WorktreeSummary?

    var oid: String? {
        oids.count == 1 ? oids[0] : nil
    }

    init(
        sessionID: UUID,
        descriptor: CommandDescriptor,
        context: CommandContext,
        oids: [String] = [],
        reference: ReferenceSummary? = nil,
        worktree: WorktreeSummary? = nil
    ) {
        self.sessionID = sessionID
        self.descriptor = descriptor
        self.context = context
        self.oids = oids
        self.reference = reference
        self.worktree = worktree
    }
}

final class ScheduledFetchSettingsView: NSView, NSTextFieldDelegate {
    private let localizer: Localizer
    private let initialEnabled: Bool
    private let initialIntervalMinutes: Int
    private let currentNextFetchDate: Date?
    private let enabledButton: NSButton
    private let intervalField = NSTextField()
    private let nextFetchValue = NSTextField(wrappingLabelWithString: "")
    private let dateFormatter = DateFormatter()

    var isEnabled: Bool {
        enabledButton.state == .on
    }

    var intervalMinutes: Int? {
        guard let value = Int(intervalField.stringValue), value >= 1 else { return nil }
        return value
    }

    init(
        localizer: Localizer,
        enabled: Bool,
        intervalMinutes: Int,
        nextFetchDate: Date?
    ) {
        self.localizer = localizer
        initialEnabled = enabled
        initialIntervalMinutes = intervalMinutes
        currentNextFetchDate = nextFetchDate
        enabledButton = NSButton(
            checkboxWithTitle: localizer.text("settings.scheduledFetch.enabled"),
            target: nil,
            action: nil
        )
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: 106))

        enabledButton.state = enabled ? .on : .off
        enabledButton.target = self
        enabledButton.action = #selector(settingsChanged(_:))

        let intervalLabel = NSTextField(
            labelWithString: localizer.text("settings.scheduledFetch.interval")
        )
        intervalField.stringValue = String(intervalMinutes)
        intervalField.alignment = .right
        intervalField.delegate = self
        intervalField.setAccessibilityLabel(
            localizer.text("settings.scheduledFetch.interval.accessibility")
        )
        intervalField.widthAnchor.constraint(equalToConstant: AppTypography.scaled(88)).isActive = true
        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.allowsFloats = false
        formatter.minimum = 1
        intervalField.formatter = formatter

        let minuteLabel = NSTextField(
            labelWithString: localizer.text("settings.scheduledFetch.minutes")
        )
        let intervalRow = NSStackView(views: [intervalLabel, intervalField, minuteLabel])
        intervalRow.orientation = .horizontal
        intervalRow.alignment = .firstBaseline
        intervalRow.spacing = 8

        let nextFetchLabel = NSTextField(
            labelWithString: localizer.text("settings.scheduledFetch.next")
        )
        nextFetchLabel.font = AppTypography.font(.secondary, weight: .medium)
        nextFetchLabel.textColor = .secondaryLabelColor
        nextFetchValue.font = AppTypography.font(.secondary)
        [intervalLabel, intervalField, minuteLabel].forEach { $0.font = AppTypography.font() }
        enabledButton.font = AppTypography.font()
        nextFetchValue.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let nextFetchRow = NSStackView(views: [nextFetchLabel, nextFetchValue])
        nextFetchRow.orientation = .horizontal
        nextFetchRow.alignment = .firstBaseline
        nextFetchRow.spacing = 8

        let stack = NSStackView(views: [enabledButton, intervalRow, nextFetchRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            nextFetchRow.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])

        dateFormatter.locale = Locale(identifier: localizer.languageCode)
        dateFormatter.timeZone = .autoupdatingCurrent
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .medium
        updatePresentation()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func controlTextDidChange(_ notification: Notification) {
        updatePresentation()
    }

    @objc private func settingsChanged(_ sender: Any?) {
        updatePresentation()
    }

    private func updatePresentation() {
        intervalField.isEnabled = isEnabled
        guard isEnabled else {
            nextFetchValue.stringValue = localizer.text("settings.scheduledFetch.notScheduled")
            nextFetchValue.textColor = .secondaryLabelColor
            return
        }
        guard let intervalMinutes else {
            nextFetchValue.stringValue = localizer.text("settings.scheduledFetch.invalidInterval")
            nextFetchValue.textColor = .systemRed
            return
        }

        let settingsAreUnchanged = initialEnabled
            && intervalMinutes == initialIntervalMinutes
        let nextDate = settingsAreUnchanged
            ? currentNextFetchDate
                ?? Date().addingTimeInterval(TimeInterval(intervalMinutes) * 60)
            : Date().addingTimeInterval(TimeInterval(intervalMinutes) * 60)
        nextFetchValue.stringValue = dateFormatter.string(from: nextDate)
        nextFetchValue.textColor = .labelColor
    }
}

enum Prompt {
    static func single(
        localizer: Localizer,
        titleKey: String,
        labelKey: String,
        defaultValue: String = ""
    ) -> String? {
        let alert = NSAlert()
        alert.messageText = localizer.text(titleKey)
        alert.addButton(withTitle: localizer.text("dialog.run"))
        alert.addButton(withTitle: localizer.text("dialog.cancel"))

        let label = NSTextField(labelWithString: localizer.text(labelKey))
        let field = NSTextField(string: defaultValue)
        field.font = AppTypography.font()
        label.font = AppTypography.font()
        field.placeholderString = localizer.text(labelKey)
        field.frame.size.width = 360

        let stack = NSStackView(views: [label, field])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.frame = NSRect(x: 0, y: 0, width: 360, height: AppTypography.scaled(54))
        field.widthAnchor.constraint(equalToConstant: 360).isActive = true
        alert.accessoryView = stack
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    static func pair(
        localizer: Localizer,
        titleKey: String,
        firstLabelKey: String,
        firstDefault: String,
        secondLabelKey: String,
        secondDefault: String,
        confirmKey: String = "dialog.run"
    ) -> (String, String)? {
        let alert = NSAlert()
        alert.messageText = localizer.text(titleKey)
        alert.addButton(withTitle: localizer.text(confirmKey))
        alert.addButton(withTitle: localizer.text("dialog.cancel"))

        let firstLabel = NSTextField(labelWithString: localizer.text(firstLabelKey))
        let firstField = NSTextField(string: firstDefault)
        let secondLabel = NSTextField(labelWithString: localizer.text(secondLabelKey))
        let secondField = NSTextField(string: secondDefault)
        [firstLabel, firstField, secondLabel, secondField].forEach { $0.font = AppTypography.font() }
        firstField.placeholderString = localizer.text(firstLabelKey)
        secondField.placeholderString = localizer.text(secondLabelKey)

        let stack = NSStackView(views: [firstLabel, firstField, secondLabel, secondField])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.frame = NSRect(x: 0, y: 0, width: 400, height: AppTypography.scaled(116))
        firstField.widthAnchor.constraint(equalToConstant: 400).isActive = true
        secondField.widthAnchor.constraint(equalToConstant: 400).isActive = true
        alert.accessoryView = stack
        alert.window.initialFirstResponder = firstField

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let first = firstField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let second = secondField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !first.isEmpty, !second.isEmpty else { return nil }
        return (first, second)
    }
}

final class CommitFilesView: NSScrollView, NSTableViewDataSource, NSTableViewDelegate {
    private let files: [CommitFileChange]
    private let rowView: (CommitFileChange) -> NSView
    private let table = NSTableView()

    init(files: [CommitFileChange], label: String, rowView: @escaping (CommitFileChange) -> NSView) {
        self.files = files
        self.rowView = rowView
        super.init(frame: .zero)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("file"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.autoresizingMask = .width
        table.headerView = nil
        table.rowHeight = AppTypography.scaled(28)
        table.intercellSpacing = .zero
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel(label)
        documentView = table
        hasVerticalScroller = true
        autohidesScrollers = true
        drawsBackground = false
        heightAnchor.constraint(equalToConstant: min(360, CGFloat(files.count) * table.rowHeight)).isActive = true
    }

    required init?(coder: NSCoder) { nil }

    func numberOfRows(in tableView: NSTableView) -> Int { files.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let content = rowView(files[row])
        let cell = NSTableCellView()
        content.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
            content.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        cell.setAccessibilityLabel(files[row].path)
        return cell
    }
}
