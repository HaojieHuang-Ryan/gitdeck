import AppKit

private enum ScheduledFetchDefaults {
    static let repositoriesKey = "GitDeck.ScheduledFetch.ByRepository"
    static let enabledKey = "enabled"
    static let intervalMinutesKey = "intervalMinutes"
    static let defaultIntervalMinutes = 15
    static let retryDelay: TimeInterval = 5
}

private enum FetchButtonDefaults {
    static let repositoriesKey = "GitDeck.FetchButton.ByRepository"
}

private enum RemoteBranchFavoritesDefaults {
    static let repositoriesKey = "GitDeck.RemoteBranchFavorites.ByRepository"
}

enum RepositorySessionDefaults {
    static let rootsKey = "GitDeck.RepositorySession.Roots"
    static let activeRootKey = "GitDeck.RepositorySession.ActiveRoot"
}

private enum MainSplitLayout {
    static let minimumSidebarWidth: CGFloat = 180
    static let minimumCommitListWidth: CGFloat = 400
    static let minimumInspectorWidth: CGFloat = 180
    static let preferredSidebarWidth: CGFloat = 250
    static let preferredInspectorWidth: CGFloat = 410
}

private enum RepositoryRadarLayout {
    static var cardHeight: CGFloat { AppTypography.scaled(60) }
    static var cardWidth: CGFloat { AppTypography.scaled(350) }
    static let relativeTimeRefreshInterval: TimeInterval = 60
}

private struct SidebarViewState {
    let expandedNodeIDs: Set<String>
    let scrollOriginY: CGFloat
}

private struct SidebarScrollAnchor {
    let sessionID: UUID
    let neighborID: String?
    let relativeOffset: CGFloat
    let fallbackOriginY: CGFloat
}

private enum SearchResultsLayout {
    static let maximumItemsPerCategory = 12
    static let panelWidth: CGFloat = 520
    static let maximumPanelHeight: CGFloat = 420
    static var headerRowHeight: CGFloat { AppTypography.scaled(32) }
    static var itemRowHeight: CGFloat { AppTypography.scaled(42) }
}

private enum SearchResultCategory: CaseIterable, Hashable {
    case branches
    case worktrees
    case commits
    case authors
}

private enum SearchResultAction {
    case revealSidebar(node: SidebarNode, ancestors: [SidebarNode])
    case openWorktree(node: SidebarNode, ancestors: [SidebarNode], path: String)
    case selectCommit(oid: String)
    case filterAuthor(String)
}

private struct NormalizedSearchValue {
    let text: String
    let scalars: [Unicode.Scalar]

    init(_ value: String) {
        text = value.lowercased()
        scalars = Array(text.unicodeScalars)
    }
}

private struct SearchIndexEntry {
    let title: String
    let detail: String
    let values: [NormalizedSearchValue]
    let action: SearchResultAction
}

private enum SearchResultRow {
    case header(String)
    case item(SearchIndexEntry)
    case empty(String)
}

private struct SearchMatchScore {
    let category: Int
    let gaps: Int
    let start: Int
    let candidateLength: Int

    func isBetter(than other: SearchMatchScore) -> Bool {
        if category != other.category {
            return category < other.category
        }
        if gaps != other.gaps {
            return gaps < other.gaps
        }
        if start != other.start {
            return start < other.start
        }
        return candidateLength < other.candidateLength
    }
}

private final class SearchResultCellView: NSTableCellView {
    let titleLabel = NSTextField(labelWithString: "")
    let detailLabel = NSTextField(labelWithString: "")
    let separator = NSBox()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        titleLabel.maximumNumberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingMiddle
        detailLabel.maximumNumberOfLines = 1
        detailLabel.lineBreakMode = .byTruncatingMiddle
        detailLabel.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [titleLabel, detailLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 1
        stack.translatesAutoresizingMaskIntoConstraints = false
        separator.boxType = .custom
        separator.borderWidth = 0
        separator.fillColor = NSColor.labelColor.withAlphaComponent(0.32)
        separator.translatesAutoresizingMaskIntoConstraints = false
        textField = titleLabel
        addSubview(stack)
        addSubview(separator)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            detailLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            separator.topAnchor.constraint(equalTo: topAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }
}

private final class RepositoryRadarButton: NSButton {
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, alphaValue > 0, isEnabled, bounds.contains(point) else {
            return nil
        }
        return self
    }
}

private struct RepositoryRadarRefreshTarget {
    let sessionID: UUID
    let root: String
}

private struct RepositoryRadarRefreshUpdate {
    let sessionID: UUID
    let snapshot: RepositorySnapshot
}

private struct ScheduledFetchTarget {
    let sessionID: UUID
    let repositoryName: String
    let root: String
    let followsCurrentBranch: Bool
    let historyRevision: String
}

private struct ScheduledFetchConfiguration {
    let isEnabled: Bool
    let intervalMinutes: Int
}

private struct ScheduledFetchUpdate {
    let sessionID: UUID
    let snapshot: RepositorySnapshot
    let commits: [CommitSummary]
}

final class MainWindowController: NSWindowController {
    var onLanguageChanged: (() -> Void)?

    private let localizer: Localizer
    private let core = RustCore()

    private var repositorySessions: [RepositorySession] = []
    private var activeSessionID: UUID?
    private var visibleCommits: [CommitSummary] = []
    private var sidebarRoots: [SidebarNode] = []
    private var searchIndex: [SearchResultCategory: [SearchIndexEntry]] = [:]
    private var searchResultRows: [SearchResultRow] = []
    private var isBusy = false
    private var typographyHeights: [(NSLayoutConstraint, CGFloat)] = []
    private var renderedSessionID: UUID?
    private var sidebarViewStates: [UUID: SidebarViewState] = [:]
    private var pendingSidebarScrollAnchor: SidebarScrollAnchor?
    private var scheduledFetchTimers: [UUID: Timer] = [:]
    private var nextScheduledFetchDates: [UUID: Date] = [:]
    private var repositoryRadarDisplayTimer: Timer?

    private var activeSession: RepositorySession? {
        repositorySessions.first(where: { $0.id == activeSessionID })
    }

    private var repositoryInfo: RepositoryInfo? {
        activeSession?.info
    }

    private var snapshot: RepositorySnapshot? {
        activeSession?.snapshot
    }

    private var allCommits: [CommitSummary] {
        activeSession?.commits ?? []
    }

    private var selectedOid: String? {
        get { activeSession?.selectedOid }
        set { activeSession?.selectedOid = newValue }
    }

    private let repositoryTabStack = NSStackView()
    private let addRepositoryTabButton = NSButton()
    private let openButton = NSButton()
    private let fetchControl = NSSegmentedControl()
    private let pushButton = NSButton()
    private let newBranchButton = NSButton()
    private let newWorktreeButton = NSButton()
    private let languageButton = NSButton()
    private let settingsButton = NSButton()
    private let searchField = NSSearchField()
    private let searchResultsPanel = NSBox()
    private let searchResultsTable = NSTableView()
    private var searchResultsHeightConstraint: NSLayoutConstraint?
    private let statusLabel = NSTextField(labelWithString: "")
    private let progressIndicator = NSProgressIndicator()
    private let commitTable = ContextTableView()
    private let sidebarOutline = ContextOutlineView()
    private let inspectorTitle = NSTextField(wrappingLabelWithString: "")
    private let inspectorSubtitle = NSTextField(labelWithString: "")
    private let inspectorHelp = NSTextField(wrappingLabelWithString: "")
    private let inspectorScrollView = NSScrollView()
    private let inspectorDocumentView = FlippedView()
    private let inspectorContentStack = NSStackView()
    private weak var inspectorPane: NSView?
    private var displayedCommitMetadata: CommitMetadata?
    private var displayedCommitChanges: CommitChanges?
    private var displayedCommitChangesError: Error?
    private var inspectorChangesStack = NSStackView()
    private let detailLoader = CommitDetailLoader()
    private var detailSelectionKey: String?
    private var inspectorUsesCompactLayout = false
    private var inspectorLayoutUpdateGeneration = 0

