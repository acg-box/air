import AppKit

extension AudioDevice {
    func pinAction(in devices: [AudioDevice]) -> (title: String, help: String) {
        let other = devices.first { $0.id != id && $0.priority != nil && $0.isConnected }
        if priority != nil {
            if isCurrent, let other {
                return ("Unpin & Switch", "Unpin \(name) and switch to \(other.name)")
            }
            return ("Unpin", "Unpin \(name)")
        }
        if devices.contains(where: { $0.priority != nil }) {
            if other == nil && !isCurrent {
                return ("Use & Pin as Fallback", "Use \(name) now and add it as a fallback")
            }
            return ("Pin as Fallback", "Add \(name) as a fallback")
        }
        if !isCurrent { return ("Use & Pin", "Switch to \(name) now and keep it active when connected") }
        return ("Pin", "Keep using \(name) when connected")
    }
}

extension Launcher {
    func render(selectionOnly: Bool = false, preserveScroll: Bool = false) {
        guard shown, rows.indices.contains(selected) else { return }
        let item = rows[selected]
        let split =
            (query.scope == "clipboard"
                && rows.contains { if case .clip = $0.action { true } else { false } })

        let symbol =
            switch query.scope {
            case "input": "mic"
            case "output", "audio": "speaker.wave.2"
            case "clipboard": "clipboard"
            case "processes", "applications": "waveform.path.ecg"
            case "dictionary", "spelling": "book"
            case "files", "reveal": "folder"
            case "timestamp": "clock"
            case "ip": "network"
            case "calculator": "plus.forwardslash.minus"
            default: query.value == nil && query.error == nil ? "magnifyingglass" : "plus.forwardslash.minus"
            }
        let definition = query.scope == "dictionary" ? item.preview.map(DictionaryLookup.preview) : nil
        let bar = footer(item)
        panel.layout(
            rows: rows.count, split: split, definition: definition,
            symbol: symbol, showsFooter: !bar.isEmpty)
        let visible = panel.capacity
        first = min(first, selected)
        first = max(first, selected + 1 - visible)
        panel.results.display(
            selectionOnly ? nil : rows, selected: selected, top: preserveScroll ? nil : first)
        var reading = ReadingPane()
        if case .clip(let entry) = item.action {
            reading.entryID = entry.id
            reading.title = entry.subtitle
            switch entry.kind {
            case .image:
                reading.imageLabel = entry.title
                reading.thumbnail = preferences.history?.thumbnail(entry.id)
                reading.loadImage = { [weak self] id in
                    await self?.preferences.history?.loadImagePreview(id)
                }
            case .text:
                reading.bodyText = entry.text ?? entry.title
                reading.query = query.term
                if let text = entry.text,
                    entry.isTruncated || text.count > 480 || text.filter({ $0 == "\n" }).count > 11
                {
                    reading.title += " · ⌥↑↓ Scroll"
                }
                if entry.isTruncated {
                    reading.loadText = { [weak self] id in await self?.preferences.history?.loadFullText(id) }
                }
            case .files: reading.bodyText = entry.title
            }
        } else if let definition {
            reading.bodyText = definition
        }
        panel.describe(bar, reading)
    }

    private var historyStatus: String {
        if rows.first?.id == "history-loading" { return "Clipboard" }
        guard !query.term.isEmpty else { return "Clipboard · \(preferences.history?.count ?? 0)" }
        let count = rows.lazy.filter { if case .clip = $0.action { true } else { false } }.count
        if count == 1 { return "1 match" }
        return "\(count)\(rows.last?.id == "more" ? "+" : "") matches"
    }

    func footer(_ item: ResultItem) -> Footer {
        let count = "\(selected + 1) of \(rows.count)"
        var status =
            switch query.scope {
            case "clipboard": historyStatus
            case "processes": item.id == "note" ? "Processes" : "Processes · " + count
            case "applications": item.id == "note" ? "Running Apps" : "Running Apps · " + count
            case "input": "Audio Input"
            case "output": "Audio Output"
            case "dictionary": item.preview == nil ? "Dictionary" : "Dictionary · ↑↓ Scroll"
            case "spelling": "Spelling"
            case "files", "reveal": item.id == "note" ? "Files" : "Files · " + count
            case "calculator": "Calculator"
            case "timestamp": "Timestamp"
            case "ip": "Local IPv4"
            default:
                if item.id == "note",
                    query.error != nil || query.term.hasPrefix("=") || query.term.hasPrefix("＝")
                {
                    "Calculator"
                } else {
                    ""
                }
            }
        var warning = false
        var hints = [Hint]()
        if let confirmation {
            status = "Confirm action"
            warning = true
            let action: String
            if case .process = confirmation.item.action {
                action = confirmation.operation == .force ? "Force Quit" : "Quit"
            } else {
                action = confirmation.item.title
            }
            hints = [Hint("Cancel", "esc", .cancel), Hint(action, "↩", .run)]
        } else {
            if query.scope == "all", query.term.isEmpty, !preferences.conflicts.isEmpty {
                status = "Shortcut unavailable"
                hints.append(Hint("Shortcuts", "⌘,", .configure))
                warning = true
            }
            switch item.action {
            case .file(_, reveal: false):
                hints = [Hint("Show in Finder", "⌘↩", .reveal), Hint("Open", "↩", .run)]
            case .file(_, reveal: true): hints = [Hint("Show in Finder", "↩", .run)]
            case .dictionary:
                if item.preview != nil { hints.append(Hint("Copy", "⌘C", .copy)) }
                hints.append(Hint("Open", "↩", .run))
            case .copy:
                if item.id == "answer" {
                    status = "Calculator"
                    hints.append(Hint("Continue", "⇥", .complete))
                }
                hints.append(Hint("Copy", "↩", .run))
            case .clip(let entry):
                hints = [Hint(entry.isPinned ? "Unpin" : "Pin", "⌘P", .pin), Hint("Delete", "⌘⌫", .delete)]
                if pasteTarget != nil {
                    hints += [Hint("Copy", "⌘C", .copy), Hint("Paste", "↩", .run)]
                } else {
                    hints.append(Hint("Copy", "↩", .run))
                }
            case .enableHistory: hints = [Hint("Turn On", "↩", .run)]
            case .resumeHistory: hints = [Hint("Resume", "↩", .run)]
            case .moreHistory: hints = [Hint("Show More", "↩", .run)]
            case .route(let direction, let device):
                let devices = preferences.audio.devices(direction)
                let pin = devices.first { $0.priority != nil && $0.isConnected }
                if let message = preferences.audio.errorMessage {
                    status = message
                    warning = true
                }
                hints = [Hint(device.pinAction(in: devices).title, "⌘P", .pin)]
                if device.isConnected {
                    let promote = pin != nil && pin?.id != device.id
                    hints.append(Hint(promote ? "Use & Pin First" : "Use", "↩", .run))
                }
            case .process:
                hints = [Hint("Force Quit…", "⌥↩", .force), Hint("Quit…", "↩", .run)]
            case .launch, .input, .settings, .website, .system, .none: break
            }
        }
        if query.scope == "clipboard", let history = preferences.history, history.canUndoDelete {
            status = "\(history.deletionCount) deleted"
            hints.insert(Hint("Undo", "⌘Z", .undoDelete), at: 0)
        }
        return Footer(
            status: status, warning: warning, hints: hints, action: { [weak self] in self?.execute($0) })
    }
}
