import AppKit

@MainActor final class Launcher {
    let panel = Panel()
    let preferences: Preferences
    let catalog = AppCatalog()
    let files = FileSearch()
    let commands: Commands
    var openSettings: ((SettingsTab) -> Void)?
    var quit: () -> Void = { NSApp.terminate(nil) }
    var performSystem: (SystemAction) async throws -> Void = SystemActions.perform
    var notify: ((Feedback) -> Void)?
    var previousApp: (any PasteTarget)?
    var pasteTarget: (any PasteTarget)? { preferences.directPasteEnabled ? previousApp : nil }
    var source: String?
    var query = Query.parse("")
    var rows: [ResultItem] = []
    var selected = 0
    var first = 0
    var limit = 100
    var pending: Task<Void, Never>?
    var confirmation: (item: ResultItem, operation: Operation)?
    var shown = false
    private var refreshing = false
    private var processes: [ProcessEntry]?
    private var disabledCommands: Set<String>
    private(set) var editNumber = 0

    init(_ preferences: Preferences) {
        self.preferences = preferences
        disabledCommands = preferences.disabledCommands
        commands = Commands(preferences: preferences)
        panel.onEdit = { [weak self] text in self?.edit(text) }
        panel.onKey = { [weak self] event in self?.handle(event) ?? false }
        panel.onSettings = { [weak self] in self?.settings() }
        panel.onDismiss = { [weak self] in self?.hide() }
        panel.onAppearance = { [weak self] in
            Task { @MainActor in
                guard let self, self.shown else { return }
                self.render(preserveScroll: true)
            }
        }
        panel.results.thumbnail = { [weak preferences] id in preferences?.history?.thumbnail(id) }
        panel.results.onOpen = { [weak self] in self?.activateRow($0, operation: $1) }
        panel.results.onSelect = { [weak self] in self?.selectRow($0, afterScroll: $1) }
        catalog.onChange = { [weak self] in self?.index() }
        preferences.onUpdate = { [weak self] in self?.index() }
        preferences.onHomeChange = { [weak self] in self?.prepareHome() }
        preferences.onReset = { [weak self] in self?.index() }
        preferences.history?.onPasteFallback = { [weak self] in self?.notify?(.pasteFailure($0)) }
        preferences.history?.onChange = { [weak self] in self?.changed("clipboard") }
        preferences.history?.onThumbnails = { [weak self] in
            guard let self, self.shown, self.query.scope == "clipboard" else { return }
            self.panel.results.refreshThumbnails()
            if self.rows.indices.contains(self.selected),
                case .clip(let entry) = self.rows[self.selected].action, entry.kind == .image
            {
                self.render(selectionOnly: true, preserveScroll: true)
            }
        }
        preferences.audio.onChange = { [weak self] in self?.changed("audio") }
    }

    func refreshSources() {
        processes = nil
        panel.results.invalidateFileIcons()
        preferences.audio.refresh()
        catalog.refresh()
        edit(panel.search.stringValue)
    }

    func index() {
        commands.update(catalog.applications)
        let changed = disabledCommands != preferences.disabledCommands
        disabledCommands = preferences.disabledCommands
        guard shown else { return prepareHome() }
        if changed {
            // Drop pending provider results and confirmations from the old command set.
            if panel.isComposing { hide() } else { edit(panel.search.stringValue) }
            return
        }
        guard confirmation == nil, !panel.isComposing else { return }
        let text = panel.search.stringValue
        let updated = Query.parse(text)
        // An app discovered after the first keystroke can replace a keyword, or vice versa.
        if updated.scope != query.scope {
            edit(text)
        } else if updated.scope == "all" {
            query = updated
            setRows(commands.results(for: query), keep: selected > 0)
        }
    }

    // Native Shell mounts rows asynchronously. Prepare only empty-search suggestions
    // while the panel is offscreen, never the last query or clipboard preview.
    func prepareHome() {
        guard !shown else { return }
        query = .parse("")
        let home = commands.results(for: query)
        let warning = !preferences.conflicts.isEmpty
        panel.applyGlass(preferences.glass)
        panel.locate(preferences.position, limit: preferences.resultLimit)
        let viewport = panel.layout(
            rows: home.count, split: false, definition: nil, symbol: "magnifyingglass", showsFooter: warning)
        panel.results.display(
            home, selected: 0, top: 0, hasActions: warning, viewport: viewport, preparing: true)
    }

    func changed(_ kind: String) {
        guard shown, confirmation == nil, !refreshing else { return }
        if kind == "clipboard" && query.scope == "clipboard" {
            refreshClips(keep: true)
        } else if kind == "audio", ["audio", "input", "output"].contains(query.scope) {
            setRows(ResultItem.devices(preferences.audio, query: query), keep: true)
        }
    }