    private let summaryColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("summary"))
    private let authorColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("author"))
    private let dateColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("date"))
    private let hashColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("hash"))
    private let refsColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("refs"))

    private let isoDateFormatter = ISO8601DateFormatter()
    private let displayDateFormatter = DateFormatter()
    private let commitTimeFormatter = DateFormatter()
    private let commitDayFormatter = DateFormatter()
    private let commitYearFormatter = DateFormatter()
    private let fullCommitDateFormatter = DateFormatter()
    private let repositoryRadarRelativeDateFormatter = RelativeDateTimeFormatter()

    init(localizer: Localizer) {
        self.localizer = localizer
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1420, height: 820),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.minSize = NSSize(width: 980, height: 620)
        window.center()
        super.init(window: window)
        buildInterface()
        applyLocalization()
        applyTypography()
        startRepositoryRadarDisplayTimer()
    }

    deinit {
        scheduledFetchTimers.values.forEach { $0.invalidate() }
        repositoryRadarDisplayTimer?.invalidate()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    private func typographyHeight(_ view: NSView, base: CGFloat) -> NSLayoutConstraint {
        let constraint = view.heightAnchor.constraint(equalToConstant: AppTypography.scaled(base))
        typographyHeights.append((constraint, base))
        return constraint
    }

    @objc func increaseFontSize(_ sender: Any?) { adjustFontSize(by: 1) }
    @objc func decreaseFontSize(_ sender: Any?) { adjustFontSize(by: -1) }

    private func adjustFontSize(by delta: Int) {
        guard NSApp.modalWindow == nil,
              AppPreferences.shared.adjustFontSize(by: delta) else { return }
        applyTypography()
    }

    private func applyTypography() {
        for (constraint, base) in typographyHeights { constraint.constant = AppTypography.scaled(base) }
        for button in [openButton, pushButton, newBranchButton, newWorktreeButton, languageButton, settingsButton] {
            button.font = AppTypography.font()
        }
        fetchControl.font = AppTypography.font()
        searchField.font = AppTypography.font()
        inspectorTitle.font = AppTypography.font(.title, weight: .semibold)
        inspectorSubtitle.font = AppTypography.font(.secondary, monospaced: true)
        inspectorHelp.font = AppTypography.font(.secondary)
        statusLabel.font = AppTypography.font(.secondary)
        sidebarOutline.rowHeight = AppTypography.scaled(30)
        commitTable.rowHeight = AppTypography.scaled(28)
        for column in commitTable.tableColumns { column.headerCell.font = AppTypography.font() }
        rebuildRepositoryTabs()
        rebuildSidebar()
        commitTable.reloadData()
        updateSearchResults(for: searchField.stringValue)
        if let metadata = displayedCommitMetadata {
            renderInspectorMetadata(metadata)
        } else if selectedOid == nil {
            showInspectorEmptyState()
        }
    }

    private func buildInterface() {
        guard let window else { return }
        let content = NSView()
        content.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = content

        let repositoryTabBar = makeRepositoryTabBar()
        let topBar = makeTopBar()
        let splitView = makeSplitView()
        let bottomBar = makeBottomBar()
        configureSearchResultsPanel()
        repositoryTabBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.translatesAutoresizingMaskIntoConstraints = false
        splitView.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        searchResultsPanel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(repositoryTabBar)
        content.addSubview(topBar)
        content.addSubview(splitView)
        content.addSubview(bottomBar)
        content.addSubview(searchResultsPanel)

        let searchResultsHeightConstraint = searchResultsPanel.heightAnchor.constraint(
            equalToConstant: SearchResultsLayout.itemRowHeight
        )
        self.searchResultsHeightConstraint = searchResultsHeightConstraint

        NSLayoutConstraint.activate([
            repositoryTabBar.topAnchor.constraint(equalTo: content.topAnchor),
            repositoryTabBar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            repositoryTabBar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            typographyHeight(repositoryTabBar, base: 72),

            topBar.topAnchor.constraint(equalTo: repositoryTabBar.bottomAnchor),
            topBar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            typographyHeight(topBar, base: 56),

            splitView.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            splitView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            splitView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            splitView.bottomAnchor.constraint(equalTo: bottomBar.topAnchor),

            bottomBar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            typographyHeight(bottomBar, base: 30),

            searchResultsPanel.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 2),
            searchResultsPanel.trailingAnchor.constraint(equalTo: searchField.trailingAnchor),
            searchResultsPanel.widthAnchor.constraint(equalToConstant: SearchResultsLayout.panelWidth),
            searchResultsPanel.leadingAnchor.constraint(greaterThanOrEqualTo: content.leadingAnchor, constant: 14),
            searchResultsHeightConstraint
        ])

        commitTable.contextMenuProvider = { [weak self] row in
            self?.commitContextMenu(for: row)
        }
        sidebarOutline.contextMenuProvider = { [weak self] row in
            self?.sidebarContextMenu(for: row)
        }
        sidebarOutline.copyTextProvider = { [weak self] in
            guard let self,
                  let node = sidebarOutline.item(atRow: sidebarOutline.selectedRow) as? SidebarNode,
                  node.kind == .branch else { return nil }
            return node.reference?.name
        }

        DispatchQueue.main.async {
            let minimumInspectorDividerPosition = splitView.bounds.minX
                + MainSplitLayout.preferredSidebarWidth
                + splitView.dividerThickness
                + MainSplitLayout.minimumCommitListWidth
            splitView.setPosition(
                max(
                    minimumInspectorDividerPosition,
                    splitView.bounds.maxX - MainSplitLayout.preferredInspectorWidth
                ),
                ofDividerAt: 1
            )
            splitView.setPosition(
                splitView.bounds.minX + MainSplitLayout.preferredSidebarWidth,
                ofDividerAt: 0
            )
        }
    }

    private func makeRepositoryTabBar() -> NSView {
        let visual = NSVisualEffectView()
        visual.material = .headerView
        visual.blendingMode = .withinWindow
        visual.state = .active

        repositoryTabStack.orientation = .horizontal
        repositoryTabStack.alignment = .centerY
        repositoryTabStack.distribution = .fill
        repositoryTabStack.spacing = 5

        let documentView = NSView()
        documentView.translatesAutoresizingMaskIntoConstraints = false
        repositoryTabStack.translatesAutoresizingMaskIntoConstraints = false
        documentView.addSubview(repositoryTabStack)

        let scrollView = NSScrollView()
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.documentView = documentView
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        addRepositoryTabButton.target = self
        addRepositoryTabButton.action = #selector(openRepository(_:))
        addRepositoryTabButton.image = NSImage(
            systemSymbolName: "plus",
            accessibilityDescription: nil
        )
        addRepositoryTabButton.bezelStyle = .circular
        addRepositoryTabButton.translatesAutoresizingMaskIntoConstraints = false

        visual.addSubview(scrollView)
        visual.addSubview(addRepositoryTabButton)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: visual.leadingAnchor, constant: 8),
            scrollView.trailingAnchor.constraint(
                equalTo: addRepositoryTabButton.leadingAnchor,
                constant: -5
            ),
            scrollView.topAnchor.constraint(equalTo: visual.topAnchor, constant: 5),
            scrollView.bottomAnchor.constraint(equalTo: visual.bottomAnchor, constant: -5),

            addRepositoryTabButton.trailingAnchor.constraint(
                equalTo: visual.trailingAnchor,
                constant: -8
            ),
            addRepositoryTabButton.centerYAnchor.constraint(equalTo: visual.centerYAnchor),
            addRepositoryTabButton.widthAnchor.constraint(equalToConstant: 26),
            addRepositoryTabButton.heightAnchor.constraint(equalToConstant: 26),

            documentView.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            documentView.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            documentView.bottomAnchor.constraint(equalTo: scrollView.contentView.bottomAnchor),
            documentView.heightAnchor.constraint(equalTo: scrollView.contentView.heightAnchor),
            documentView.widthAnchor.constraint(greaterThanOrEqualTo: scrollView.contentView.widthAnchor),

            repositoryTabStack.leadingAnchor.constraint(equalTo: documentView.leadingAnchor),
            repositoryTabStack.trailingAnchor.constraint(equalTo: documentView.trailingAnchor),
            repositoryTabStack.topAnchor.constraint(equalTo: documentView.topAnchor),
            repositoryTabStack.bottomAnchor.constraint(equalTo: documentView.bottomAnchor)
        ])
        return visual
    }

    private func makeTopBar() -> NSView {
        let visual = NSVisualEffectView()
        visual.material = .headerView
        visual.blendingMode = .withinWindow
        visual.state = .active

        configureToolbarButton(openButton, symbol: "folder", action: #selector(openRepository(_:)))
        fetchControl.segmentCount = 2
        fetchControl.trackingMode = .momentary
        fetchControl.segmentStyle = .rounded
        fetchControl.segmentDistribution = .fit
        fetchControl.controlSize = .large
        fetchControl.font = AppTypography.font()
        fetchControl.target = self
        fetchControl.action = #selector(fetchControlActivated(_:))
        fetchControl.setWidth(24, forSegment: 1)
        fetchControl.setContentHuggingPriority(.required, for: .horizontal)
        configureToolbarButton(pushButton, symbol: "arrow.up.circle", action: #selector(push(_:)))
        configureToolbarButton(newBranchButton, symbol: "point.3.connected.trianglepath.dotted", action: #selector(newBranch(_:)))
        configureToolbarButton(newWorktreeButton, symbol: "square.split.2x1", action: #selector(newWorktree(_:)))
        configureToolbarButton(languageButton, symbol: "globe", action: #selector(toggleLanguage(_:)))

        searchField.target = self
        searchField.action = #selector(searchChanged(_:))
        searchField.delegate = self
        searchField.sendsSearchStringImmediately = true
        searchField.controlSize = .large
        searchField.font = AppTypography.font()
        searchField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        searchField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let stack = NSStackView(views: [
            openButton,
            fetchControl,
            pushButton,
            newBranchButton,
            newWorktreeButton,
            searchField,
            languageButton
        ])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.distribution = .fill
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 9, left: 14, bottom: 9, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        visual.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: visual.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: visual.trailingAnchor),
            stack.topAnchor.constraint(equalTo: visual.topAnchor),
            stack.bottomAnchor.constraint(equalTo: visual.bottomAnchor)
        ])
        searchField.widthAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true
        typographyHeight(searchField, base: 32).isActive = true
        [
            openButton,
            pushButton,
            newBranchButton,
            newWorktreeButton,
            languageButton
        ].forEach {
            $0.heightAnchor.constraint(equalTo: searchField.heightAnchor).isActive = true
        }
        fetchControl.heightAnchor.constraint(equalTo: searchField.heightAnchor).isActive = true
        return visual
    }

    private func configureSearchResultsPanel() {
        searchResultsPanel.boxType = .custom
        searchResultsPanel.titlePosition = .noTitle
        searchResultsPanel.cornerRadius = 8
        searchResultsPanel.borderWidth = 1
        searchResultsPanel.borderColor = .separatorColor
        searchResultsPanel.fillColor = .windowBackgroundColor
        searchResultsPanel.contentViewMargins = .zero
        searchResultsPanel.isHidden = true

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("searchResult"))
        column.resizingMask = .autoresizingMask
        searchResultsTable.addTableColumn(column)
        searchResultsTable.headerView = nil
        searchResultsTable.intercellSpacing = .zero
        searchResultsTable.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        searchResultsTable.backgroundColor = .clear
        searchResultsTable.selectionHighlightStyle = .regular
        searchResultsTable.allowsEmptySelection = true
        searchResultsTable.dataSource = self
        searchResultsTable.delegate = self
        searchResultsTable.target = self
        searchResultsTable.action = #selector(searchResultActivated(_:))

        let scrollView = NSScrollView()
        scrollView.documentView = searchResultsTable
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        guard let panelContent = searchResultsPanel.contentView else { return }
        panelContent.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: panelContent.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: panelContent.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: panelContent.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: panelContent.bottomAnchor)
        ])
    }

    private func configureToolbarButton(_ button: NSButton, symbol: String, action: Selector) {
        button.target = self
        button.action = action
        button.bezelStyle = .rounded
        button.controlSize = .large
        button.font = AppTypography.font()
        button.imagePosition = .imageLeading
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        button.lineBreakMode = .byTruncatingTail
        button.setContentHuggingPriority(.required, for: .horizontal)
    }

    private func rebuildRepositoryTabs() {
        let scrollView = repositoryTabStack.enclosingScrollView
        let previousScrollOrigin = scrollView?.contentView.bounds.origin
        repositoryTabStack.arrangedSubviews.forEach { view in
            repositoryTabStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        for session in repositorySessions {
            let isActive = session.id == activeSessionID
            let container = NSBox()
            container.boxType = .custom
            container.cornerRadius = 8
            container.borderWidth = isActive ? 1.5 : 1
            container.borderColor = isActive
                ? NSColor.controlAccentColor.withAlphaComponent(0.75)
                : NSColor.separatorColor
            container.fillColor = isActive
                ? NSColor.controlAccentColor.withAlphaComponent(0.14)
                : NSColor.controlBackgroundColor.withAlphaComponent(0.5)

            let selectButton = RepositoryRadarButton(
                title: "",
                target: self,
                action: #selector(selectRepositoryTab(_:))
            )
            selectButton.identifier = NSUserInterfaceItemIdentifier(session.id.uuidString)
            selectButton.isBordered = false
            selectButton.isEnabled = !isBusy
            selectButton.translatesAutoresizingMaskIntoConstraints = false

            let titleLabel = NSTextField(labelWithString: session.info.name)
            titleLabel.font = AppTypography.font(.body, weight: .semibold)
            titleLabel.maximumNumberOfLines = 1
            titleLabel.lineBreakMode = .byTruncatingMiddle
            titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

            let branchLabel = NSTextField(
                labelWithString: session.snapshot.currentBranch ?? "HEAD"
            )
            branchLabel.font = AppTypography.font(.secondary)
            branchLabel.textColor = .secondaryLabelColor
            branchLabel.maximumNumberOfLines = 1
            branchLabel.lineBreakMode = .byTruncatingMiddle
            branchLabel.alignment = .right
            branchLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

            let header = NSStackView(views: [titleLabel, branchLabel])
            header.orientation = .horizontal
            header.alignment = .firstBaseline
            header.distribution = .fill
            header.spacing = 8

            let radarStatusLabel = NSTextField(labelWithAttributedString: radarStatus(for: session))
            radarStatusLabel.maximumNumberOfLines = 1
            radarStatusLabel.lineBreakMode = .byTruncatingTail

            let cardContent = NSStackView(views: [header, radarStatusLabel])
            cardContent.orientation = .vertical
            cardContent.alignment = .leading
            cardContent.spacing = 4
            cardContent.translatesAutoresizingMaskIntoConstraints = false
            selectButton.addSubview(cardContent)

            let accessibilityLabel = radarAccessibilityLabel(for: session)
            selectButton.toolTip = localizer.text(
                "tabs.radar.tooltip",
                arguments: [
                    "root": session.info.root,
                    "status": accessibilityLabel
                ]
            )
            selectButton.setAccessibilityLabel(
                isActive
                    ? localizer.text(
                        "tabs.radar.currentAccessibility",
                        arguments: ["status": accessibilityLabel]
                    )
                    : accessibilityLabel
            )
            selectButton.setAccessibilityHelp(session.info.root)
            [titleLabel, branchLabel, radarStatusLabel].forEach {
                $0.setAccessibilityElement(false)
            }

            let closeButton = NSButton(
                image: NSImage(
                    systemSymbolName: "xmark",
                    accessibilityDescription: nil
                ) ?? NSImage(),
                target: self,
                action: #selector(closeRepositoryTab(_:))
            )
            closeButton.identifier = NSUserInterfaceItemIdentifier(session.id.uuidString)
            closeButton.isBordered = false
            closeButton.imageScaling = .scaleProportionallyDown
            let closeDescription = localizer.text(
                "tabs.close.accessibility",
                arguments: ["repository": session.info.name]
            )
            closeButton.toolTip = closeDescription
            closeButton.setAccessibilityLabel(closeDescription)
            closeButton.isEnabled = !isBusy
            closeButton.translatesAutoresizingMaskIntoConstraints = false

            container.addSubview(selectButton)
            container.addSubview(closeButton)
            NSLayoutConstraint.activate([
                container.widthAnchor.constraint(equalToConstant: RepositoryRadarLayout.cardWidth),
                container.heightAnchor.constraint(equalToConstant: RepositoryRadarLayout.cardHeight),

                selectButton.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                selectButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor),
                selectButton.topAnchor.constraint(equalTo: container.topAnchor),
                selectButton.bottomAnchor.constraint(equalTo: container.bottomAnchor),

                cardContent.leadingAnchor.constraint(equalTo: selectButton.leadingAnchor, constant: 10),
                cardContent.trailingAnchor.constraint(equalTo: selectButton.trailingAnchor, constant: -5),
                cardContent.centerYAnchor.constraint(equalTo: selectButton.centerYAnchor),
                header.widthAnchor.constraint(equalTo: cardContent.widthAnchor),
                radarStatusLabel.widthAnchor.constraint(equalTo: cardContent.widthAnchor),

                closeButton.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -6),
                closeButton.topAnchor.constraint(equalTo: container.topAnchor, constant: 6),
                closeButton.widthAnchor.constraint(equalToConstant: 18),
                closeButton.heightAnchor.constraint(equalToConstant: 18)
            ])
            repositoryTabStack.addArrangedSubview(container)
        }

        let trailingSpacer = NSView()
        trailingSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        trailingSpacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        repositoryTabStack.addArrangedSubview(trailingSpacer)

        guard let scrollView, let previousScrollOrigin else { return }
        scrollView.documentView?.layoutSubtreeIfNeeded()
        let maximumOffset = max(
            0,
            (scrollView.documentView?.bounds.width ?? 0) - scrollView.contentView.bounds.width
        )
        scrollView.contentView.scroll(
            to: NSPoint(x: min(previousScrollOrigin.x, maximumOffset), y: 0)
        )
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func radarStatus(for session: RepositorySession) -> NSAttributedString {
        let snapshot = session.snapshot
        let status = NSMutableAttributedString()
        func append(_ value: String, color: NSColor, weight: NSFont.Weight = .regular) {
            if status.length > 0 {
                status.append(NSAttributedString(string: "  "))
            }
            status.append(
                NSAttributedString(
                    string: value,
                    attributes: [
                        .font: AppTypography.font(.secondary, weight: weight),
                        .foregroundColor: color
                    ]
                )
            )
        }

        append(
            localizer.text(snapshot.isClean ? "tabs.radar.clean" : "tabs.radar.dirty"),
            color: snapshot.isClean ? .secondaryLabelColor : .systemOrange,
            weight: snapshot.isClean ? .regular : .medium
        )
        append(
            "↑\(snapshot.ahead)",
            color: snapshot.ahead > 0 ? .systemGreen : .tertiaryLabelColor,
            weight: snapshot.ahead > 0 ? .medium : .regular
        )
        append(
            "↓\(snapshot.behind)",
            color: snapshot.behind > 0 ? .systemBlue : .tertiaryLabelColor,
            weight: snapshot.behind > 0 ? .medium : .regular
        )
        if snapshot.ahead > 0 {
            append(
                localizer.text("tabs.radar.pushNeeded"),
                color: .systemOrange,
                weight: .medium
            )
        } else if snapshot.upstream == nil {
            append(localizer.text("tabs.radar.noUpstream"), color: .systemOrange)
        }

        let fetch = radarFetchPresentation(for: snapshot.lastFetchTimestamp)
        append(fetch.text, color: fetch.needsAttention ? .systemOrange : .secondaryLabelColor)
        append(
            localizer.text(
                "tabs.radar.worktreesCompact",
                arguments: ["count": String(snapshot.worktrees.count)]
            ),
            color: .secondaryLabelColor
        )
        return status
    }

    private func radarAccessibilityLabel(for session: RepositorySession) -> String {
        let snapshot = session.snapshot
        let pushStatus: String
        if snapshot.ahead > 0 {
            pushStatus = localizer.text("tabs.radar.pushNeeded")
        } else if snapshot.upstream == nil {
            pushStatus = localizer.text("tabs.radar.noUpstream")
        } else {
            pushStatus = localizer.text("tabs.radar.noPushNeeded")
        }
        return localizer.text(
            "tabs.radar.accessibility",
            arguments: [
                "repository": session.info.name,
                "branch": snapshot.currentBranch ?? "HEAD",
                "cleanliness": localizer.text(
                    snapshot.isClean ? "tabs.radar.clean" : "tabs.radar.dirty"
                ),
                "ahead": String(snapshot.ahead),
                "behind": String(snapshot.behind),
                "push": pushStatus,
                "fetch": radarFetchPresentation(for: snapshot.lastFetchTimestamp).text,
                "worktrees": String(snapshot.worktrees.count)
            ]
        )
    }

    private func radarFetchPresentation(
        for timestamp: UInt64?
    ) -> (text: String, needsAttention: Bool) {
        guard let timestamp else {
            return (localizer.text("tabs.radar.fetchNever"), true)
        }
        let now = Date()
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        let elapsed = max(0, now.timeIntervalSince(date))
        if elapsed < 60 {
            return (localizer.text("tabs.radar.fetchJustNow"), false)
        }
        let relativeDate = min(date, now)
        let age = repositoryRadarRelativeDateFormatter.localizedString(
            for: relativeDate,
            relativeTo: now
        )
        return (
            localizer.text("tabs.radar.fetchAge", arguments: ["age": age]),
            elapsed >= 24 * 60 * 60
        )
    }

    private func startRepositoryRadarDisplayTimer() {
        guard !AppLaunchOptions.isHeadlessSmoke else { return }
        let timer = Timer(
            timeInterval: RepositoryRadarLayout.relativeTimeRefreshInterval,
            target: self,
            selector: #selector(refreshRepositoryRadarRelativeTimes(_:)),
            userInfo: nil,
            repeats: true
        )
        repositoryRadarDisplayTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc private func refreshRepositoryRadarRelativeTimes(_ timer: Timer) {
        guard timer === repositoryRadarDisplayTimer, !repositorySessions.isEmpty else { return }
        rebuildRepositoryTabs()
        if let column = commitTable.tableColumns.firstIndex(of: dateColumn) {
            commitTable.reloadData(
                forRowIndexes: IndexSet(integersIn: 0..<visibleCommits.count),
                columnIndexes: IndexSet(integer: column)
            )
        }
    }

    @objc private func selectRepositoryTab(_ sender: NSButton) {
        guard !isBusy,
              let rawID = sender.identifier?.rawValue,
              let id = UUID(uuidString: rawID),
              repositorySessions.contains(where: { $0.id == id }) else {
            return
        }
        activeSessionID = id
        persistRepositorySession()
        renderActiveSession()
        refreshRepository()
    }

    @objc private func closeRepositoryTab(_ sender: NSButton) {
        guard !isBusy,
              let rawID = sender.identifier?.rawValue,
              let id = UUID(uuidString: rawID),
              let index = repositorySessions.firstIndex(where: { $0.id == id }) else {
            return
        }

        let wasActive = id == activeSessionID
        scheduledFetchTimers.removeValue(forKey: id)?.invalidate()
        nextScheduledFetchDates.removeValue(forKey: id)
        repositorySessions.remove(at: index)
        sidebarViewStates.removeValue(forKey: id)
        if renderedSessionID == id {
            renderedSessionID = nil
        }
        if wasActive {
            if repositorySessions.isEmpty {
                activeSessionID = nil
            } else {
                activeSessionID = repositorySessions[min(index, repositorySessions.count - 1)].id
            }
        }
        persistRepositorySession()
        renderActiveSession()
    }

    private func makeSplitView() -> NSSplitView {
        let splitView = NSSplitView()
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.autosaveName = "GitDeck.MainSplit"
        splitView.delegate = self

        let sidebar = makeSidebar()
        let commits = makeCommitList()
        let inspector = makeInspector()
        sidebar.frame = NSRect(x: 0, y: 0, width: 250, height: 700)
        commits.frame = NSRect(x: 250, y: 0, width: 760, height: 700)
        inspector.frame = NSRect(x: 1010, y: 0, width: 410, height: 700)
        splitView.addArrangedSubview(sidebar)
        splitView.addArrangedSubview(commits)
        splitView.addArrangedSubview(inspector)
        return splitView
    }

    private func makeSidebar() -> NSView {
        let container = NSVisualEffectView()
        container.material = .sidebar
        container.blendingMode = .withinWindow
        container.state = .active

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("sidebar"))
        column.resizingMask = .autoresizingMask
        sidebarOutline.addTableColumn(column)
        sidebarOutline.outlineTableColumn = column
        sidebarOutline.headerView = nil
        sidebarOutline.rowHeight = AppTypography.scaled(30)
        sidebarOutline.indentationPerLevel = 12
        sidebarOutline.dataSource = self
        sidebarOutline.delegate = self
        sidebarOutline.target = self
        sidebarOutline.doubleAction = #selector(sidebarDoubleClick(_:))

        let scrollView = NSScrollView()
        scrollView.documentView = sidebarOutline
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: container.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        return container
    }

    private func makeCommitList() -> NSView {
        let container = NSView()
        summaryColumn.width = 360
        summaryColumn.minWidth = 220
        summaryColumn.resizingMask = [.autoresizingMask, .userResizingMask]
        authorColumn.width = 125
        authorColumn.minWidth = 90
        dateColumn.width = 145
        dateColumn.minWidth = 120
        hashColumn.width = 82
        hashColumn.minWidth = 70
        refsColumn.width = 160
        refsColumn.minWidth = 80

        [summaryColumn, authorColumn, dateColumn, hashColumn, refsColumn].forEach {
            commitTable.addTableColumn($0)
        }
        commitTable.dataSource = self
        commitTable.delegate = self
        commitTable.rowHeight = AppTypography.scaled(28)
        commitTable.usesAlternatingRowBackgroundColors = false
        commitTable.backgroundColor = .textBackgroundColor
        commitTable.allowsMultipleSelection = true
        commitTable.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle

        let scrollView = NSScrollView()
        scrollView.documentView = commitTable
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: container.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        return container
    }

    private func makeInspector() -> NSView {
        let container = NSView()
        inspectorPane = container

        inspectorTitle.font = AppTypography.font(.title, weight: .semibold)
        inspectorTitle.maximumNumberOfLines = 2
        inspectorTitle.lineBreakMode = .byTruncatingTail
        inspectorTitle.isSelectable = true
        inspectorSubtitle.font = AppTypography.font(.secondary, weight: .regular, monospaced: true)
        inspectorSubtitle.textColor = .secondaryLabelColor
        inspectorSubtitle.lineBreakMode = .byTruncatingMiddle
        inspectorSubtitle.isSelectable = true
        inspectorSubtitle.isHidden = true
        inspectorHelp.font = AppTypography.font(.secondary)
        inspectorHelp.textColor = .secondaryLabelColor
        inspectorHelp.maximumNumberOfLines = 3

        let headerStack = NSStackView(
            views: [inspectorTitle, inspectorSubtitle, inspectorHelp]
        )
        headerStack.orientation = .vertical
        headerStack.alignment = .leading
        headerStack.spacing = 4
        headerStack.setContentHuggingPriority(.required, for: .vertical)
        headerStack.setContentCompressionResistancePriority(.required, for: .vertical)
        typographyHeight(headerStack, base: 84).isActive = true
        [inspectorTitle, inspectorSubtitle, inspectorHelp].forEach {
            $0.widthAnchor.constraint(equalTo: headerStack.widthAnchor).isActive = true
        }

        inspectorContentStack.orientation = .vertical
        inspectorContentStack.alignment = .leading
        inspectorContentStack.spacing = 14
        inspectorContentStack.setContentHuggingPriority(.required, for: .vertical)
        inspectorContentStack.setContentCompressionResistancePriority(.required, for: .vertical)
        inspectorContentStack.translatesAutoresizingMaskIntoConstraints = false
        inspectorDocumentView.translatesAutoresizingMaskIntoConstraints = false
        inspectorDocumentView.addSubview(inspectorContentStack)

        inspectorScrollView.documentView = inspectorDocumentView
        inspectorScrollView.hasVerticalScroller = true
        inspectorScrollView.autohidesScrollers = true
        inspectorScrollView.drawsBackground = false
        inspectorScrollView.setContentHuggingPriority(.defaultLow, for: .vertical)
        inspectorScrollView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)

        let separator = NSBox()
        separator.boxType = .separator

        [headerStack, separator, inspectorScrollView].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview($0)
        }
        let contentBottomConstraint = inspectorContentStack.bottomAnchor.constraint(
            equalTo: inspectorDocumentView.bottomAnchor,
            constant: -14
        )
        contentBottomConstraint.priority = .defaultHigh
        NSLayoutConstraint.activate([
            headerStack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            headerStack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            headerStack.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),

            separator.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            separator.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            separator.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 10),

            inspectorScrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            inspectorScrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            inspectorScrollView.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 4),
            inspectorScrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            inspectorDocumentView.leadingAnchor.constraint(
                equalTo: inspectorScrollView.contentView.leadingAnchor
            ),
            inspectorDocumentView.trailingAnchor.constraint(
                equalTo: inspectorScrollView.contentView.trailingAnchor
            ),
            inspectorDocumentView.topAnchor.constraint(
                equalTo: inspectorScrollView.contentView.topAnchor
            ),
            inspectorDocumentView.widthAnchor.constraint(
                equalTo: inspectorScrollView.contentView.widthAnchor
            ),
            inspectorDocumentView.heightAnchor.constraint(
                greaterThanOrEqualTo: inspectorScrollView.contentView.heightAnchor
            ),

            inspectorContentStack.leadingAnchor.constraint(
                equalTo: inspectorDocumentView.leadingAnchor,
                constant: 14
            ),
            inspectorContentStack.trailingAnchor.constraint(
                equalTo: inspectorDocumentView.trailingAnchor,
                constant: -14
            ),
            inspectorContentStack.topAnchor.constraint(
                equalTo: inspectorDocumentView.topAnchor,
                constant: 12
            ),
            inspectorContentStack.bottomAnchor.constraint(
                lessThanOrEqualTo: inspectorDocumentView.bottomAnchor,
                constant: -14
            ),
            contentBottomConstraint
        ])
        return container
    }

    private func replaceInspectorContent(with views: [NSView]) {
        for view in inspectorContentStack.arrangedSubviews {
            inspectorContentStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for (index, view) in views.enumerated() {
            if index > 0 {
                let separator = NSBox()
                separator.boxType = .separator
                inspectorContentStack.addArrangedSubview(separator)
                separator.widthAnchor.constraint(
                    equalTo: inspectorContentStack.widthAnchor
                ).isActive = true
            }
            inspectorContentStack.addArrangedSubview(view)
            view.widthAnchor.constraint(
                equalTo: inspectorContentStack.widthAnchor
            ).isActive = true
        }
        inspectorDocumentView.layoutSubtreeIfNeeded()
        inspectorScrollView.contentView.scroll(to: .zero)
        inspectorScrollView.reflectScrolledClipView(inspectorScrollView.contentView)
    }

    private func setInspectorHeader(title: String, subtitle: String? = nil, showsHelp: Bool) {
        inspectorTitle.stringValue = title
        inspectorSubtitle.stringValue = subtitle ?? ""
        inspectorSubtitle.isHidden = subtitle?.isEmpty != false
        inspectorHelp.isHidden = !showsHelp
    }

    private func makeInspectorText(
        _ text: String,
        color: NSColor = .labelColor,
        monospaced: Bool = false
    ) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = monospaced
            ? AppTypography.font(.body, weight: .regular, monospaced: true)
            : AppTypography.font()
        field.textColor = color
        field.isSelectable = true
        return field
    }

    private func showInspectorEmptyState() {
        detailLoader.cancel()
        detailSelectionKey = nil
        displayedCommitMetadata = nil
        setInspectorHeader(
            title: localizer.text("inspector.title"),
            showsHelp: true
        )
        replaceInspectorContent(with: [
            makeInspectorText(
                localizer.text("inspector.selectCommit"),
                color: .secondaryLabelColor
            )
        ])
    }

    private func showInspectorLoading(commit: CommitSummary) {
        displayedCommitMetadata = nil
        displayedCommitChanges = nil
        displayedCommitChangesError = nil
        let subtitle = [commit.shortOid, commit.decorations]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        setInspectorHeader(
            title: commit.summary,
            subtitle: subtitle,
            showsHelp: false
        )
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.startAnimation(nil)
        let label = makeInspectorText(
            localizer.text("inspector.loading"),
            color: .secondaryLabelColor
        )
        let stack = NSStackView(views: [spinner, label])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        replaceInspectorContent(with: [stack])
    }

    private func showInspectorText(title: String, text: String, monospaced: Bool = false) {
        displayedCommitMetadata = nil
        setInspectorHeader(title: title, showsHelp: false)
        replaceInspectorContent(with: [makeInspectorText(text, monospaced: monospaced)])
    }

    private func makeInspectorSection(titleKey: String, views: [NSView]) -> NSView {
        let title = NSTextField(labelWithString: localizer.text(titleKey))
        title.font = AppTypography.font(.body, weight: .semibold)
        title.textColor = .secondaryLabelColor
        let content = NSStackView(views: views)
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 7
        views.forEach {
            $0.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
        }
        let section = NSStackView(views: [title, content])
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = 8
        content.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true

        let background = NSBox()
        background.boxType = .custom
        background.borderWidth = 1
        background.cornerRadius = 6
        background.borderColor = .separatorColor
        background.fillColor = .controlBackgroundColor
        section.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(section)
        NSLayoutConstraint.activate([
            section.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 10),
            section.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -10),
            section.topAnchor.constraint(equalTo: background.topAnchor, constant: 10),
            section.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -10)
        ])
        return background
    }

    private func makeMetadataRow(
        labelKey: String,
        value: String,
        toolTip: String? = nil,
        compact: Bool
    ) -> NSView {
        let label = NSTextField(labelWithString: localizer.text(labelKey))
        label.font = AppTypography.font(.secondary, weight: .medium)
        label.textColor = .secondaryLabelColor
        label.toolTip = toolTip
        let valueField = makeInspectorText(value)
        valueField.toolTip = toolTip
        if let toolTip {
            label.setAccessibilityHelp(toolTip)
            valueField.setAccessibilityHelp(toolTip)
        }
        valueField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [label, valueField])
        row.setContentHuggingPriority(.required, for: .vertical)
        row.setContentCompressionResistancePriority(.required, for: .vertical)
        if compact {
            row.orientation = .vertical
            row.alignment = .leading
            row.spacing = 2
            valueField.trailingAnchor.constraint(
                lessThanOrEqualTo: row.trailingAnchor
            ).isActive = true
        } else {
            row.orientation = .horizontal
            row.alignment = .firstBaseline
            row.spacing = 10
            label.widthAnchor.constraint(equalToConstant: AppTypography.scaled(96)).isActive = true
        }
        return row
    }

    private func makeInformationSection(detail: CommitMetadata, compact: Bool) -> NSView {
        let identityDiffers = detail.authorName != detail.committerName
            || detail.authorEmail != detail.committerEmail
        let dateDiffers = detail.authorDate != detail.committerDate
        var rows = [
            makeMetadataRow(
                labelKey: "inspector.metadata.author",
                value: detail.authorName,
                compact: compact
            ),
            makeMetadataRow(
                labelKey: "inspector.metadata.email",
                value: detail.authorEmail,
                compact: compact
            )
        ]
        if identityDiffers || dateDiffers {
            rows.append(
                makeMetadataRow(
                    labelKey: "inspector.metadata.authoredAt",
                    value: formattedDate(detail.authorDate),
                    toolTip: [
                        localizer.text("inspector.metadata.authoredAt.tooltip"),
                        detail.authorDate
                    ].joined(separator: "\n"),
                    compact: compact
                )
            )
        }
        if identityDiffers {
            rows.append(
                makeMetadataRow(
                    labelKey: "inspector.metadata.committer",
                    value: detail.committerName,
                    compact: compact
                )
            )
            rows.append(
                makeMetadataRow(
                    labelKey: "inspector.metadata.committerEmail",
                    value: detail.committerEmail,
                    compact: compact
                )
            )
        }
        rows.append(
            makeMetadataRow(
                labelKey: "inspector.metadata.committedAt",
                value: formattedDate(detail.committerDate),
                toolTip: [
                    localizer.text("inspector.metadata.committedAt.tooltip"),
                    detail.committerDate
                ].joined(separator: "\n"),
                compact: compact
            )
        )
        return makeInspectorSection(
            titleKey: "inspector.section.information",
            views: rows
        )
    }

    private func makeMessageSection(detail: CommitMetadata) -> NSView {
        let body = detail.body.isEmpty
            ? localizer.text("inspector.noMessage")
            : detail.body
        return makeInspectorSection(
            titleKey: "inspector.section.message",
            views: [
                makeInspectorText(
                    body,
                    color: detail.body.isEmpty ? .secondaryLabelColor : .labelColor
                )
            ]
        )
    }

    private func makeChangeSummary(detail: CommitChanges) -> NSView {
        let files = NSTextField(
            labelWithString: localizer.text(
                "inspector.filesChanged",
                arguments: ["count": String(detail.files.count)]
            )
        )
        files.font = AppTypography.font(.body, weight: .medium)
        files.textColor = .secondaryLabelColor
        let additions = NSTextField(labelWithString: "+\(detail.additions)")
        additions.font = AppTypography.font(.body, weight: .semibold, monospaced: true)
        additions.textColor = .systemGreen
        let deletions = NSTextField(labelWithString: "−\(detail.deletions)")
        deletions.font = AppTypography.font(.body, weight: .semibold, monospaced: true)
        deletions.textColor = .systemRed
        let stack = NSStackView(views: [files, additions, deletions])
        stack.orientation = .horizontal
        stack.alignment = .firstBaseline
        stack.spacing = 12
        return stack
    }

    private func fileStatusPresentation(_ status: String) -> (String, String, NSColor) {
        switch status.first {
        case "A": return ("A", "inspector.fileStatus.added", .systemGreen)
        case "D": return ("D", "inspector.fileStatus.deleted", .systemRed)
        case "R": return ("R", "inspector.fileStatus.renamed", .systemPurple)
        case "C": return ("C", "inspector.fileStatus.copied", .systemPurple)
        default: return ("M", "inspector.fileStatus.modified", .systemOrange)
        }
    }

    private func makeFileRow(file: CommitFileChange) -> NSView {
        let presentation = fileStatusPresentation(file.status)
        let status = NSTextField(labelWithString: presentation.0)
        status.font = AppTypography.font(.body, weight: .bold, monospaced: true)
        status.textColor = presentation.2
        status.alignment = .center
        status.setAccessibilityLabel(localizer.text(presentation.1))
        status.widthAnchor.constraint(equalToConstant: 20).isActive = true

        let displayPath = file.previousPath.map { "\($0) → \(file.path)" } ?? file.path
        let path = NSTextField(labelWithString: displayPath)
        path.font = AppTypography.font(.body, weight: .regular, monospaced: true)
        path.lineBreakMode = .byTruncatingMiddle
        path.toolTip = displayPath
        path.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let stats = NSTextField(labelWithString: "")
        stats.font = AppTypography.font(.secondary, weight: .medium, monospaced: true)
        if let added = file.additions, let deleted = file.deletions {
            let value = NSMutableAttributedString(
                string: "+\(added)",
                attributes: [.foregroundColor: NSColor.systemGreen]
            )
            value.append(NSAttributedString(string: "  "))
            value.append(
                NSAttributedString(
                    string: "−\(deleted)",
                    attributes: [.foregroundColor: NSColor.systemRed]
                )
            )
            stats.attributedStringValue = value
        } else {
            stats.stringValue = localizer.text("inspector.binary")
            stats.textColor = .secondaryLabelColor
        }
        stats.setContentHuggingPriority(.required, for: .horizontal)
        let row = NSStackView(views: [status, path, stats])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 7
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: AppTypography.scaled(26)).isActive = true
        return row
    }

    private func makeFilesList(detail: CommitChanges) -> NSView {
        guard !detail.files.isEmpty else {
            return makeInspectorText(
                localizer.text("inspector.noFiles"),
                color: .secondaryLabelColor
            )
        }
        return CommitFilesView(
            files: detail.files,
            label: localizer.text("inspector.section.changes")
        ) { [weak self] file in
            self?.makeFileRow(file: file) ?? NSView()
        }
    }

    private func renderInspectorChanges() {
        for view in inspectorChangesStack.arrangedSubviews {
            inspectorChangesStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        let views: [NSView]
        if let changes = displayedCommitChanges {
            views = [makeChangeSummary(detail: changes), makeFilesList(detail: changes)]
        } else if let error = displayedCommitChangesError {
            let retry = NSButton(
                title: localizer.text("inspector.retryChanges"),
                target: self,
                action: #selector(retryCommitChanges(_:))
            )
            retry.font = AppTypography.font()
            retry.toolTip = localizer.text("inspector.retryChanges.tooltip")
            views = [makeInspectorText(errorText(error)), retry]
        } else {
            views = [makeInspectorText(localizer.text("inspector.loadingChanges"), color: .secondaryLabelColor)]
        }
        inspectorChangesStack.orientation = .vertical
        inspectorChangesStack.alignment = .leading
        inspectorChangesStack.spacing = 8
        for view in views {
            inspectorChangesStack.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: inspectorChangesStack.widthAnchor).isActive = true
        }
        inspectorDocumentView.layoutSubtreeIfNeeded()
    }

    @objc private func retryCommitChanges(_ sender: Any?) {
        detailSelectionKey = nil
        loadSelectedCommit()
    }

    private func renderInspectorMetadata(_ detail: CommitMetadata) {
        displayedCommitMetadata = detail
        inspectorUsesCompactLayout = (inspectorPane?.bounds.width ?? 0) < 380
        let decorations = visibleCommits.first(where: { $0.oid == detail.oid })?.decorations ?? ""
        let subtitle = [detail.shortOid, decorations]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        setInspectorHeader(title: detail.subject, subtitle: subtitle, showsHelp: false)
        inspectorChangesStack = NSStackView()
        renderInspectorChanges()
        replaceInspectorContent(with: [
            makeInformationSection(detail: detail, compact: inspectorUsesCompactLayout),
            makeMessageSection(detail: detail),
            makeInspectorSection(titleKey: "inspector.section.changes", views: [inspectorChangesStack])
        ])
    }

    private func makeBottomBar() -> NSView {
        let visual = NSVisualEffectView()
        visual.material = .headerView
        visual.blendingMode = .withinWindow
        visual.state = .active

        settingsButton.target = self
        settingsButton.action = #selector(showSettings(_:))
        settingsButton.bezelStyle = .inline
        settingsButton.controlSize = .small
        settingsButton.imagePosition = .imageOnly
        settingsButton.imageScaling = .scaleProportionallyDown
        settingsButton.image = NSImage(
            systemSymbolName: "gearshape",
            accessibilityDescription: nil
        )
        settingsButton.setContentHuggingPriority(.required, for: .horizontal)
        settingsButton.widthAnchor.constraint(equalToConstant: 24).isActive = true
        typographyHeight(settingsButton, base: 22).isActive = true

        progressIndicator.style = .spinning
        progressIndicator.controlSize = .small
        progressIndicator.isDisplayedWhenStopped = false

        statusLabel.font = AppTypography.font(.secondary)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingMiddle

        let stack = NSStackView(views: [settingsButton, progressIndicator, statusLabel])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 7
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        visual.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: visual.leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: visual.trailingAnchor),
            stack.topAnchor.constraint(equalTo: visual.topAnchor),
            stack.bottomAnchor.constraint(equalTo: visual.bottomAnchor)
        ])
        return visual
    }

    private func applyLocalization() {
        window?.title = localizer.text("app.title")
        setButton(openButton, titleKey: "toolbar.open", tooltipKey: "toolbar.open.tooltip")
        updateFetchControlPresentation()
        setButton(pushButton, titleKey: "toolbar.push", tooltipKey: "toolbar.push.tooltip")
        setButton(newBranchButton, titleKey: "toolbar.newBranch", tooltipKey: "toolbar.newBranch.tooltip")
        setButton(newWorktreeButton, titleKey: "toolbar.newWorktree", tooltipKey: "toolbar.newWorktree.tooltip")
        setButton(languageButton, titleKey: "toolbar.language", tooltipKey: "toolbar.language.tooltip")
        settingsButton.toolTip = localizer.text("settings.button.tooltip")
        settingsButton.setAccessibilityLabel(localizer.text("settings.button.accessibility"))
        addRepositoryTabButton.toolTip = localizer.text("tabs.add.tooltip")
        addRepositoryTabButton.setAccessibilityLabel(localizer.text("tabs.add.tooltip"))
        searchField.placeholderString = localizer.text("toolbar.search.placeholder")
        searchField.toolTip = localizer.text("toolbar.search.tooltip")
        searchField.setAccessibilityLabel(localizer.text("toolbar.search.placeholder"))
        searchResultsTable.setAccessibilityLabel(localizer.text("search.results.accessibility"))

        summaryColumn.title = localizer.text("table.summary")
        authorColumn.title = localizer.text("table.author")
        dateColumn.title = localizer.text("table.date")
        hashColumn.title = localizer.text("table.hash")
        refsColumn.title = localizer.text("table.refs")
        inspectorHelp.stringValue = localizer.text("inspector.help")

        displayDateFormatter.locale = Locale(identifier: localizer.languageCode)
        displayDateFormatter.timeZone = .autoupdatingCurrent
        displayDateFormatter.dateStyle = .short
        displayDateFormatter.timeStyle = .short
        for formatter in [
            commitTimeFormatter, commitDayFormatter, commitYearFormatter, fullCommitDateFormatter
        ] {
            formatter.locale = Locale(identifier: localizer.languageCode)
            formatter.timeZone = .autoupdatingCurrent
        }
        commitTimeFormatter.setLocalizedDateFormatFromTemplate("HHmm")
        commitDayFormatter.setLocalizedDateFormatFromTemplate("MMMddHHmm")
        commitYearFormatter.setLocalizedDateFormatFromTemplate("yyyyMMMddHHmm")
        fullCommitDateFormatter.dateStyle = .long
        fullCommitDateFormatter.timeStyle = .long
        repositoryRadarRelativeDateFormatter.locale = Locale(
            identifier: localizer.languageCode
        )
        repositoryRadarRelativeDateFormatter.unitsStyle = .abbreviated
        repositoryRadarRelativeDateFormatter.dateTimeStyle = .numeric

        if let detail = displayedCommitMetadata {
            renderInspectorMetadata(detail)
        } else if selectedOid == nil {
            showInspectorEmptyState()
        }
        if snapshot == nil {
            statusLabel.stringValue = localizer.text("status.ready")
        } else {
            updateRepositoryStatus()
        }
        rebuildSidebar()
        commitTable.reloadData()
        rebuildRepositoryTabs()
        updateSearchResults(for: searchField.stringValue)
    }

    private func setButton(_ button: NSButton, titleKey: String, tooltipKey: String) {
        button.title = localizer.text(titleKey)
        button.toolTip = localizer.text(tooltipKey)
    }

    private func updateFetchControlPresentation() {
        let rebaseUpstream = repositoryInfo.map {
            fetchRebasesUpstream(for: $0.root)
        } ?? false
        let modeKey = rebaseUpstream
            ? "fetchBehavior.fetchRebase"
            : "fetchBehavior.fetchOnly"
        let mode = localizer.text(modeKey)
        let accessibilityLabel = localizer.text(
            "toolbar.fetch.accessibility",
            arguments: ["mode": mode]
        )
        fetchControl.setLabel(localizer.text("toolbar.fetch"), forSegment: 0)
        fetchControl.setImage(
            NSImage(
                systemSymbolName: "arrow.down.circle",
                accessibilityDescription: nil
            ),
            forSegment: 0
        )
        fetchControl.setLabel("", forSegment: 1)
        fetchControl.setImage(
            NSImage(
                systemSymbolName: "chevron.down",
                accessibilityDescription: localizer.text(
                    "toolbar.fetchMenu.accessibility"
                )
            ),
            forSegment: 1
        )
        fetchControl.setToolTip(
            localizer.text(
                rebaseUpstream
                    ? "toolbar.fetch.fetchRebase.tooltip"
                    : "toolbar.fetch.fetchOnly.tooltip"
            ),
            forSegment: 0
        )
        fetchControl.setToolTip(
            localizer.text("toolbar.fetchMenu.tooltip"),
            forSegment: 1
        )
        fetchControl.cell?.setAccessibilityLabel(accessibilityLabel)
    }

    @objc func openRepository(_ sender: Any?) {
        guard !isBusy else { return }
        let panel = NSOpenPanel()
        panel.title = localizer.text("dialog.openRepository.title")
        panel.prompt = localizer.text("dialog.choose")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        loadRepositories(paths: panel.urls.map(\.path))
    }

    private var pendingOpens: [([String], String?, ((Bool) -> Void)?)] = []

    private func drainPendingOpens() {
        guard !isBusy, !pendingOpens.isEmpty else { return }
        let (paths, preferred, completion) = pendingOpens.removeFirst()
        loadRepositories(paths: paths, preferredActiveRoot: preferred, restoreCompletion: completion)
    }

    func loadRepositories(paths: [String], preferredActiveRoot: String? = nil, restoreCompletion: ((Bool) -> Void)? = nil) {
        guard !paths.isEmpty else { return }
        guard !isBusy else { pendingOpens.append((paths, preferredActiveRoot, restoreCompletion)); return }
        setBusy(true, statusKey: "status.loadingRepository")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                let loaded = try paths.map { path in
                    let info = try self.core.discover(path: path)
                    let snapshot = try self.core.snapshot(path: info.root)
                    return (info, snapshot)
                }
                DispatchQueue.main.async {
                    if restoreCompletion != nil && (loaded.map({ $0.0.root }) != paths || !self.repositorySessions.isEmpty) {
                        self.setBusy(false)
                        restoreCompletion?(false)
                        return
                    }
                    self.detailLoader.invalidate()
                    for (info, snapshot) in loaded {
                        if let existing = self.repositorySessions.first(where: {
                            $0.info.root == info.root
                        }) {
                            self.activeSessionID = existing.id
                            if existing.followsCurrentBranch {
                                existing.followCurrent(snapshot: snapshot)
                            } else {
                                existing.snapshot = snapshot
                            }
                        } else {
                            let session = RepositorySession(info: info, snapshot: snapshot)
                            self.repositorySessions.append(session)
                            self.activeSessionID = session.id
                            self.resetScheduledFetchTimer(for: session)
                        }
                    }
                    if let preferredActiveRoot,
                       let preferredSession = self.repositorySessions.first(where: {
                           $0.info.root == preferredActiveRoot
                       }) {
                        self.activeSessionID = preferredSession.id
                    }
                    self.persistRepositorySession()
                    self.renderActiveSession()
                    self.setBusy(false)
                    restoreCompletion?(true)
                }
            } catch {
                DispatchQueue.main.async {
                    self.setBusy(false)
                    if let restoreCompletion {
                        self.statusLabel.stringValue = self.errorText(error)
                        restoreCompletion(false)
                    } else {
                        self.present(error: error)
                    }
                }
            }
        }
    }

    func restoreRollingSession(_ saved: SavedRepositorySession, fallback: String, completion: @escaping (Bool) -> Void) {
        let roots = saved.roots ?? [fallback]
        let active = saved.roots == nil ? fallback : saved.activeRoot
        guard Set(roots).count == roots.count, active.map(roots.contains) ?? true else {
            completion(false)
            return
        }
        if roots.isEmpty { completion(true); return }
        loadRepositories(paths: roots, preferredActiveRoot: active, restoreCompletion: completion)
    }

    func restoreRepositorySession(fallbackPath: String?) -> Bool {
        guard !AppLaunchOptions.isHeadlessSmoke else { return false }
        let defaults = UserDefaults.standard
        var seenRoots: Set<String> = []
        let storedRoots = (defaults.stringArray(forKey: RepositorySessionDefaults.rootsKey) ?? [])
            .filter { root in
                var isDirectory: ObjCBool = false
                return seenRoots.insert(root).inserted
                    && FileManager.default.fileExists(atPath: root, isDirectory: &isDirectory)
                    && isDirectory.boolValue
            }
        if !storedRoots.isEmpty {
            loadRepositories(
                paths: storedRoots,
                preferredActiveRoot: defaults.string(
                    forKey: RepositorySessionDefaults.activeRootKey
                )
            )
            return true
        }
        guard let fallbackPath else { return false }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(
            atPath: fallbackPath,
            isDirectory: &isDirectory
        ), isDirectory.boolValue else {
            return false
        }
        loadRepositories(paths: [fallbackPath])
        return true
    }

    private func persistRepositorySession() {
        guard !AppLaunchOptions.isHeadlessSmoke else { return }
        let defaults = UserDefaults.standard
        defaults.set(
            repositorySessions.map(\.info.root),
            forKey: RepositorySessionDefaults.rootsKey
        )
        if let activeRoot = activeSession?.info.root {
            defaults.set(activeRoot, forKey: RepositorySessionDefaults.activeRootKey)
        } else {
            defaults.removeObject(forKey: RepositorySessionDefaults.activeRootKey)
        }
    }

    func refreshRepositories() {
        guard !isBusy, let activeSessionID else { return }
        let radarTargets = repositorySessions.compactMap {
            session -> RepositoryRadarRefreshTarget? in
            guard session.id != activeSessionID else { return nil }
            return RepositoryRadarRefreshTarget(
                sessionID: session.id,
                root: session.info.root
            )
        }
        refreshRepository()
        guard !radarTargets.isEmpty else { return }

        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let updates = radarTargets.compactMap { target -> RepositoryRadarRefreshUpdate? in
                guard let snapshot = try? self.core.snapshot(path: target.root, limit: 0) else {
                    return nil
                }
                return RepositoryRadarRefreshUpdate(
                    sessionID: target.sessionID,
                    snapshot: snapshot
                )
            }

            DispatchQueue.main.async {
                for update in updates {
                    guard let session = self.repositorySessions.first(where: {
                        $0.id == update.sessionID
                    }), session.id != self.activeSessionID else {
                        continue
                    }
                    session.snapshot = update.snapshot
                }
                self.rebuildRepositoryTabs()
            }
        }
    }

    private func refreshRepository() {
        guard let session = activeSession else { return }
        let sessionID = session.id
        let root = session.info.root
        let followsCurrentBranch = session.followsCurrentBranch
        let historyRevision = session.historyRevision
        let historyReferenceID = session.historyReferenceID
        setBusy(true, statusKey: "status.loadingRepository")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                let snapshot = try self.core.snapshot(path: root)
                let refreshedReference = historyReferenceID.flatMap { referenceID in
                    snapshot.references.first(where: { $0.fullName == referenceID })
                }
                let shouldFollowCurrentBranch = followsCurrentBranch
                    || (historyReferenceID != nil && refreshedReference == nil)
                let commits = shouldFollowCurrentBranch
                    ? snapshot.commits
                    : try self.core.commitHistory(
                        path: root,
                        revision: refreshedReference?.oid ?? historyRevision
                    )
                DispatchQueue.main.async {
                    guard let session = self.repositorySessions.first(where: {
                        $0.id == sessionID
                    }) else {
                        self.setBusy(false)
                        return
                    }
                    self.detailLoader.invalidate()
                    if shouldFollowCurrentBranch {
                        session.followCurrent(snapshot: snapshot)
                    } else {
                        session.snapshot = snapshot
                        session.commits = commits
                    }
                    self.renderActiveSession()
                    self.setBusy(false)
                }
            } catch {
                DispatchQueue.main.async {
                    self.setBusy(false)
                    self.present(error: error)
                }
            }
        }
    }

    private func renderActiveSession() {
        detailLoader.cancel()
        detailSelectionKey = nil
        saveRenderedSidebarState()
        guard let session = activeSession else {
            visibleCommits = []
            sidebarRoots = []
            searchIndex = [:]
            renderedSessionID = nil
            searchField.stringValue = ""
            commitTable.reloadData()
            sidebarOutline.reloadData()
            hideSearchResults()
            showInspectorEmptyState()
            statusLabel.stringValue = localizer.text("status.ready")
            updateControlState()
            return
        }

        searchField.stringValue = session.filterQuery
        applyFilter(session.filterQuery)
        rebuildSidebar()
        updateRepositoryStatus()
        if !session.filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            updateFilteredStatus()
        }
        updateControlState()

        if let selectedOid = session.selectedOid,
           let index = visibleCommits.firstIndex(where: { $0.oid == selectedOid }) {
            commitTable.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            loadSelectedCommit()
        } else if !visibleCommits.isEmpty {
            commitTable.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            loadSelectedCommit()
        } else {
            session.selectedOid = nil
            showInspectorEmptyState()
        }
    }

    private func updateRepositoryStatus() {
        guard let session = activeSession else { return }
        let snapshot = session.snapshot
        if session.commits.isEmpty {
            statusLabel.stringValue = localizer.text("status.emptyRepository")
            return
        }
        let sync: String
        if session.followsCurrentBranch {
            sync = localizer.text(
                "status.repositoryLoaded",
                arguments: [
                    "branch": session.historyLabel,
                    "count": String(session.commits.count),
                    "ahead": String(snapshot.ahead),
                    "behind": String(snapshot.behind)
                ]
            )
        } else {
            sync = localizer.text(
                "status.branchPreview",
                arguments: [
                    "branch": session.historyLabel,
                    "count": String(session.commits.count),
                    "current": snapshot.currentBranch ?? "HEAD"
                ]
            )
        }
        let cleanliness = localizer.text(
            snapshot.isClean ? "status.repositoryClean" : "status.repositoryDirty"
        )
        statusLabel.stringValue = "\(sync) · \(cleanliness)"
    }

    private func setBusy(_ busy: Bool, statusKey: String? = nil, arguments: [String: String] = [:]) {
        isBusy = busy
        if busy {
            progressIndicator.startAnimation(nil)
        } else {
            progressIndicator.stopAnimation(nil)
            DispatchQueue.main.async { [weak self] in self?.drainPendingOpens() }
        }
        if let statusKey {
            statusLabel.stringValue = localizer.text(statusKey, arguments: arguments)
        }
        updateControlState()
    }

    private func updateControlState() {
        let hasRepository = repositoryInfo != nil
        updateFetchControlPresentation()
        addRepositoryTabButton.isEnabled = !isBusy
        openButton.isEnabled = !isBusy
        fetchControl.isEnabled = hasRepository && !isBusy
        pushButton.isEnabled = hasRepository && !isBusy
        newBranchButton.isEnabled = hasRepository && !isBusy
        newWorktreeButton.isEnabled = hasRepository && !isBusy
        languageButton.isEnabled = !isBusy
        settingsButton.isEnabled = !isBusy
        searchField.isEnabled = hasRepository && !isBusy
        sidebarOutline.isEnabled = hasRepository && !isBusy
        commitTable.isEnabled = hasRepository && !isBusy
        rebuildRepositoryTabs()
        if hasRepository && !isBusy {
            updateSearchResults(for: searchField.stringValue)
        } else {
            hideSearchResults()
        }
    }

    @objc private func searchChanged(_ sender: NSSearchField) {
        activeSession?.filterQuery = sender.stringValue
        activeSession?.authorFilter = nil
        applyFilter(sender.stringValue)
        if sender.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            updateRepositoryStatus()
        } else {
            updateFilteredStatus()
        }
        updateSearchResults(for: sender.stringValue)
    }

    private func applyFilter(_ query: String) {
        let normalized = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let author = activeSession?.authorFilter {
            visibleCommits = allCommits.filter { $0.author == author }
        } else if normalized.isEmpty {
            visibleCommits = allCommits
        } else {
            visibleCommits = allCommits.filter { commit in
                [commit.summary, commit.author, commit.oid, commit.shortOid, commit.decorations]
                    .contains { $0.lowercased().contains(normalized) }
            }
        }
        commitTable.reloadData()
    }

    private func updateFilteredStatus() {
        statusLabel.stringValue = localizer.text(
            "status.filteredCount",
            arguments: [
                "visible": String(visibleCommits.count),
                "total": String(allCommits.count)
            ]
        )
    }

    @objc private func toggleLanguage(_ sender: Any?) {
        localizer.toggleLanguage()
        applyLocalization()
        onLanguageChanged?()
    }

    @objc func showSettings(_ sender: Any?) {
        guard !isBusy else { return }
        let sessionID = activeSessionID
        let root = repositoryInfo?.root
        setBusy(true, statusKey: "status.loadingGitIdentity")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                let global = try self.core.gitIdentity(scope: .global, path: nil)
                let repository = try root.map { try self.core.gitIdentity(scope: .repository, path: $0) }
                DispatchQueue.main.async {
                    self.setBusy(false)
                    self.restoreStatus()
                    let session = self.repositorySessions.first { $0.id == sessionID }
                    let fetchView = session.map { session in
                        let configuration = self.scheduledFetchConfiguration(for: session.info.root)
                        return ScheduledFetchSettingsView(
                            localizer: self.localizer,
                            enabled: configuration.isEnabled,
                            intervalMinutes: configuration.intervalMinutes,
                            nextFetchDate: self.nextScheduledFetchDates[session.id]
                        )
                    }
                    let view = AppSettingsView(localizer: self.localizer, global: global,
                        repository: repository, repositoryTitle: session?.info.name, fetchView: fetchView)
                    self.presentSettings(view, sessionID: sessionID)
                }
            } catch {
                DispatchQueue.main.async {
                    self.setBusy(false)
                    self.restoreStatus()
                    self.present(error: error)
                }
            }
        }
    }

    private func presentSettings(_ view: AppSettingsView, sessionID: UUID?) {
        let alert = NSAlert()
        alert.messageText = localizer.text("settings.title")
        alert.addButton(withTitle: localizer.text("dialog.save"))
        alert.addButton(withTitle: localizer.text("dialog.cancel"))
        alert.accessoryView = view
        while alert.runModal() == .alertFirstButtonReturn {
            if let key = view.validationKey {
                let warning = NSAlert()
                warning.messageText = localizer.text(key)
                warning.addButton(withTitle: localizer.text("dialog.close"))
                warning.runModal()
                continue
            }
            saveSettings(view, sessionID: sessionID)
            return
        }
    }

    private func saveSettings(_ view: AppSettingsView, sessionID: UUID?) {
        let session = repositorySessions.first { $0.id == sessionID }
        let global = view.globalIdentity
        let repository = view.repositoryIdentity
        let globalChanged = view.globalIdentityChanged
        let repositoryChanged = view.repositoryIdentityChanged
        setBusy(true, statusKey: "settings.saving")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                if globalChanged {
                    _ = try self.core.setGitIdentity(scope: .global, path: nil, name: global.name, email: global.email)
                }
                if repositoryChanged, let session {
                    _ = try self.core.setGitIdentity(scope: .repository, path: session.info.root, name: repository.name, email: repository.email)
                }
                DispatchQueue.main.async {
                    AppPreferences.shared.save(fontSize: view.fontSize, authors: view.authorNames)
                    if let session, let fetch = view.fetchView {
                        let previous = self.scheduledFetchConfiguration(for: session.info.root)
                        let configuration = ScheduledFetchConfiguration(isEnabled: fetch.isEnabled,
                            intervalMinutes: fetch.intervalMinutes ?? previous.intervalMinutes)
                        if configuration.isEnabled != previous.isEnabled || configuration.intervalMinutes != previous.intervalMinutes {
                            self.saveScheduledFetchConfiguration(configuration, for: session.info.root)
                            self.resetScheduledFetchTimer(for: session)
                        }
                    }
                    self.setBusy(false)
                    self.applyTypography()
                    self.restoreStatus()
                    if globalChanged || repositoryChanged { self.refreshRepository() }
                }
            } catch {
                DispatchQueue.main.async {
                    self.setBusy(false)
                    self.restoreStatus()
                    self.present(error: error)
                    self.presentSettings(view, sessionID: sessionID)
                }
            }
        }
    }

    private func scheduledFetchConfiguration(for root: String) -> ScheduledFetchConfiguration {
        guard let stored = UserDefaults.standard.dictionary(
            forKey: ScheduledFetchDefaults.repositoriesKey
        )?[root] as? [String: Any] else {
            return ScheduledFetchConfiguration(
                isEnabled: true,
                intervalMinutes: ScheduledFetchDefaults.defaultIntervalMinutes
            )
        }
        let intervalMinutes = (stored[ScheduledFetchDefaults.intervalMinutesKey] as? NSNumber)?
            .intValue ?? ScheduledFetchDefaults.defaultIntervalMinutes
        return ScheduledFetchConfiguration(
            isEnabled: (stored[ScheduledFetchDefaults.enabledKey] as? NSNumber)?.boolValue ?? true,
            intervalMinutes: intervalMinutes > 0
                ? intervalMinutes
                : ScheduledFetchDefaults.defaultIntervalMinutes
        )
    }

    private func saveScheduledFetchConfiguration(
        _ configuration: ScheduledFetchConfiguration,
        for root: String
    ) {
        let defaults = UserDefaults.standard
        var repositories = defaults.dictionary(
            forKey: ScheduledFetchDefaults.repositoriesKey
        ) ?? [:]
        repositories[root] = [
            ScheduledFetchDefaults.enabledKey: configuration.isEnabled,
            ScheduledFetchDefaults.intervalMinutesKey: configuration.intervalMinutes
        ]
        defaults.set(repositories, forKey: ScheduledFetchDefaults.repositoriesKey)
    }

    private func resetScheduledFetchTimer(
        for session: RepositorySession,
        delay: TimeInterval? = nil
    ) {
        scheduledFetchTimers.removeValue(forKey: session.id)?.invalidate()
        nextScheduledFetchDates.removeValue(forKey: session.id)
        let configuration = scheduledFetchConfiguration(for: session.info.root)
        guard configuration.isEnabled else { return }

        let interval = delay ?? TimeInterval(configuration.intervalMinutes) * 60
        let nextDate = Date().addingTimeInterval(interval)
        let timer = Timer(
            fireAt: nextDate,
            interval: 0,
            target: self,
            selector: #selector(scheduledFetchTimerDidFire(_:)),
            userInfo: session.id.uuidString,
            repeats: false
        )
        timer.tolerance = min(5, interval * 0.05)
        scheduledFetchTimers[session.id] = timer
        nextScheduledFetchDates[session.id] = nextDate
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc private func scheduledFetchTimerDidFire(_ timer: Timer) {
        guard let rawSessionID = timer.userInfo as? String,
              let sessionID = UUID(uuidString: rawSessionID),
              timer === scheduledFetchTimers[sessionID] else {
            return
        }
        scheduledFetchTimers.removeValue(forKey: sessionID)
        nextScheduledFetchDates.removeValue(forKey: sessionID)
        guard let session = repositorySessions.first(where: { $0.id == sessionID }) else {
            return
        }
        guard !isBusy, NSApp.modalWindow == nil else {
            resetScheduledFetchTimer(for: session, delay: ScheduledFetchDefaults.retryDelay)
            return
        }
        resetScheduledFetchTimer(for: session)
        performScheduledFetch(for: session)
    }

    private func performScheduledFetch(for session: RepositorySession) {
        let target = ScheduledFetchTarget(
            sessionID: session.id,
            repositoryName: session.info.name,
            root: session.info.root,
            followsCurrentBranch: session.followsCurrentBranch,
            historyRevision: session.historyRevision
        )

        setBusy(
            true,
            statusKey: "status.scheduledFetchRunning",
            arguments: ["repository": target.repositoryName]
        )
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let update: ScheduledFetchUpdate?
            do {
                let preview = try self.core.preview(
                    path: target.root,
                    request: CommandRequest(command: "fetch")
                )
                _ = try self.core.execute(preview)
                let snapshot = try self.core.snapshot(path: target.root)
                let commits = target.followsCurrentBranch
                    ? snapshot.commits
                    : try self.core.commitHistory(
                        path: target.root,
                        revision: target.historyRevision
                    )
                update = ScheduledFetchUpdate(
                    sessionID: target.sessionID,
                    snapshot: snapshot,
                    commits: commits
                )
            } catch {
                update = nil
            }

            DispatchQueue.main.async {
                if let update,
                   let session = self.repositorySessions.first(where: {
                        $0.id == update.sessionID
                   }) {
                    self.detailLoader.invalidate()
                    if session.followsCurrentBranch {
                        session.followCurrent(snapshot: update.snapshot)
                    } else {
                        session.snapshot = update.snapshot
                        session.commits = update.commits
                    }
                }
                self.renderActiveSession()
                self.setBusy(false)
                if update == nil {
                    self.statusLabel.stringValue = self.localizer.text(
                        "status.scheduledFetchFailed",
                        arguments: ["repository": target.repositoryName]
                    )
                } else {
                    self.statusLabel.stringValue = self.localizer.text(
                        "status.scheduledFetchComplete",
                        arguments: ["repository": target.repositoryName]
                    )
                }
            }
        }
    }

    private func restoreStatus() {
        guard let session = activeSession else {
            statusLabel.stringValue = localizer.text("status.ready")
            return
        }
        if session.filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            updateRepositoryStatus()
        } else {
            updateFilteredStatus()
        }
    }

    private func fetchRebasesUpstream(for root: String) -> Bool {
        let repositories = UserDefaults.standard.dictionary(
            forKey: FetchButtonDefaults.repositoriesKey
        ) ?? [:]
        return (repositories[root] as? NSNumber)?.boolValue ?? false
    }

    private func saveFetchRebasesUpstream(_ enabled: Bool, for root: String) {
        var repositories = UserDefaults.standard.dictionary(
            forKey: FetchButtonDefaults.repositoriesKey
        ) ?? [:]
        repositories[root] = enabled
        UserDefaults.standard.set(repositories, forKey: FetchButtonDefaults.repositoriesKey)
    }

    @objc private func fetchControlActivated(_ sender: NSSegmentedControl) {
        switch sender.selectedSegment {
        case 0:
            fetch(sender)
        case 1:
            showFetchBehaviorMenu(relativeTo: sender)
        default:
            break
        }
    }

    private func showFetchBehaviorMenu(relativeTo control: NSView) {
        guard let repositoryInfo else { return }

        let rebaseUpstream = fetchRebasesUpstream(for: repositoryInfo.root)
        let menu = NSMenu()
        menu.autoenablesItems = false
        let fetchOnlyItem = NSMenuItem(
            title: localizer.text("fetchBehavior.fetchOnly"),
            action: #selector(selectFetchBehavior(_:)),
            keyEquivalent: ""
        )
        fetchOnlyItem.target = self
        fetchOnlyItem.tag = 0
        fetchOnlyItem.state = rebaseUpstream ? .off : .on
        menu.addItem(fetchOnlyItem)

        let fetchRebaseItem = NSMenuItem(
            title: localizer.text("fetchBehavior.fetchRebase"),
            action: #selector(selectFetchBehavior(_:)),
            keyEquivalent: ""
        )
        fetchRebaseItem.target = self
        fetchRebaseItem.tag = 1
        fetchRebaseItem.state = rebaseUpstream ? .on : .off
        menu.addItem(fetchRebaseItem)
        menu.popUp(
            positioning: nil,
            at: NSPoint(x: control.bounds.minX, y: control.bounds.minY),
            in: control
        )
    }

    @objc private func selectFetchBehavior(_ sender: NSMenuItem) {
        guard let repositoryInfo else { return }
        let rebaseUpstream = sender.tag == 1
        saveFetchRebasesUpstream(rebaseUpstream, for: repositoryInfo.root)
        updateFetchControlPresentation()
        statusLabel.stringValue = localizer.text(
            "status.fetchBehaviorSaved",
            arguments: [
                "repository": repositoryInfo.name,
                "mode": localizer.text(
                    rebaseUpstream
                        ? "fetchBehavior.fetchRebase"
                        : "fetchBehavior.fetchOnly"
                )
            ]
        )
    }

    @objc private func fetch(_ sender: Any?) {
        guard let repositoryInfo else { return }
        run(
            request: CommandRequest(
                command: fetchRebasesUpstream(for: repositoryInfo.root)
                    ? "fetchRebaseUpstream"
                    : "fetch"
            )
        )
    }

    @objc private func push(_ sender: Any?) {
        run(request: CommandRequest(command: "push"))
    }

    @objc private func newBranch(_ sender: Any?) {
        guard let session = activeSession else { return }
        guard let name = Prompt.single(
            localizer: localizer,
            titleKey: "dialog.branch.title",
            labelKey: "dialog.branch.name"
        ) else { return }
        var request = CommandRequest(command: "createBranch")
        request.name = name
        request.startPoint = "HEAD"
        run(request: request, session: session)
    }

    @objc private func newWorktree(_ sender: Any?) {
        guard let session = activeSession else { return }
        let defaultBranch = "worktree/new"
        let defaultPath = defaultWorktreePath(name: "new")
        guard let (branch, path) = Prompt.pair(
            localizer: localizer,
            titleKey: "dialog.worktree.title",
            firstLabelKey: "dialog.worktree.branch",
            firstDefault: defaultBranch,
            secondLabelKey: "dialog.worktree.path",
            secondDefault: defaultPath
        ) else { return }
        var request = CommandRequest(command: "createWorktree")
        request.name = branch
        request.path = path
        request.startPoint = "HEAD"
        request.createBranch = true
        run(request: request, session: session)
    }

    private func defaultWorktreePath(name: String) -> String {
        let repositoryName = repositoryInfo?.name ?? "repository"
        let safeName = name.replacingOccurrences(of: "/", with: "-")
        let documents = FileManager.default.urls(
            for: .documentDirectory,
            in: .userDomainMask
        ).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return documents
            .appendingPathComponent("Worktrees")
            .appendingPathComponent("\(repositoryName)-\(safeName)")
            .path
    }

    private var profileRows: [Int] = []
    private var profileSelecting = false
    private var profileSample = 0

    func profileCommitDetails(path: String, count: Int, requireSample: Bool) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                let info = try self.core.discover(path: path)
                let snapshot = try self.core.snapshot(path: info.root)
                DispatchQueue.main.async {
                    let session = RepositorySession(info: info, snapshot: snapshot)
                    self.repositorySessions = [session]
                    self.activeSessionID = session.id
                    self.profileSelecting = true
                    self.applyFilter("")
                    self.profileSelecting = false
                    let rows = Array(0..<min(count, self.visibleCommits.count))
                    if requireSample && rows.isEmpty { exit(1) }
                    self.profileRows = requireSample ? rows : rows + rows
                    self.advanceDetailProfile()
                }
            } catch {
                fputs("Detail profile could not load repository.\n", stderr)
                exit(1)
            }
        }
    }

    private func advanceDetailProfile() {
        guard !profileRows.isEmpty else { exit(0) }
        let row = profileRows.removeFirst()
        profileSample += 1
        profileSelecting = true
        commitTable.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        profileSelecting = false
        detailSelectionKey = nil
        loadSelectedCommit()
    }

    private func finishDetailProfile(_ values: [String: Double], files: Int) {
        guard profileSample > 0 else { return }
        let stages = values.keys.sorted().map {
            "\($0)=\(String(format: "%.2f", values[$0]!))ms"
        }.joined(separator: " ")
        print("detail sample=\(profileSample) files=\(files) \(stages)")
        fflush(stdout)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            self.advanceDetailProfile()
        }
    }

    private func loadSelectedCommit() {
        guard !profileSelecting else { return }
        let row = commitTable.selectedRow
        guard row >= 0, row < visibleCommits.count, let session = activeSession else { return }
        let commit = visibleCommits[row]
        let key = "\(session.id):\(commit.oid)"
        guard detailSelectionKey != key else { return }
        detailSelectionKey = key
        selectedOid = commit.oid
        let started = ProcessInfo.processInfo.systemUptime
        showInspectorLoading(commit: commit)
        let loadingDone = ProcessInfo.processInfo.systemUptime
        var measurements = ["loading": (loadingDone - started) * 1000]
        detailLoader.load(path: session.info.root, oid: commit.oid) { [weak self] result, timing in
            guard let self, self.detailSelectionKey == key else { return }
            let renderStarted = ProcessInfo.processInfo.systemUptime
            switch result {
            case let .success(metadata):
                self.renderInspectorMetadata(metadata)
                let finished = ProcessInfo.processInfo.systemUptime
                measurements["metadataQueue"] = timing.queue
                measurements["metadataRead"] = timing.read
                measurements["metadataMainWait"] = timing.mainWait
                measurements["metadataRender"] = (finished - renderStarted) * 1000
                measurements["informationReady"] = (finished - started) * 1000
            case let .failure(error):
                self.detailSelectionKey = nil
                self.showInspectorText(title: commit.summary, text: self.errorText(error))
                if self.profileSample > 0 {
                    fputs("Detail profile failed during metadata read.\n", stderr)
                    exit(1)
                }
            }
        } changes: { [weak self] result, timing in
            guard let self, self.detailSelectionKey == key else { return }
            let renderStarted = ProcessInfo.processInfo.systemUptime
            switch result {
            case let .success(changes):
                self.displayedCommitChanges = changes
            case let .failure(error):
                self.displayedCommitChangesError = error
            }
            self.renderInspectorChanges()
            let finished = ProcessInfo.processInfo.systemUptime
            measurements["changesQueue"] = timing.queue
            measurements["changesRead"] = timing.read
            measurements["changesMainWait"] = timing.mainWait
            measurements["changesRender"] = (finished - renderStarted) * 1000
            measurements["total"] = (finished - started) * 1000
            if case .failure = result, self.profileSample > 0 {
                fputs("Detail profile failed during changed-file read.\n", stderr)
                exit(1)
            }
            self.finishDetailProfile(measurements, files: self.displayedCommitChanges?.files.count ?? 0)
        }
    }

    private func rebuildSidebar() {
        saveRenderedSidebarState()
        guard let snapshot, let sessionID = activeSessionID else {
            sidebarRoots = []
            searchIndex = [:]
            renderedSessionID = nil
            sidebarOutline.reloadData()
            return
        }

        let local = makeBranchNodes(
            references: snapshot.references.filter { $0.kind == "local" },
            namespace: "local",
            refPrefix: "refs/heads/"
        )
        let remote = makeBranchNodes(
            references: snapshot.references.filter { $0.kind == "remote" },
            namespace: "remote",
            refPrefix: "refs/remotes/",
            favoriteIDs: remoteBranchFavoriteIDs()
        )
        let tags = snapshot.references
            .filter { $0.kind == "tag" }
            .map { reference in
                SidebarNode(
                    id: reference.fullName,
                    title: reference.name,
                    kind: .tag,
                    reference: reference
                )
            }
        let worktrees = snapshot.worktrees.map { worktree in
            let name = worktree.branch ?? URL(fileURLWithPath: worktree.path).lastPathComponent
            return SidebarNode(
                id: worktree.path,
                title: worktree.isCurrent ? "✓ \(name)" : name,
                kind: .worktree,
                worktree: worktree
            )
        }

        sidebarRoots = [
            SidebarNode(
                id: "local",
                title: localizer.text("sidebar.localBranches"),
                kind: .group,
                children: local
            ),
            SidebarNode(
                id: "remote",
                title: localizer.text("sidebar.remoteBranches"),
                kind: .group,
                children: remote
            ),
            SidebarNode(
                id: "tags",
                title: localizer.text("sidebar.tags"),
                kind: .group,
                children: tags
            ),
            SidebarNode(
                id: "worktrees",
                title: localizer.text("sidebar.worktrees"),
                kind: .group,
                children: worktrees
            )
        ]
        rebuildSearchIndex()
        sidebarOutline.reloadData()
        if let state = sidebarViewStates[sessionID] {
            restoreSidebarExpansion(nodeIDs: state.expandedNodeIDs)
        } else {
            sidebarRoots.forEach { sidebarOutline.expandItem($0) }
            sidebarRoots
                .first(where: { $0.id == "remote" })?
                .children
                .filter { $0.kind == .folder }
                .forEach { sidebarOutline.expandItem($0) }
        }
        if let historyReferenceID = activeSession?.historyReferenceID,
           let historyNode = sidebarNode(withID: historyReferenceID, in: sidebarRoots) {
            let row = sidebarOutline.row(forItem: historyNode)
            if row >= 0 {
                sidebarOutline.selectRowIndexes(
                    IndexSet(integer: row),
                    byExtendingSelection: false
                )
            }
        }
        restoreSidebarScrollPosition(
            state: sidebarViewStates[sessionID],
            sessionID: sessionID
        )
        renderedSessionID = sessionID
    }

    private func makeBranchNodes(
        references: [ReferenceSummary],
        namespace: String,
        refPrefix: String,
        favoriteIDs: Set<String> = []
    ) -> [SidebarNode] {
        let container = SidebarNode(
            id: "\(namespace)-tree",
            title: "",
            kind: .folder
        )
        for reference in references {
            let hierarchicalName = reference.fullName.hasPrefix(refPrefix)
                ? String(reference.fullName.dropFirst(refPrefix.count))
                : reference.name
            let components = hierarchicalName.split(separator: "/").map(String.init)
            guard let leafTitle = components.last else { continue }
            var parent = container
            var prefix: [String] = []
            for component in components.dropLast() {
                prefix.append(component)
                let folderID = "\(namespace)-folder:\(prefix.joined(separator: "/"))"
                if let existing = parent.children.first(where: { $0.id == folderID }) {
                    parent = existing
                } else {
                    let folder = SidebarNode(
                        id: folderID,
                        title: component,
                        kind: .folder
                    )
                    parent.children.append(folder)
                    parent = folder
                }
            }
            parent.children.append(
                SidebarNode(
                    id: reference.fullName,
                    title: reference.isCurrent ? "✓ \(leafTitle)" : leafTitle,
                    kind: .branch,
                    reference: reference,
                    isFavorite: favoriteIDs.contains(reference.fullName)
                )
            )
        }
        sortBranchNodes(&container.children)
        return container.children
    }

    private func sortBranchNodes(_ nodes: inout [SidebarNode]) {
        for node in nodes {
            sortBranchNodes(&node.children)
        }
        nodes.sort(by: sidebarNodeSort)
    }

    private func sidebarNodeSort(_ lhs: SidebarNode, _ rhs: SidebarNode) -> Bool {
        if lhs.isFavorite != rhs.isFavorite {
            return lhs.isFavorite
        }
        let lhsIsFolder = lhs.kind == .folder
        let rhsIsFolder = rhs.kind == .folder
        if lhsIsFolder != rhsIsFolder {
            return lhsIsFolder
        }
        return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
    }

    private func remoteBranchFavoriteIDs() -> Set<String> {
        guard let root = repositoryInfo?.root,
              let stored = UserDefaults.standard.dictionary(
                forKey: RemoteBranchFavoritesDefaults.repositoriesKey
              )?[root] as? [String] else {
            return []
        }
        return Set(stored)
    }

    private func saveRemoteBranchFavoriteIDs(_ favoriteIDs: Set<String>) {
        guard let root = repositoryInfo?.root else { return }
        let defaults = UserDefaults.standard
        var repositories = defaults.dictionary(
            forKey: RemoteBranchFavoritesDefaults.repositoriesKey
        ) ?? [:]
        if favoriteIDs.isEmpty {
            repositories.removeValue(forKey: root)
        } else {
            repositories[root] = favoriteIDs.sorted()
        }
        defaults.set(
            repositories,
            forKey: RemoteBranchFavoritesDefaults.repositoriesKey
        )
    }

    private func sidebarNode(withID id: String, in nodes: [SidebarNode]) -> SidebarNode? {
        for node in nodes {
            if node.id == id {
                return node
            }
            if let match = sidebarNode(withID: id, in: node.children) {
                return match
            }
        }
        return nil
    }

    private func flattenedSidebarNodes(_ nodes: [SidebarNode]) -> [SidebarNode] {
        nodes.flatMap { node in
            [node] + flattenedSidebarNodes(node.children)
        }
    }

    private func rebuildSearchIndex() {
        var index: [SearchResultCategory: [SearchIndexEntry]] = [:]

        func appendSidebarEntries(from nodes: [SidebarNode], ancestors: [SidebarNode]) {
            for node in nodes {
                if node.kind == .branch, let reference = node.reference {
                    let detailKey = reference.kind == "local"
                        ? "search.result.localBranch"
                        : "search.result.remoteBranch"
                    index[.branches, default: []].append(
                        SearchIndexEntry(
                            title: reference.name,
                            detail: localizer.text(detailKey),
                            values: [NormalizedSearchValue(reference.name)],
                            action: .revealSidebar(node: node, ancestors: ancestors)
                        )
                    )
                } else if node.kind == .worktree, let worktree = node.worktree {
                    let name = worktree.branch
                        ?? URL(fileURLWithPath: worktree.path).lastPathComponent
                    index[.worktrees, default: []].append(
                        SearchIndexEntry(
                            title: name,
                            detail: worktree.path,
                            values: [
                                NormalizedSearchValue(name),
                                NormalizedSearchValue(worktree.path)
                            ],
                            action: .openWorktree(
                                node: node,
                                ancestors: ancestors,
                                path: worktree.path
                            )
                        )
                    )
                }
                if !node.children.isEmpty {
                    appendSidebarEntries(
                        from: node.children,
                        ancestors: ancestors + [node]
                    )
                }
            }
        }

        appendSidebarEntries(from: sidebarRoots, ancestors: [])

        var authorCounts: [String: Int] = [:]
        for commit in allCommits {
            index[.commits, default: []].append(
                SearchIndexEntry(
                    title: commit.summary,
                    detail: "\(commit.shortOid) · \(commit.author)",
                    values: [
                        NormalizedSearchValue(commit.summary),
                        NormalizedSearchValue(commit.author),
                        NormalizedSearchValue(commit.oid),
                        NormalizedSearchValue(commit.shortOid),
                        NormalizedSearchValue(commit.decorations)
                    ],
                    action: .selectCommit(oid: commit.oid)
                )
            )
            authorCounts[commit.author, default: 0] += 1
        }

        for (author, count) in authorCounts.sorted(by: {
            $0.key.localizedStandardCompare($1.key) == .orderedAscending
        }) {
            index[.authors, default: []].append(
                SearchIndexEntry(
                    title: author,
                    detail: localizer.text(
                        "search.result.authorCount",
                        arguments: ["count": String(count)]
                    ),
                    values: [NormalizedSearchValue(author)],
                    action: .filterAuthor(author)
                )
            )
        }

        searchIndex = index
    }

    private func updateSearchResults(for query: String) {
        let normalizedQuery = query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard repositoryInfo != nil, !isBusy, !normalizedQuery.isEmpty else {
            hideSearchResults()
            return
        }
        let queryScalars = Array(normalizedQuery.unicodeScalars)
        var rows: [SearchResultRow] = []

        for category in SearchResultCategory.allCases {
            let ranked = rankedSearchEntries(
                in: category,
                query: normalizedQuery,
                queryScalars: queryScalars
            )
            guard ranked.totalCount > 0 else { continue }
            rows.append(
                .header("\(searchCategoryTitle(category)) (\(ranked.totalCount))")
            )
            rows.append(contentsOf: ranked.entries.map(SearchResultRow.item))
        }

        if rows.isEmpty {
            rows = [.empty(localizer.text("search.results.empty"))]
        }
        searchResultRows = rows
        searchResultsTable.reloadData()
        searchResultsTable.deselectAll(nil)
        searchResultsTable.scrollRowToVisible(0)
        let contentHeight = rows.reduce(CGFloat.zero) { height, row in
            switch row {
            case .header:
                height + SearchResultsLayout.headerRowHeight
            case .item, .empty:
                height + SearchResultsLayout.itemRowHeight
            }
        }
        searchResultsHeightConstraint?.constant = min(
            SearchResultsLayout.maximumPanelHeight,
            max(SearchResultsLayout.itemRowHeight, contentHeight + 2)
        )
        searchResultsPanel.isHidden = false
    }

    private func rankedSearchEntries(
        in category: SearchResultCategory,
        query: String,
        queryScalars: [Unicode.Scalar]
    ) -> (entries: [SearchIndexEntry], totalCount: Int) {
        let allowsSubsequence = category == .branches || category == .worktrees
        var ranked: [(entry: SearchIndexEntry, score: SearchMatchScore)] = []
        var totalCount = 0

        for entry in searchIndex[category] ?? [] {
            guard let score = bestSearchScore(
                for: entry,
                query: query,
                queryScalars: queryScalars,
                allowsSubsequence: allowsSubsequence
            ) else {
                continue
            }
            totalCount += 1
            let insertionIndex = ranked.firstIndex {
                score.isBetter(than: $0.score)
            } ?? ranked.endIndex
            guard insertionIndex < SearchResultsLayout.maximumItemsPerCategory else {
                continue
            }
            ranked.insert((entry, score), at: insertionIndex)
            if ranked.count > SearchResultsLayout.maximumItemsPerCategory {
                ranked.removeLast()
            }
        }
        return (ranked.map(\.entry), totalCount)
    }

    private func bestSearchScore(
        for entry: SearchIndexEntry,
        query: String,
        queryScalars: [Unicode.Scalar],
        allowsSubsequence: Bool
    ) -> SearchMatchScore? {
        var bestScore: SearchMatchScore?
        for value in entry.values {
            guard let score = searchMatchScore(
                query: query,
                queryScalars: queryScalars,
                candidate: value,
                allowsSubsequence: allowsSubsequence
            ) else {
                continue
            }
            if let currentBest = bestScore {
                if score.isBetter(than: currentBest) {
                    bestScore = score
                }
            } else {
                bestScore = score
            }
        }
        return bestScore
    }

    private func searchMatchScore(
        query: String,
        queryScalars: [Unicode.Scalar],
        candidate: NormalizedSearchValue,
        allowsSubsequence: Bool
    ) -> SearchMatchScore? {
        if candidate.text == query {
            return SearchMatchScore(
                category: 0,
                gaps: 0,
                start: 0,
                candidateLength: candidate.scalars.count
            )
        }
        if candidate.text.hasPrefix(query) {
            return SearchMatchScore(
                category: 1,
                gaps: 0,
                start: 0,
                candidateLength: candidate.scalars.count
            )
        }
        if let range = candidate.text.range(of: query) {
            return SearchMatchScore(
                category: 2,
                gaps: 0,
                start: candidate.text.distance(
                    from: candidate.text.startIndex,
                    to: range.lowerBound
                ),
                candidateLength: candidate.scalars.count
            )
        }
        guard allowsSubsequence else { return nil }

        var queryIndex = 0
        var firstMatchIndex = 0
        var previousMatchIndex = 0
        var gaps = 0
        for (candidateIndex, scalar) in candidate.scalars.enumerated() {
            guard scalar == queryScalars[queryIndex] else { continue }
            if queryIndex == 0 {
                firstMatchIndex = candidateIndex
            } else {
                gaps += candidateIndex - previousMatchIndex - 1
            }
            previousMatchIndex = candidateIndex
            queryIndex += 1
            if queryIndex == queryScalars.count {
                return SearchMatchScore(
                    category: 3,
                    gaps: gaps,
                    start: firstMatchIndex,
                    candidateLength: candidate.scalars.count
                )
            }
        }
        return nil
    }

    private func searchCategoryTitle(_ category: SearchResultCategory) -> String {
        switch category {
        case .branches:
            localizer.text("search.results.branches")
        case .worktrees:
            localizer.text("search.results.worktrees")
        case .commits:
            localizer.text("search.results.commits")
        case .authors:
            localizer.text("search.results.authors")
        }
    }

    private func hideSearchResults() {
        searchResultsPanel.isHidden = true
        searchResultRows = []
        searchResultsTable.reloadData()
    }

    private func moveSearchResultSelection(by offset: Int) {
        let selectableRows = searchResultRows.indices.filter { index in
            if case .item = searchResultRows[index] {
                return true
            }
            return false
        }
        guard !selectableRows.isEmpty else { return }
        let currentRow = searchResultsTable.selectedRow
        let targetRow: Int
        if let currentIndex = selectableRows.firstIndex(of: currentRow) {
            let targetIndex = (currentIndex + offset + selectableRows.count)
                % selectableRows.count
            targetRow = selectableRows[targetIndex]
        } else {
            targetRow = offset < 0 ? selectableRows[selectableRows.count - 1] : selectableRows[0]
        }
        searchResultsTable.selectRowIndexes(
            IndexSet(integer: targetRow),
            byExtendingSelection: false
        )
        searchResultsTable.scrollRowToVisible(targetRow)
    }

    @objc private func searchResultActivated(_ sender: NSTableView) {
        let row = sender.clickedRow >= 0 ? sender.clickedRow : sender.selectedRow
        activateSearchResult(at: row)
    }

    private func activateSearchResult(at row: Int) {
        guard searchResultRows.indices.contains(row),
              case let .item(entry) = searchResultRows[row] else {
            return
        }
        hideSearchResults()
        switch entry.action {
        case let .revealSidebar(node, ancestors):
            revealSidebar(node: node, ancestors: ancestors)
        case let .openWorktree(node, ancestors, path):
            revealSidebar(node: node, ancestors: ancestors)
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        case let .selectCommit(oid):
            selectVisibleCommit(oid: oid)
        case let .filterAuthor(author):
            filterCommits(by: author)
        }
    }

    private func revealSidebar(node: SidebarNode, ancestors: [SidebarNode]) {
        ancestors.forEach { sidebarOutline.expandItem($0) }
        sidebarOutline.layoutSubtreeIfNeeded()
        let row = sidebarOutline.row(forItem: node)
        guard row >= 0 else { return }
        sidebarOutline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        sidebarOutline.scrollRowToVisible(row)
    }

    private func selectVisibleCommit(oid: String) {
        guard let row = visibleCommits.firstIndex(where: { $0.oid == oid }) else { return }
        commitTable.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        commitTable.scrollRowToVisible(row)
        loadSelectedCommit()
    }

    private func filterCommits(by author: String) {
        searchField.stringValue = author
        searchField.currentEditor()?.string = author
        activeSession?.filterQuery = author
        activeSession?.authorFilter = author
        applyFilter(author)
        updateFilteredStatus()
        if let commit = visibleCommits.first(where: { $0.author == author }) {
            selectVisibleCommit(oid: commit.oid)
        }
    }

    private func saveRenderedSidebarState() {
        guard let renderedSessionID,
              let clipView = sidebarOutline.enclosingScrollView?.contentView else {
            return
        }
        let expandedNodeIDs = Set(
            flattenedSidebarNodes(sidebarRoots)
                .filter { !$0.children.isEmpty && sidebarOutline.isItemExpanded($0) }
                .map(\.id)
        )
        sidebarViewStates[renderedSessionID] = SidebarViewState(
            expandedNodeIDs: expandedNodeIDs,
            scrollOriginY: clipView.bounds.origin.y
        )
    }

    private func restoreSidebarExpansion(nodeIDs: Set<String>) {
        for node in flattenedSidebarNodes(sidebarRoots) where nodeIDs.contains(node.id) {
            sidebarOutline.expandItem(node)
        }
    }

    private func restoreSidebarScrollPosition(
        state: SidebarViewState?,
        sessionID: UUID
    ) {
        guard let scrollView = sidebarOutline.enclosingScrollView else { return }
        sidebarOutline.layoutSubtreeIfNeeded()
        let clipView = scrollView.contentView
        var originY = state?.scrollOriginY ?? 0
        if let anchor = pendingSidebarScrollAnchor, anchor.sessionID == sessionID {
            originY = anchor.fallbackOriginY
            if let neighborID = anchor.neighborID,
               let neighbor = sidebarNode(withID: neighborID, in: sidebarRoots) {
                let row = sidebarOutline.row(forItem: neighbor)
                if row >= 0 {
                    originY = sidebarOutline.rect(ofRow: row).minY - anchor.relativeOffset
                }
            }
            pendingSidebarScrollAnchor = nil
        }
        let maximumY = max(0, sidebarOutline.bounds.height - clipView.bounds.height)
        clipView.scroll(
            to: NSPoint(
                x: clipView.bounds.origin.x,
                y: min(max(0, originY), maximumY)
            )
        )
        scrollView.reflectScrolledClipView(clipView)
    }

    private func commitContextMenu(for row: Int) -> NSMenu? {
        guard row >= 0, row < visibleCommits.count, let session = activeSession else {
            return nil
        }
        let oids = commitTable.selectedRowIndexes.compactMap { selectedRow in
            visibleCommits.indices.contains(selectedRow) ? visibleCommits[selectedRow].oid : nil
        }
        guard !oids.isEmpty else { return nil }
        let context = CommandContext(
            kind: "commit",
            oid: oids.count == 1 ? oids[0] : nil,
            oids: oids
        )
        do {
            let commands = try core.availableCommands(path: session.info.root, context: context)
            return makeMenu(commands: commands) { descriptor in
                MenuCommandPayload(
                    sessionID: session.id,
                    descriptor: descriptor,
                    context: context,
                    oids: oids
                )
            }
        } catch {
            statusLabel.stringValue = errorText(error)
            return nil
        }
    }

    private func sidebarContextMenu(for row: Int) -> NSMenu? {
        guard row >= 0, let node = sidebarOutline.item(atRow: row) as? SidebarNode,
              let session = activeSession else {
            return nil
        }

        let context: CommandContext
        if let reference = node.reference {
            context = CommandContext(
                kind: reference.kind == "tag" ? "tag" : "branch",
                refName: reference.fullName,
                referenceKind: reference.kind,
                isCurrent: reference.isCurrent
            )
        } else if let worktree = node.worktree {
            context = CommandContext(kind: "worktree", path: worktree.path)
        } else {
            return nil
        }

        let menu: NSMenu
        do {
            let commands = try core.availableCommands(path: session.info.root, context: context)
            menu = makeMenu(commands: commands) { descriptor in
                MenuCommandPayload(
                    sessionID: session.id,
                    descriptor: descriptor,
                    context: context,
                    reference: node.reference,
                    worktree: node.worktree
                )
            }
            if let reference = node.reference, reference.kind == "remote" {
                let favoriteItem = NSMenuItem(
                    title: localizer.text(
                        node.isFavorite
                            ? "sidebar.favorite.remove"
                            : "sidebar.favorite.add"
                    ),
                    action: #selector(toggleRemoteBranchFavorite(_:)),
                    keyEquivalent: ""
                )
                favoriteItem.target = self
                favoriteItem.representedObject = reference.fullName
                favoriteItem.isEnabled = !isBusy
                favoriteItem.image = NSImage(
                    systemSymbolName: node.isFavorite ? "star.fill" : "star",
                    accessibilityDescription: nil
                )
                if !menu.items.isEmpty {
                    menu.insertItem(.separator(), at: 0)
                }
                menu.insertItem(favoriteItem, at: 0)
            }
        } catch {
            statusLabel.stringValue = errorText(error)
            menu = NSMenu()
            menu.autoenablesItems = false
        }
        if let reference = node.reference, node.kind == .branch {
            let copyItem = NSMenuItem(
                title: localizer.text("sidebar.copyBranchName"),
                action: #selector(ContextOutlineView.copy(_:)),
                keyEquivalent: "c"
            )
            copyItem.target = sidebarOutline
            copyItem.keyEquivalentModifierMask = .command
            copyItem.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
            copyItem.toolTip = localizer.text(
                "sidebar.copyBranchName.tooltip",
                arguments: ["branch": reference.name]
            )
            if !menu.items.isEmpty {
                menu.insertItem(.separator(), at: 0)
            }
            menu.insertItem(copyItem, at: 0)
        }
        return menu
    }

    private func makeMenu(
        commands: [CommandDescriptor],
        payload: (CommandDescriptor) -> MenuCommandPayload
    ) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        var previousGroup: String?

        for descriptor in commands {
            if let previousGroup, previousGroup != descriptor.group {
                menu.addItem(.separator())
            }
            previousGroup = descriptor.group

            let item = NSMenuItem(
                title: localizer.text(descriptor.titleKey),
                action: #selector(handleContextCommand(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = payload(descriptor)
            item.isEnabled = descriptor.enabled && !isBusy
            item.image = commandImage(id: descriptor.id, risk: descriptor.risk)

            let disabledReason = descriptor.disabledReasonKey.map { localizer.text($0, arguments: descriptor.disabledReasonArguments) }
            var tooltip = localizer.text(descriptor.descriptionKey)
            tooltip += "\n\(localizer.text("dialog.preview.example")): "
            tooltip += localizer.text(descriptor.exampleKey)
            if let disabledReason {
                tooltip += "\n\n\(disabledReason)"
            }
            item.toolTip = tooltip
            menu.addItem(item)

            if ["rebaseUpstream", "deleteWorktree"].contains(descriptor.id),
               !descriptor.enabled,
               let disabledReason {
                let reasonItem = NSMenuItem(
                    title: localizer.text(
                        "menu.disabledReason",
                        arguments: ["reason": disabledReason]
                    ),
                    action: nil,
                    keyEquivalent: ""
                )
                reasonItem.isEnabled = false
                reasonItem.indentationLevel = 1
                reasonItem.image = NSImage(
                    systemSymbolName: "info.circle",
                    accessibilityDescription: nil
                )
                menu.addItem(reasonItem)
            }
        }
        return menu
    }

    private func commandImage(id: String, risk: String) -> NSImage? {
        let symbol: String
        if risk == "destructive" {
            symbol = "exclamationmark.triangle.fill"
        } else {
            switch id {
            case "cherryPick": symbol = "arrow.turn.down.right"
            case "revert": symbol = "arrow.uturn.backward.circle"
            case "createBranch", "trackRemoteBranch": symbol = "point.3.connected.trianglepath.dotted"
            case "createWorktree", "createWorktreeForBranch": symbol = "square.split.2x1"
            case "switchBranch": symbol = "arrow.right.circle"
            case "setUpstream": symbol = "link"
            case "push", "forcePushWithLease": symbol = "arrow.up.circle"
            case "fetch": symbol = "arrow.down.circle"
            case "openWorktree": symbol = "folder"
            default: symbol = "info.circle"
            }
        }
        return NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
    }

    @objc private func toggleRemoteBranchFavorite(_ sender: NSMenuItem) {
        guard !isBusy,
              let referenceID = sender.representedObject as? String,
              let reference = sidebarNode(
                withID: referenceID,
                in: sidebarRoots
              )?.reference else {
            return
        }
        var favoriteIDs = remoteBranchFavoriteIDs()
        let isNowFavorite: Bool
        if favoriteIDs.remove(referenceID) != nil {
            isNowFavorite = false
        } else {
            favoriteIDs.insert(referenceID)
            isNowFavorite = true
        }
        saveRemoteBranchFavoriteIDs(favoriteIDs)
        rebuildSidebar()
        statusLabel.stringValue = localizer.text(
            isNowFavorite
                ? "status.remoteBranchFavoriteAdded"
                : "status.remoteBranchFavoriteRemoved",
            arguments: ["branch": reference.name]
        )
    }

    @objc private func handleContextCommand(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? MenuCommandPayload else { return }
        guard let session = activeSession, session.id == payload.sessionID, !isBusy else { return }
        let id = payload.descriptor.id

        if id == "openWorktree", let path = payload.worktree?.path {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
            return
        }

        guard var request = request(for: payload) else { return }
        request.createBranch = id == "createWorktree"
        run(request: request, session: session)
    }

    private func request(for payload: MenuCommandPayload) -> CommandRequest? {
        let id = payload.descriptor.id
        var request = CommandRequest(command: id)

        switch id {
        case "cherryPick", "revert", "removeLatestKeepChanges":
            request.oid = payload.oid
        case "squashSelected":
            guard payload.oids.count > 1,
                  let oldestOid = payload.oids.last,
                  let commit = allCommits.first(where: { $0.oid == oldestOid }),
                  let message = Prompt.single(
                    localizer: localizer,
                    titleKey: "dialog.squash.title",
                    labelKey: "dialog.squash.message",
                    defaultValue: commit.summary
                  ) else { return nil }
            request.oids = payload.oids
            request.message = message
        case "createBranch":
            guard let name = Prompt.single(
                localizer: localizer,
                titleKey: "dialog.branch.title",
                labelKey: "dialog.branch.name"
            ) else { return nil }
            request.name = name
            request.startPoint = payload.oid ?? "HEAD"
        case "createWorktree":
            let suffix = payload.oid.map { String($0.prefix(8)) } ?? "new"
            guard let (branch, path) = Prompt.pair(
                localizer: localizer,
                titleKey: "dialog.worktree.title",
                firstLabelKey: "dialog.worktree.branch",
                firstDefault: "worktree/\(suffix)",
                secondLabelKey: "dialog.worktree.path",
                secondDefault: defaultWorktreePath(name: suffix)
            ) else { return nil }
            request.name = branch
            request.path = path
            request.startPoint = payload.oid ?? "HEAD"
        case "createWorktreeForBranch":
            guard let branch = payload.reference?.name,
                  let path = Prompt.single(
                    localizer: localizer,
                    titleKey: "dialog.worktree.title",
                    labelKey: "dialog.worktree.path",
                    defaultValue: defaultWorktreePath(name: branch)
                  ) else { return nil }
            request.branch = branch
            request.path = path
        case "switchBranch":
            request.branch = payload.reference?.name
        case "setUpstream":
            guard let branch = payload.reference?.name,
                  let upstream = Prompt.single(
                    localizer: localizer,
                    titleKey: "dialog.upstream.title",
                    labelKey: "dialog.upstream.value",
                    defaultValue: payload.reference?.upstream ?? "origin/\(branch)"
                  ) else { return nil }
            request.branch = branch
            request.upstream = upstream
        case "trackRemoteBranch":
            guard let upstream = payload.reference?.name else { return nil }
            let defaultName = upstream.split(separator: "/", maxSplits: 1)
                .dropFirst()
                .first
                .map(String.init) ?? upstream
            guard let name = Prompt.single(
                localizer: localizer,
                titleKey: "dialog.track.title",
                labelKey: "dialog.track.localName",
                defaultValue: defaultName
            ) else { return nil }
            request.name = name
            request.upstream = upstream
        case "fetch":
            if let refName = payload.reference?.name {
                request.remote = refName.split(separator: "/", maxSplits: 1).first.map(String.init)
            }
        case "deleteWorktree":
            request.path = payload.worktree?.path
        case "deleteLocalBranch", "deleteTag", "deleteRemoteBranch":
            request.name = payload.reference?.fullName
        case "rebaseUpstream":
            request.branch = payload.reference?.fullName ?? payload.worktree?.branch
            request.path = payload.worktree?.path
        case "push", "forcePushWithLease": request.branch = payload.reference?.fullName
        default:
            return nil
        }
        return request
    }

    private func run(request: CommandRequest, session target: RepositorySession? = nil) {
        guard !isBusy, let session = target ?? activeSession, session.id == activeSessionID else { return }
        let root = session.info.root
        setBusy(
            true,
            statusKey: "status.runningCommand",
            arguments: ["command": localizer.text("command.\(request.command).title")]
        )

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                let preview = try self.core.preview(path: root, request: request)
                DispatchQueue.main.async {
                    if preview.confirmationCount > 0 && !self.confirm(preview: preview) {
                        self.setBusy(false)
                        self.updateRepositoryStatus()
                        return
                    }
                    if preview.confirmationCount > 1 && !self.confirmDeletionAgain(preview: preview) {
                        self.setBusy(false)
                        self.updateRepositoryStatus()
                        return
                    }
                    self.execute(request: request, preview: preview, session: session)
                }
            } catch {
                DispatchQueue.main.async {
                    self.setBusy(false)
                    self.present(error: error)
                }
            }
        }
    }

    private func confirm(preview: CommandPreview) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = preview.risk == "destructive" ? .critical : .warning
        alert.messageText = localizer.text(preview.titleKey, arguments: preview.arguments)

        var lines = [
            localizer.text(preview.descriptionKey, arguments: preview.arguments),
            "",
            "\(localizer.text("dialog.preview.example")): \(localizer.text(preview.exampleKey, arguments: preview.arguments))"
        ]
        if !preview.warnings.isEmpty {
            lines.append("")
            lines.append(localizer.text("dialog.preview.warning"))
            lines.append(contentsOf: preview.warnings.map {
                "• \(localizer.text($0.key, arguments: $0.arguments))"
            })
        }
        if !preview.commandLines.isEmpty {
            lines.append("")
            lines.append(localizer.text("dialog.preview.commands"))
            lines.append(contentsOf: preview.commandLines)
        }
        alert.informativeText = lines.joined(separator: "\n")
        alert.addButton(withTitle: localizer.text("dialog.run"))
        alert.addButton(withTitle: localizer.text("dialog.cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func confirmDeletionAgain(preview: CommandPreview) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = localizer.text("dialog.deleteAgain.title")
        alert.informativeText = localizer.text(
            preview.descriptionKey,
            arguments: preview.arguments
        )
        alert.addButton(withTitle: localizer.text("dialog.delete"))
        alert.addButton(withTitle: localizer.text("dialog.cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func execute(request: CommandRequest, preview: CommandPreview, session: RepositorySession) {
        captureSidebarScrollAnchor(for: request)
        setBusy(
            true,
            statusKey: "status.runningCommand",
            arguments: ["command": localizer.text(preview.titleKey)]
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                let result = try self.core.execute(preview)
                DispatchQueue.main.async {
                    self.setBusy(false)
                    guard self.activeSessionID == session.id else { return }
                    self.show(result: result)
                    if request.command == "switchBranch" {
                        session.followsCurrentBranch = true
                    } else if request.name == session.historyReferenceID {
                        session.followsCurrentBranch = true
                    }
                    self.refreshRepository()
                }
            } catch {
                DispatchQueue.main.async {
                    self.setBusy(false)
                    self.present(error: error)
                    self.refreshRepository()
                }
            }
        }
    }

    private func captureSidebarScrollAnchor(for request: CommandRequest) {
        let targetID: String?
        switch request.command {
        case "deleteWorktree":
            targetID = request.path
        case "deleteLocalBranch", "deleteTag", "deleteRemoteBranch":
            targetID = request.name
        default:
            return
        }
        guard let sessionID = activeSessionID,
              let targetID,
              let target = sidebarNode(withID: targetID, in: sidebarRoots),
              let clipView = sidebarOutline.enclosingScrollView?.contentView else {
            return
        }
        let targetRow = sidebarOutline.row(forItem: target)
        guard targetRow >= 0 else { return }
        let neighborRow: Int?
        if targetRow + 1 < sidebarOutline.numberOfRows {
            neighborRow = targetRow + 1
        } else if targetRow > 0 {
            neighborRow = targetRow - 1
        } else {
            neighborRow = nil
        }
        let neighbor = neighborRow.flatMap {
            sidebarOutline.item(atRow: $0) as? SidebarNode
        }
        let relativeOffset = neighborRow.map {
            sidebarOutline.rect(ofRow: $0).minY - clipView.documentVisibleRect.minY
        } ?? 0
        pendingSidebarScrollAnchor = SidebarScrollAnchor(
            sessionID: sessionID,
            neighborID: neighbor?.id,
            relativeOffset: relativeOffset,
            fallbackOriginY: clipView.bounds.origin.y
        )
    }

    private func show(result: OperationResult) {
        let summary = localizer.text(result.summaryKey, arguments: result.arguments)
        statusLabel.stringValue = summary
        var details = [summary]
        if let recoveryRef = result.recoveryRef {
            details.append("")
            details.append(
                localizer.text("dialog.recovery", arguments: ["recovery": recoveryRef])
            )
        }
        showInspectorText(
            title: localizer.text("dialog.result.title"),
            text: details.joined(separator: "\n"),
            monospaced: true
        )
    }

    private func present(error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = localizer.text("dialog.error.title")
        alert.informativeText = errorText(error)
        alert.addButton(withTitle: localizer.text("dialog.close"))
        alert.runModal()
    }

    private func errorText(_ error: Error) -> String {
        guard let failure = error as? CoreFailure else {
            return error.localizedDescription
        }
        var message = localizer.text(failure.key, arguments: failure.arguments)
        if let reason = failure.arguments["reasonKey"] {
            message += "\n" + localizer.text(reason, arguments: failure.arguments)
        }
        if let code = failure.arguments["gitExitCode"] {
            message += "\n" + localizer.text("diagnostic.gitExit", arguments: ["code": code])
        }
        if let cause = failure.arguments["gitCauseKey"] {
            message += "\n" + localizer.text(cause)
        }
        return failure.details.isEmpty ? message : "\(message)\n\n\(failure.details)"
    }

    private func previewHistory(reference: ReferenceSummary) {
        guard let session = activeSession else { return }
        let sessionID = session.id
        let root = session.info.root
        setBusy(
            true,
            statusKey: "status.loadingBranch",
            arguments: ["branch": reference.name]
        )

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                let commits = try self.core.commitHistory(
                    path: root,
                    revision: reference.fullName
                )
                DispatchQueue.main.async {
                    guard let session = self.repositorySessions.first(where: {
                        $0.id == sessionID
                    }) else {
                        self.setBusy(false)
                        return
                    }
                    session.commits = commits
                    session.historyRevision = reference.fullName
                    session.historyLabel = reference.name
                    session.historyReferenceID = reference.fullName
                    session.followsCurrentBranch = reference.kind == "local"
                        && reference.isCurrent
                    session.selectedOid = nil
                    self.renderActiveSession()
                    self.setBusy(false)
                }
            } catch {
                DispatchQueue.main.async {
                    self.setBusy(false)
                    self.present(error: error)
                }
            }
        }
    }

    @objc private func sidebarDoubleClick(_ sender: Any?) {
        guard !isBusy else { return }
        let row = sidebarOutline.clickedRow >= 0
            ? sidebarOutline.clickedRow
            : sidebarOutline.selectedRow
        guard row >= 0, let node = sidebarOutline.item(atRow: row) as? SidebarNode else { return }
        if node.kind == .folder {
            if sidebarOutline.isItemExpanded(node) {
                sidebarOutline.collapseItem(node)
            } else {
                sidebarOutline.expandItem(node)
            }
        } else if let reference = node.reference, node.kind == .branch {
            previewHistory(reference: reference)
        } else if let worktree = node.worktree {
            NSWorkspace.shared.open(URL(fileURLWithPath: worktree.path))
        }
    }
}

