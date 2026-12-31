import AppKit

extension AudioDevice {
    func pinAction(in devices: [AudioDevice]) -> (title: String, help: String) {
        let other = devices.first { $0.id != id && $0.priority != nil && $0.isConnected }
        if priority != nil {
            if isCurrent, let other {
                return (tr("Unpin & Switch"), tr("Unpin %@ and switch to %@", name, other.name))
            }
            return (tr("Unpin"), tr("Unpin %@", name))
        }
        if devices.contains(where: { $0.priority != nil }) {
            if other == nil && !isCurrent && isConnected {
                return (tr("Use & Pin as Fallback"), tr("Use %@ now and add it as a fallback", name))
            }
            return (tr("Pin as Fallback"), tr("Add %@ as a fallback", name))
        }
        if !isCurrent && isConnected {
            return (tr("Use & Pin"), tr("Switch to %@ now and keep it active when connected", name))
        }
        return (tr("Pin"), tr("Keep using %@ when connected", name))
    }
}

extension Launcher {
    func render(selectionOnly: Bool = false, preserveScroll: Bool = false) {
        guard shown, rows.indices.contains(selected) else { return }
        let item = rows[selected]
        let calculation = rows.count == 1 && isCalculation(item)
        let split =
            (query.scope == "clipboard"
                && rows.contains { if case .clip = $0.action { true } else { false } })

        let symbol =
            switch query.scope {
            case "input": "mic"
            case "output", "audio": "speaker.wave.2"
            case "clipboard": "clipboard"
            case "processes": "stop.circle"
            case "applications": "app.dashed"
            case "dictionary", "spelling": "book"
            case "files", "reveal": "folder"
            case "timestamp": "clock"
            case "ip": "network"
            default: calculation ? "plus.forwardslash.minus" : "magnifyingglass"
            }
        let definition = query.scope == "dictionary" ? item.preview.map(DictionaryLookup.preview) : nil
        let bar = footer(item)
        let viewport = panel.layout(
            rows: rows.count, split: split, definition: definition,
            symbol: symbol, showsFooter: !bar.isEmpty, selectionOnly: selectionOnly)
        let visible = panel.capacity
        first = min(first, selected)
        first = max(first, selected + 1 - visible)
        panel.results.display(
            selectionOnly ? nil : rows, selected: selected, top: preserveScroll ? nil : first,
            calculation: calculation, hasActions: !bar.hints.isEmpty, viewport: viewport)
        var reading = ReadingPane()
        if case .clip(let entry) = item.action {
            reading.entryID = entry.id
            // The list already formatted the relative time when it built this row.
            reading.title = item.detail
            switch entry.kind {
            case .image:
                reading.imageLabel = entry.title
                reading.imageLimit = entry.imageDimensions.map { CGFloat(max($0.width, $0.height)) }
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
                    reading.title = tr("%@ · %@ Scroll", reading.title, "⌥↑↓")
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

    private func isCalculation(_ item: ResultItem) -> Bool {
        guard preferences.isCommandEnabled("="), query.scope == "all" || query.scope == "calculator"
        else { return false }
        if item.id == "answer" { return true }
        guard item.id == "note" else { return false }
        return query.scope == "calculator" || query.error != nil || query.term.hasPrefix("=")
            || query.term.hasPrefix("＝")
    }

    private var historyStatus: String {
        if rows.first?.id == "history-loading" { return tr("Clipboard") }
        guard !query.term.isEmpty else {
            return tr("Clipboard · %@", String(preferences.history?.count ?? 0))
        }
        let count = rows.lazy.filter { if case .clip = $0.action { true } else { false } }.count
        if count == 1 { return tr("1 match") }
        return tr("%@ matches", String(count) + (rows.last?.id == "more" ? "+" : ""))
    }

    func footer(_ item: ResultItem) -> Footer {
        func position(_ title: String) -> String {
            switch item.action {
            case .file, .process:
                return title + " · " + tr("%@ of %@", String(selected + 1), String(rows.count))
            default: return title
            }
        }
        var status =
            switch query.scope {
            case "clipboard": historyStatus
            case "processes": position(tr("Processes"))
            case "applications": position(tr("Running Apps"))
            case "input": tr("Audio Input")
            case "output": tr("Audio Output")
            case "dictionary":
                item.preview == nil ? tr("Dictionary") : tr("%@ · %@ Scroll", tr("Dictionary"), "↑↓")
            case "spelling": tr("Spelling")
            case "files", "reveal": position(tr("Files"))
            case "timestamp": tr("Timestamp")
            case "ip": tr("Local IPv4")
            default: isCalculation(item) ? tr("Calculator") : ""
            }
        var warning = false
        var hints = [Hint]()
        var actionsEnabled = true
        if let confirmation {
            status = tr("Confirm action")
            warning = true
            let action: String
            if case .process(_, let kill) = confirmation.item.action {
                action = kill ? tr("Kill") : confirmation.operation == .force ? tr("Force Quit") : tr("Quit")
            } else {
                action = confirmation.item.title
            }
            hints = [Hint(tr("Cancel"), "esc", .cancel), Hint(action, "↩", .run)]
        } else if isCalculation(item) {
            // A trailing operator changes availability, not the button positions.
            actionsEnabled = item.id == "answer"
            hints = [Hint(tr("Continue"), "⇥", .complete), Hint(tr("Copy"), "↩", .run)]
        } else {
            if query.scope == "all", query.term.isEmpty, !preferences.conflicts.isEmpty {
                status = tr("Shortcut unavailable")
                hints.append(Hint(tr("Shortcuts"), "⌘,", .configure))
                warning = true
            }
            switch item.action {
            case .file(_, reveal: false):
                if item.canReveal { hints.append(Hint(tr("Show in Finder"), "⌘↩", .reveal)) }
                hints.append(Hint(tr("Open"), "↩", .run))
            case .file(_, reveal: true): hints = [Hint(tr("Show in Finder"), "↩", .run)]
            case .dictionary:
                if item.preview != nil { hints.append(Hint(tr("Copy"), "⌘C", .copy)) }
                hints.append(Hint(tr("Open"), "↩", .run))
            case .copy: hints.append(Hint(tr("Copy"), "↩", .run))
            case .clip(let entry):
                hints = [
                    Hint(entry.isPinned ? tr("Unpin") : tr("Pin"), "⌘P", .pin),
                    Hint(tr("Delete"), "⌘⌫", .delete),
                    Hint(tr("Copy"), pasteTarget == nil ? "↩" : "⌘C", .copy),
                ]
                if let pasteTarget {
                    let title = pasteTarget.access == .unavailable ? tr("Allow Paste…") : tr("Paste")
                    hints.append(Hint(title, "↩", .run))
                }
            case .enableHistory: hints = [Hint(tr("Turn On"), "↩", .run)]
            case .resumeHistory: hints = [Hint(tr("Resume"), "↩", .run)]
            case .moreHistory: hints = [Hint(tr("Show More"), "↩", .run)]
            case .route(let direction, let device):
                let devices = preferences.audio.devices(direction)
                let pin = devices.first { $0.priority != nil && $0.isConnected }
                if let message = preferences.audio.errorMessage {
                    status = message
                    warning = true
                } else if !device.isConnected {
                    status = AudioRoutingError.disconnected.localizedDescription
                    warning = true
                }
                hints = [Hint(device.pinAction(in: devices).title, "⌘P", .pin)]
                if device.isConnected {
                    let promote = pin != nil && pin?.id != device.id
                    hints.append(Hint(promote ? tr("Use & Pin First") : tr("Use"), "↩", .run))
                }
            case .process(_, true):
                let kill = preferences.confirmations[.forceQuit] ? tr("Kill…") : tr("Kill")
                hints = [Hint(kill, "↩", .run)]
            case .process(_, false):
                let force = preferences.confirmations[.forceQuit] ? tr("Force Quit…") : tr("Force Quit")
                let quit = preferences.confirmations[.quit] ? tr("Quit…") : tr("Quit")
                hints = [Hint(force, "⌥↩", .force), Hint(quit, "↩", .run)]
            case .launch, .input, .settings, .website, .system, .none: break
            }
        }
        if query.scope == "clipboard", let history = preferences.history, history.canUndoDelete {
            status =
                history.deletionCount == 1 ? tr("1 deleted") : tr("%@ deleted", String(history.deletionCount))
            hints.insert(Hint(tr("Undo"), "⌘Z", .undoDelete), at: 0)
        }
        return Footer(
            status: status, warning: warning, hints: hints, actionsEnabled: actionsEnabled,
            action: { [weak self] in self?.execute($0) })
    }
}