    func refreshClips(keep: Bool) {
        refreshing = true
        defer { refreshing = false }
        pending?.cancel()
        if let history = preferences.history, history.prefersBackgroundSearch {
            if !keep {
                setRows([
                    ResultItem(
                        id: "history-loading", title: tr("Searching history…"),
                        icon: .symbol("clipboard"), action: .none)
                ])
            }
            let revision = editNumber
            let term = query.term
            let count = limit
            pending = Task { [weak self] in
                let results = await history.searchAsync(term, limit: count + 1)
                guard let self, !Task.isCancelled, self.shown, self.editNumber == revision else { return }
                self.setRows(
                    ResultItem.clips(self.preferences, term: term, limit: count, entries: results), keep: keep
                )
            }
        } else {
            setRows(ResultItem.clips(preferences, term: query.term, limit: limit), keep: keep)
        }
    }

    func present(_ id: String = "search", toggle: Bool = false) {
        guard preferences.isCommandEnabled(id) else { return }
        preferences.history?.cancelPaste()
        if toggle && shown && source == id {
            hide()
            return
        }
        if !shown {
            previousApp = ApplicationPasteTarget.capture(for: preferences.pasteboard)
        }
        source = id
        shown = true
        panel.applyGlass(preferences.glass)
        // A cold catalog, process scan or large history can open on a single loading row.
        let loading =
            (id == "search" && catalog.applications.isEmpty) || id == "axe" || id == "quit"
            || (id == "clip" && preferences.history?.prefersBackgroundSearch == true)
        panel.locate(preferences.position, reserveRows: loading, limit: preferences.resultLimit)
        let trash = id == SystemAction.emptyTrash.rawValue
        let prefix = trash ? "" : preferences.keywords.prefix(for: id)
        panel.focus(prefix)
        edit(prefix, confirmingTrash: trash)
        panel.makeKeyAndOrderFront(nil)
        panel.focus(prefix)
    }

    func enter(_ text: String) {
        panel.focus(text)
        edit(text)
    }

    func settings(_ tab: SettingsTab? = nil) {
        let active = tab ?? settingsForSearch()
        if tab == .shortcuts { preferences.shortcutFilter = ShortcutFilter() }
        hide()
        openSettings?(active)
    }

    private func settingsForSearch() -> SettingsTab {
        // Tools with no settings page go straight to their shortcut.
        let tool: String
        switch query.scope {
        case "input", "output", "audio": return .audio
        case "clipboard": return .clipboard
        case "dictionary": tool = "df"
        case "spelling": tool = "sp"
        case "files": tool = "open"
        case "reveal": tool = "find"
        case "processes": tool = "axe"
        case "applications": tool = "quit"
        case "google": tool = "google"
        case "timestamp": tool = "ts"
        case "ip": tool = "ip"
        case "calculator": tool = "="
        default:
            if query.value != nil || query.error != nil {
                tool = "="
            } else if !preferences.conflicts.isEmpty {
                preferences.shortcutFilter = ShortcutFilter()
                return .shortcuts
            } else {
                return .general
            }
        }
        guard let action = preferences.actions.first(where: { $0.id == tool }) else { return .general }
        preferences.shortcutFilter = ShortcutFilter(text: action.title)
        return .shortcuts
    }

    func hide() {
        guard shown else { return }
        shown = false
        preferences.history?.discardDeletion()
        previousApp = nil
        pending?.cancel()
        pending = nil
        files.cancel()
        processes = nil
        confirmation = nil
        panel.search.currentEditor()?.undoManager?.removeAllActions()
        panel.cancelMotion()
        panel.orderOut(nil)
        panel.search.stringValue = ""
        query = Query.parse("")
        rows = []
        panel.describe(Footer(), ReadingPane())
        panel.results.display([], selected: 0, top: nil)
        // Do not resize Native Shell on the path to launching an app or pasting.
        DispatchQueue.main.async { [weak self] in self?.prepareHome() }
    }