extension MainWindowController: NSSplitViewDelegate {
    func splitView(
        _ splitView: NSSplitView,
        resizeSubviewsWithOldSize _: NSSize
    ) {
        guard splitView.isVertical,
              splitView.arrangedSubviews.count == 3 else {
            splitView.adjustSubviews()
            return
        }

        let minimumWidths = [
            MainSplitLayout.minimumSidebarWidth,
            MainSplitLayout.minimumCommitListWidth,
            MainSplitLayout.minimumInspectorWidth
        ]
        let dividerWidth = splitView.dividerThickness
        let availableWidth = splitView.bounds.width - dividerWidth * 2
        guard availableWidth >= minimumWidths.reduce(0, +) else {
            splitView.adjustSubviews()
            return
        }

        var widths = zip(splitView.arrangedSubviews, minimumWidths).map { view, minimumWidth in
            max(view.frame.width, minimumWidth)
        }
        let currentWidth = widths.reduce(0, +)
        if currentWidth > availableWidth {
            let minimumWidth = minimumWidths.reduce(0, +)
            let currentExcess = currentWidth - minimumWidth
            let retainedExcessFraction = (availableWidth - minimumWidth) / currentExcess
            for index in widths.indices {
                widths[index] = minimumWidths[index]
                    + (widths[index] - minimumWidths[index]) * retainedExcessFraction
            }
        } else if currentWidth < availableWidth {
            let growthFactor = availableWidth / currentWidth
            widths = widths.map { $0 * growthFactor }
        }

        var originX = splitView.bounds.minX
        for (index, view) in splitView.arrangedSubviews.enumerated() {
            let width = index == splitView.arrangedSubviews.count - 1
                ? splitView.bounds.maxX - originX
                : widths[index]
            view.frame = NSRect(
                x: originX,
                y: splitView.bounds.minY,
                width: width,
                height: splitView.bounds.height
            )
            originX += width + dividerWidth
        }
    }

