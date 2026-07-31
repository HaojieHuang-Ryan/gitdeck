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

final class ContextOutlineView: NSOutlineView {
    var contextMenuProvider: ((Int) -> NSMenu?)?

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
    var children: [SidebarNode]

    init(
        id: String,
        title: String,
        kind: SidebarNodeKind,
        reference: ReferenceSummary? = nil,
        worktree: WorktreeSummary? = nil,
        children: [SidebarNode] = []
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.reference = reference
        self.worktree = worktree
        self.children = children
    }
}

final class MenuCommandPayload: NSObject {
    let descriptor: CommandDescriptor
    let context: CommandContext
    let oids: [String]
    let reference: ReferenceSummary?
    let worktree: WorktreeSummary?

    var oid: String? {
        oids.count == 1 ? oids[0] : nil
    }

    init(
        descriptor: CommandDescriptor,
        context: CommandContext,
        oids: [String] = [],
        reference: ReferenceSummary? = nil,
        worktree: WorktreeSummary? = nil
    ) {
        self.descriptor = descriptor
        self.context = context
        self.oids = oids
        self.reference = reference
        self.worktree = worktree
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
        field.placeholderString = localizer.text(labelKey)
        field.frame.size.width = 360

        let stack = NSStackView(views: [label, field])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.frame = NSRect(x: 0, y: 0, width: 360, height: 54)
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
        firstField.placeholderString = localizer.text(firstLabelKey)
        secondField.placeholderString = localizer.text(secondLabelKey)

        let stack = NSStackView(views: [firstLabel, firstField, secondLabel, secondField])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.frame = NSRect(x: 0, y: 0, width: 400, height: 116)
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