    func edit(_ text: String, confirmingTrash: Bool = false) {
        pending?.cancel()
        files.cancel()
        preferences.history?.discardDeletion()
        editNumber &+= 1
        let revision = editNumber
        confirmation = nil
        limit = 100
        first = 0
        selected = 0
        guard shown else { return }
        query = Query.parse(text)
        let term = query.term
        if !["processes", "applications"].contains(query.scope) { processes = nil }
        if confirmingTrash { return confirmEmptyTrash() }
        switch query.scope {
        case "audio", "input", "output":
            setRows(ResultItem.devices(preferences.audio, query: query))
        case "clipboard":
            refreshing = true
            preferences.history?.poll()
            refreshing = false
            refreshClips(keep: false)
        case "processes", "applications":
            let appsOnly = query.scope == "applications"
            if let processes {
                setRows(processRows(processes, term: term, appsOnly: appsOnly))
                return
            }
            setRows([.note(tr("Reading running processes…"), symbol: "waveform.path.ecg")])
            pending = Task { [weak self] in
                let processes = await ProcessManager.list()
                guard let self, self.shown, self.editNumber == revision else { return }
                self.processes = processes
                self.setRows(self.processRows(processes, term: term, appsOnly: appsOnly))
            }
        case "dictionary", "spelling":
            lookup(term, spelling: query.scope == "spelling", revision: revision)
        case "timestamp": setRows(ResultItem.time(term))
        case "ip": setRows(ResultItem.addresses(term))
        case "files", "reveal":
            guard !term.isEmpty else {
                setRows([
                    .note(
                        tr("Find files and folders"), tr("Type a file name or a path such as ~/Downloads."),
                        symbol: "folder")
                ])
                return
            }
            setRows([.note(tr("Searching…"), symbol: "folder")])
            files.search(term) { [weak self] result in
                guard let self, self.shown, self.editNumber == revision else { return }
                switch result {
                case .failure(let error):
                    let spotlight = error == .spotlight
                    self.setRows([
                        ResultItem(
                            id: "fileRetry",
                            title: spotlight
                                ? tr("Spotlight search is unavailable") : tr("Can’t read this folder"),
                            detail: spotlight ? "" : tr("Check the path and folder permissions."),
                            badge: tr("Try Again"), key: "↩", icon: .symbol("arrow.clockwise"),
                            action: .input(text))
                    ])
                case .success(let urls):
                    self.setRows(
                        urls.map {
                            ResultItem(
                                id: $0.path, title: $0.lastPathComponent,
                                detail: ($0.deletingLastPathComponent().path as NSString)
                                    .abbreviatingWithTildeInPath,
                                icon: .file($0), action: .file($0, reveal: self.query.scope == "reveal"),
                                revealEnabled: self.preferences.isCommandEnabled("find"))
                        }, keep: self.selected > 0)
                }
            }
        case "google":
            setRows(term.isEmpty ? [.note(tr("Enter a Google search"), symbol: "globe")] : Commands.web(term))
        default: setRows(commands.results(for: query))
        }
    }

    private func processRows(_ processes: [ProcessEntry], term: String, appsOnly: Bool) -> [ResultItem] {
        ResultItem.processes(
            processes, term: term, appsOnly: appsOnly,
            processKeyword: preferences.isCommandEnabled("axe") ? preferences.keywords["axe"] : nil)
    }

    private func lookup(_ term: String, spelling: Bool, revision: Int) {
        guard DictionaryLookup.url(for: term) != nil else {
            setRows([
                .note(
                    tr("Enter a word or short phrase"),
                    spelling ? tr("Check spelling") : tr("Look up a definition"),
                    symbol: "book")
            ])
            return
        }
        let icon = Artwork.symbol("book")
        let fallback = ResultItem(
            id: "define", title: term, detail: tr("Open in Dictionary"), icon: icon, action: .dictionary(term)
        )
        setRows(spelling ? [.note(tr("Checking spelling…"), symbol: "text.badge.checkmark")] : [fallback])
        pending = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(85)) } catch { return }
            if spelling {
                let words = await DictionaryLookup.suggestions(for: term)
                guard let self, self.shown, revision == self.editNumber else { return }
                self.setRows(
                    words.isEmpty
                        ? [
                            .note(
                                tr("No spelling suggestions"),
                                tr("Check the spelling or try a different word."))
                        ]
                        : words.map {
                            ResultItem(
                                id: $0, title: $0, detail: tr("Copy spelling"), icon: icon, action: .copy($0))
                        })
            } else {
                let definition = await DictionaryLookup.definition(for: term)
                guard let self, self.shown, revision == self.editNumber else { return }
                var row = fallback
                row.preview = definition
                row.detail =
                    definition == nil
                    ? tr("No local definition. Open Dictionary to check sources.") : tr("Dictionary")
                self.setRows([row])
            }
        }
    }

    func selectRow(_ index: Int, afterScroll: Bool = false) {
        guard afterScroll || preferences.selectsOnHover, shown, confirmation == nil,
            rows.indices.contains(index),
            selected != index
        else { return }
        if case .none = rows[index].action { return }
        selected = index
        render(selectionOnly: true, preserveScroll: true)
    }

    func setRows(_ updated: [ResultItem], keep: Bool = false) {
        guard shown, confirmation == nil else { return }
        // Expanding a page replaces its sentinel with the first newly visible item.
        let prior: String?
        if keep, rows.indices.contains(selected), case .moreHistory = rows[selected].action {
            prior = nil
        } else {
            prior = keep && rows.indices.contains(selected) ? rows[selected].id : nil
        }
        rows =
            updated.isEmpty
            ? [.note(tr("No matches"), tr("Try a shorter search or a different name."))] : updated
        let match = prior.flatMap { id in rows.firstIndex { $0.id == id } }
        let preserveScroll = match == selected
        selected = match ?? (keep ? min(selected, rows.count - 1) : 0)
        if match == nil, case .route(_, let firstDevice) = rows[selected].action, !firstDevice.isConnected,
            let online = rows.firstIndex(where: {
                if case .route(_, let device) = $0.action { return device.isConnected }
                return false
            })
        {
            selected = online
        }
        first = max(0, min(first, selected, rows.count - panel.capacity))
        render(preserveScroll: preserveScroll)
    }
}