    func splitView(
        _ splitView: NSSplitView,
        effectiveRect proposedEffectiveRect: NSRect,
        forDrawnRect drawnRect: NSRect,
        ofDividerAt dividerIndex: Int
    ) -> NSRect {
        guard splitView.isVertical else { return proposedEffectiveRect }
        return proposedEffectiveRect
            .insetBy(dx: -4, dy: 0)
            .intersection(splitView.bounds)
    }

    func splitView(
        _ splitView: NSSplitView,
        constrainSplitPosition proposedPosition: CGFloat,
        ofSubviewAt dividerIndex: Int
    ) -> CGFloat {
        guard splitView.arrangedSubviews.count == 3 else { return proposedPosition }

        let centerPane = splitView.arrangedSubviews[1]
        switch dividerIndex {
        case 0:
            return min(
                max(proposedPosition, MainSplitLayout.minimumSidebarWidth),
                centerPane.frame.maxX
                    - splitView.dividerThickness
                    - MainSplitLayout.minimumCommitListWidth
            )
        case 1:
            return min(
                max(
                    proposedPosition,
                    centerPane.frame.minX + MainSplitLayout.minimumCommitListWidth
                ),
                splitView.bounds.maxX
                    - splitView.dividerThickness
                    - MainSplitLayout.minimumInspectorWidth
            )
        default:
            return proposedPosition
        }
    }

    func splitViewDidResizeSubviews(_ notification: Notification) {
        inspectorLayoutUpdateGeneration += 1
        let updateGeneration = inspectorLayoutUpdateGeneration
        guard let splitView = notification.object as? NSSplitView,
              splitView.arrangedSubviews.count == 3 else { return }
        let usesCompactLayout = splitView.arrangedSubviews[2].bounds.width < 380
        guard usesCompactLayout != inspectorUsesCompactLayout else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self, weak splitView] in
            guard let self,
                  let splitView,
                  updateGeneration == self.inspectorLayoutUpdateGeneration,
                  let detail = self.displayedCommitMetadata else {
                return
            }
            let usesCompactLayout = splitView.arrangedSubviews[2].bounds.width < 380
            guard usesCompactLayout != self.inspectorUsesCompactLayout else { return }
            self.renderInspectorMetadata(detail)
        }
    }
}

extension MainWindowController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        tableView === searchResultsTable ? searchResultRows.count : visibleCommits.count
    }

    func tableView(
        _ tableView: NSTableView,
        rowViewForRow row: Int
    ) -> NSTableRowView? {
        guard tableView === commitTable,
              row >= 0,
              row < visibleCommits.count else {
            return nil
        }
        let commit = visibleCommits[row]
        let rowView = CommitTableRowView()
        rowView.selectionHighlightStyle = .regular
        switch commit.upstreamStatus {
        case .ahead:
            rowView.tintColor = NSColor.systemGreen.withAlphaComponent(0.14)
        case .behind:
            rowView.tintColor = NSColor.systemBlue.withAlphaComponent(0.14)
        case .shared:
            rowView.tintColor = nil
        }
        rowView.setAccessibilityLabel(commit.summary)
        if let description = upstreamStatusDescription(for: commit) {
            rowView.setAccessibilityHelp(description)
        }
        return rowView
    }

    func tableView(
        _ tableView: NSTableView,
        viewFor tableColumn: NSTableColumn?,
        row: Int
    ) -> NSView? {
        if tableView === searchResultsTable {
            return searchResultView(for: row)
        }
        guard tableView === commitTable,
              row >= 0,
              row < visibleCommits.count,
              let tableColumn else {
            return nil
        }
        let commit = visibleCommits[row]
        let identifier = tableColumn.identifier
        let cell: NSTableCellView
        if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView()
            cell.identifier = identifier
            let field = NSTextField(labelWithString: "")
            field.lineBreakMode = .byTruncatingTail
            field.translatesAutoresizingMaskIntoConstraints = false
            cell.textField = field
            cell.addSubview(field)
            NSLayoutConstraint.activate([
                field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 7),
                field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -5),
                field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
        }

        let value: String
        switch identifier.rawValue {
        case "summary":
            value = commit.isHead ? "● \(commit.summary)" : commit.summary
            cell.textField?.font = AppTypography.font(.body, weight: commit.isHead ? .semibold : .regular)
        case "author":
            value = commit.author
            cell.textField?.font = AppTypography.font(
                .body,
                weight: (commit.isCurrentUserAuthor || AppPreferences.shared.highlightedAuthors.contains(commit.author)) ? .bold : .regular
            )
        case "date":
            value = formattedCommitListDate(commit.committerDate)
            cell.textField?.font = AppTypography.font()
        case "hash":
            value = commit.shortOid
            cell.textField?.font = AppTypography.font(.body, weight: .regular, monospaced: true)
        case "refs":
            value = commit.decorations
            cell.textField?.font = AppTypography.font()
        default:
            value = ""
        }
        cell.textField?.stringValue = value
        cell.toolTip = [
            identifier.rawValue == "date" ? fullCommitDate(commit.committerDate) : "",
            commit.summary,
            commit.decorations,
            upstreamStatusDescription(for: commit) ?? ""
        ]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        cell.textField?.setAccessibilityLabel(value)
        cell.textField?.setAccessibilityHelp(
            identifier.rawValue == "date" ? fullCommitDate(commit.committerDate) : nil
        )
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard let tableView = notification.object as? NSTableView,
              tableView === commitTable else {
            return
        }
        loadSelectedCommit()
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard tableView === searchResultsTable,
              searchResultRows.indices.contains(row) else {
            return tableView.rowHeight
        }
        if case .header = searchResultRows[row] {
            return SearchResultsLayout.headerRowHeight
        }
        return SearchResultsLayout.itemRowHeight
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        guard tableView === searchResultsTable,
              searchResultRows.indices.contains(row) else {
            return true
        }
        if case .item = searchResultRows[row] {
            return true
        }
        return false
    }

    private func searchResultView(for row: Int) -> NSView? {
        guard searchResultRows.indices.contains(row) else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("SearchResultCell")
        let cell: SearchResultCellView
        if let reused = searchResultsTable.makeView(
            withIdentifier: identifier,
            owner: self
        ) as? SearchResultCellView {
            cell = reused
        } else {
            cell = SearchResultCellView(frame: .zero)
            cell.identifier = identifier
        }

        switch searchResultRows[row] {
        case let .header(title):
            cell.titleLabel.stringValue = title
            cell.titleLabel.font = AppTypography.font(.body, weight: .bold)
            cell.titleLabel.textColor = .labelColor
            cell.detailLabel.isHidden = true
            cell.separator.isHidden = row == 0
            cell.toolTip = nil
            cell.setAccessibilityLabel(title)
            cell.setAccessibilityHelp(nil)
        case let .item(entry):
            cell.titleLabel.stringValue = entry.title
            cell.titleLabel.font = AppTypography.font(.body, weight: .medium)
            cell.titleLabel.textColor = .labelColor
            cell.detailLabel.stringValue = entry.detail
            cell.detailLabel.font = AppTypography.font(.secondary)
            cell.detailLabel.isHidden = false
            cell.separator.isHidden = true
            cell.toolTip = [entry.title, entry.detail]
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            cell.setAccessibilityLabel(entry.title)
            cell.setAccessibilityHelp(entry.detail)
        case let .empty(title):
            cell.titleLabel.stringValue = title
            cell.titleLabel.font = AppTypography.font()
            cell.titleLabel.textColor = .secondaryLabelColor
            cell.detailLabel.isHidden = true
            cell.separator.isHidden = true
            cell.toolTip = nil
            cell.setAccessibilityLabel(title)
            cell.setAccessibilityHelp(nil)
        }
        return cell
    }

    private func formattedDate(_ value: String) -> String {
        guard let date = isoDateFormatter.date(from: value) else { return value }
        return displayDateFormatter.string(from: date)
    }

    private func formattedCommitListDate(_ value: String, now: Date = Date()) -> String {
        guard let date = isoDateFormatter.date(from: value) else { return value }
        let elapsed = now.timeIntervalSince(date)
        if elapsed >= 0 && elapsed < 60 {
            return localizer.text("table.date.justNow")
        }
        if elapsed >= 60 && elapsed < 3600 {
            let minutes = Int(elapsed / 60)
            return localizer.text(
                minutes == 1 ? "table.date.minuteAgo" : "table.date.minutesAgo",
                arguments: ["count": String(minutes)]
            )
        }
        let calendar = Calendar.autoupdatingCurrent
        let time = commitTimeFormatter.string(from: date)
        if calendar.isDate(date, inSameDayAs: now) {
            return localizer.text("table.date.today", arguments: ["time": time])
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return localizer.text("table.date.yesterday", arguments: ["time": time])
        }
        return calendar.component(.year, from: date) == calendar.component(.year, from: now)
            ? commitDayFormatter.string(from: date)
            : commitYearFormatter.string(from: date)
    }

    private func fullCommitDate(_ value: String) -> String {
        guard let date = isoDateFormatter.date(from: value) else { return value }
        return fullCommitDateFormatter.string(from: date)
    }

    private func upstreamStatusDescription(for commit: CommitSummary) -> String? {
        switch commit.upstreamStatus {
        case .ahead:
            localizer.text("table.commit.ahead")
        case .behind:
            localizer.text("table.commit.behind")
        case .shared:
            nil
        }
    }
}

extension MainWindowController: NSSearchFieldDelegate {
    func controlTextDidBeginEditing(_ notification: Notification) {
        guard let field = notification.object as? NSSearchField,
              field === searchField else {
            return
        }
        updateSearchResults(for: searchField.stringValue)
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSSearchField,
              field === searchField else {
            return
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let firstResponderView = self.window?.firstResponder as? NSView,
               firstResponderView === self.searchResultsPanel
                || firstResponderView.isDescendant(of: self.searchResultsPanel) {
                return
            }
            self.hideSearchResults()
        }
    }

    func control(
        _ control: NSControl,
        textView: NSTextView,
        doCommandBy commandSelector: Selector
    ) -> Bool {
        guard control === searchField else { return false }
        switch commandSelector {
        case #selector(NSResponder.moveDown(_:)):
            if searchResultsPanel.isHidden {
                updateSearchResults(for: searchField.stringValue)
            }
            guard !searchResultsPanel.isHidden else { return false }
            moveSearchResultSelection(by: 1)
            return true
        case #selector(NSResponder.moveUp(_:)):
            if searchResultsPanel.isHidden {
                updateSearchResults(for: searchField.stringValue)
            }
            guard !searchResultsPanel.isHidden else { return false }
            moveSearchResultSelection(by: -1)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            guard !searchResultsPanel.isHidden else { return false }
            let selectedRow = searchResultsTable.selectedRow
            guard selectedRow >= 0 else { return false }
            activateSearchResult(at: selectedRow)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            guard !searchResultsPanel.isHidden else { return false }
            hideSearchResults()
            return true
        default:
            return false
        }
    }
}

extension MainWindowController: NSOutlineViewDataSource, NSOutlineViewDelegate {
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if let node = item as? SidebarNode {
            return node.children.count
        }
        return sidebarRoots.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if let node = item as? SidebarNode {
            return node.children[index]
        }
        return sidebarRoots[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? SidebarNode)?.children.isEmpty == false
    }

    func outlineView(
        _ outlineView: NSOutlineView,
        viewFor tableColumn: NSTableColumn?,
        item: Any
    ) -> NSView? {
        guard let node = item as? SidebarNode else { return nil }
        let showsImage = node.kind != .group
        let identifier = NSUserInterfaceItemIdentifier(
            showsImage ? "SidebarItemCell" : "SidebarGroupCell"
        )
        let cell: NSTableCellView
        if let reused = outlineView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView()
            cell.identifier = identifier
            let field = NSTextField(labelWithString: "")
            field.maximumNumberOfLines = 1
            field.lineBreakMode = .byTruncatingMiddle
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            field.translatesAutoresizingMaskIntoConstraints = false
            cell.textField = field
            cell.addSubview(field)
            if showsImage {
                let imageView = NSImageView()
                imageView.imageScaling = .scaleProportionallyDown
                imageView.translatesAutoresizingMaskIntoConstraints = false
                cell.imageView = imageView
                cell.addSubview(imageView)
                NSLayoutConstraint.activate([
                    imageView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 3),
                    imageView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                    imageView.widthAnchor.constraint(equalToConstant: 15),
                    imageView.heightAnchor.constraint(equalToConstant: 15),
                    field.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 5),
                    field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -5),
                    field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
                ])
            } else {
                NSLayoutConstraint.activate([
                    field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                    field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -5),
                    field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
                ])
            }
        }
        if node.kind == .group {
            cell.textField?.stringValue = node.title
            cell.textField?.font = AppTypography.font(.body, weight: .semibold)
            cell.textField?.textColor = .secondaryLabelColor
        } else {
            cell.imageView?.image = sidebarImage(for: node)
            cell.imageView?.contentTintColor = node.isFavorite
                ? .systemYellow
                : .secondaryLabelColor
            cell.textField?.attributedStringValue = sidebarTitle(for: node)
        }
        cell.textField?.setAccessibilityLabel(sidebarAccessibilityLabel(for: node))
        if let reference = node.reference, node.kind == .branch {
            var lines = [reference.name, localizer.text("sidebar.branchPreview.tooltip")]
            if let upstream = reference.upstream {
                lines.append(
                    localizer.text("sidebar.upstream", arguments: ["upstream": upstream])
                )
            }
            if node.isFavorite {
                lines.append(localizer.text("sidebar.favorite.tooltip"))
            }
            appendTrackingSummary(ahead: reference.ahead, behind: reference.behind, to: &lines)
            cell.toolTip = lines.joined(separator: "\n")
        } else if let worktree = node.worktree {
            var lines = [worktree.path]
            if let upstream = worktree.upstream {
                lines.append(
                    localizer.text("sidebar.upstream", arguments: ["upstream": upstream])
                )
            }
            appendTrackingSummary(ahead: worktree.ahead, behind: worktree.behind, to: &lines)
            cell.toolTip = lines.joined(separator: "\n")
        } else {
            cell.toolTip = node.title
        }
        return cell
    }

    private func sidebarImage(for node: SidebarNode) -> NSImage? {
        if node.isFavorite {
            return NSImage(systemSymbolName: "star.fill", accessibilityDescription: nil)
        }
        let symbol: String
        switch node.kind {
        case .folder:
            symbol = "folder"
        case .branch:
            symbol = "arrow.triangle.branch"
        case .tag:
            symbol = "tag"
        case .worktree:
            symbol = "square.split.2x1"
        case .group:
            return nil
        }
        return NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
    }

    private func sidebarTitle(for node: SidebarNode) -> NSAttributedString {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byTruncatingMiddle
        let title = NSMutableAttributedString(
            string: node.title,
            attributes: [
                .font: AppTypography.font(),
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraphStyle
            ]
        )
        let tracking = sidebarTracking(for: node)
        if tracking.behind > 0 {
            title.append(
                NSAttributedString(
                    string: "  ↓ \(tracking.behind)",
                    attributes: [
                        .font: AppTypography.font(.secondary, weight: .medium),
                        .foregroundColor: NSColor.systemBlue
                    ]
                )
            )
        }
        if tracking.ahead > 0 {
            title.append(
                NSAttributedString(
                    string: "  ↑ \(tracking.ahead)",
                    attributes: [
                        .font: AppTypography.font(.secondary, weight: .medium),
                        .foregroundColor: NSColor.systemGreen
                    ]
                )
            )
        }
        return title
    }

    private func sidebarTracking(for node: SidebarNode) -> (ahead: Int, behind: Int) {
        if let reference = node.reference, reference.kind == "local" {
            return (reference.ahead, reference.behind)
        }
        if let worktree = node.worktree {
            return (worktree.ahead, worktree.behind)
        }
        return (0, 0)
    }

    private func sidebarAccessibilityLabel(for node: SidebarNode) -> String {
        let tracking = sidebarTracking(for: node)
        let fullTitle = node.reference.map { reference in
            reference.isCurrent ? "✓ \(reference.name)" : reference.name
        } ?? node.title
        var components = [fullTitle]
        if node.isFavorite {
            components.append(localizer.text("sidebar.favorite.accessibility"))
        }
        appendTrackingSummary(
            ahead: tracking.ahead,
            behind: tracking.behind,
            to: &components
        )
        return components.joined(separator: ", ")
    }

    private func appendTrackingSummary(
        ahead: Int,
        behind: Int,
        to lines: inout [String]
    ) {
        if behind > 0 {
            lines.append(
                localizer.text("sidebar.behind", arguments: ["count": String(behind)])
            )
        }
        if ahead > 0 {
            lines.append(
                localizer.text("sidebar.ahead", arguments: ["count": String(ahead)])
            )
        }
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        guard let kind = (item as? SidebarNode)?.kind else { return false }
        return kind != .group && kind != .folder
    }
}

extension MainWindowController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(increaseFontSize(_:)):
            return NSApp.modalWindow == nil && AppPreferences.shared.bodyFontSize < AppPreferences.fontRange.upperBound
        case #selector(decreaseFontSize(_:)):
            return NSApp.modalWindow == nil && AppPreferences.shared.bodyFontSize > AppPreferences.fontRange.lowerBound
        default:
            return true
        }
    }
}
