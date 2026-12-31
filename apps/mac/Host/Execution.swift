import AppKit
import Carbon.HIToolbox

extension NSEvent {
    fileprivate var commandKey: String? {
        // An input method can supply fullwidth punctuation, marked text or no text.
        // Translate through the current layout only when the event lacks a usable key.
        for value in [characters, charactersIgnoringModifiers] {
            let key = value?.folding(options: [.widthInsensitive, .caseInsensitive], locale: nil)
            if let key, key.utf8.count == 1, let byte = key.utf8.first, (32...126).contains(byte) {
                return key
            }
        }
        return characters(byApplyingModifiers: .command)?.lowercased()
    }
}

extension Launcher {
    func handle(_ event: NSEvent) -> Bool {
        guard shown else { return false }
        panel.results.cancelHover()
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let key = Int(event.keyCode)
        if key != kVK_Tab, event.specialKey != nil || !flags.isDisjoint(with: [.command, .control]) {
            panel.search.cancelCompletionMotion()
        }
        let text =
            flags.contains(.command) ? event.commandKey : event.charactersIgnoringModifiers?.lowercased()
        if flags == .command, !event.modifierFlags.contains(.function) {
            switch text {
            case ",":
                if !event.isARepeat { settings() }
                return true
            case "w":
                if !event.isARepeat { hide() }
                return true
            case "q":
                if !event.isARepeat { quit() }
                return true
            default: break
            }
        }
        guard !panel.isComposing else { return false }
        // Let AppKit repeat its text bindings, including Option-arrow and Option-delete.
        if event.isARepeat {
            if key == kVK_Tab || key == kVK_Escape || key == kVK_Return { return true }
            if flags == .command,
                event.specialKey == nil || (key == kVK_Delete && query.scope == "clipboard")
            {
                return true
            }
        }
        if flags == [.command, .shift], text == "z" {
            undoSearch(redo: true)
            return true
        }
        if flags == .command { return handleCommand(text, key: key) }
        if flags == .option, key == kVK_Return {
            execute(.force)
            return true
        }
        if flags == .control, text == "n" || text == "p" {
            move(text == "n" ? 1 : -1)
            return true
        }
        let hasPreview =
            (query.scope == "dictionary" || query.scope == "clipboard")
            && rows.indices.contains(selected) && rows[selected].preview != nil
        if hasPreview && flags == .option && (key == kVK_UpArrow || key == kVK_DownArrow) {
            if key == kVK_UpArrow {
                panel.readingText?.scrollPageUp(nil)
            } else {
                panel.readingText?.scrollPageDown(nil)
            }
            return true
        }
        guard flags.isEmpty else { return false }
        if hasPreview && rows.count == 1 {
            switch key {
            case kVK_UpArrow:
                panel.readingText?.scrollLineUp(nil)
                return true
            case kVK_DownArrow:
                panel.readingText?.scrollLineDown(nil)
                return true
            case kVK_PageUp:
                panel.readingText?.scrollPageUp(nil)
                return true
            case kVK_PageDown:
                panel.readingText?.scrollPageDown(nil)
                return true
            case kVK_Home:
                panel.readingText?.scrollToBeginningOfDocument(nil)
                return true
            case kVK_End:
                panel.readingText?.scrollToEndOfDocument(nil)
                return true
            default: break
            }
        }
        switch key {
        case kVK_Escape: execute(.cancel)
        case kVK_UpArrow: move(-1)
        case kVK_DownArrow: move(1)
        case kVK_PageDown: move(panel.capacity)
        case kVK_PageUp: move(-panel.capacity)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if !event.isARepeat { execute(.run) }
        case kVK_Tab: execute(.complete)
        default: return false
        }
        return true
    }

    private func handleCommand(_ text: String?, key: Int) -> Bool {
        // A nonactivating panel can own the keyboard while another app owns the Edit menu.
        let editor = panel.search.currentEditor() as? NSTextView
        switch text {
        case "p": execute(.pin)
        case "a": (panel.firstResponder as? NSTextView)?.selectAll(nil)
        case "c": execute(.copy)
        case "x":
            guard let editor, let selection = panel.selectedText else { return true }
            do {
                try writeClipboard(selection)
                editor.delete(nil)
            } catch { notify?(.error(error.localizedDescription)) }
        case "v": _ = editor?.readSelection(from: preferences.pasteboard)
        case "r": refreshSources()
        case "z" where query.scope == "clipboard" && preferences.history?.canUndoDelete == true:
            execute(.undoDelete)
        case "z": undoSearch(redo: false)
        default:
            if key == kVK_Return {
                execute(.reveal)
            } else if key == kVK_Delete, query.scope == "clipboard",
                (editor?.selectedRange.length ?? 0) == 0
            {
                // Keep the query and its undo history when the last match disappears.
                if rows.indices.contains(selected), case .clip = rows[selected].action {
                    execute(.delete)
                }
            } else if let text, let n = Int(text), n > 0, rows.indices.contains(n - 1),
                confirmation == nil
            {
                activateRow(n - 1)
            } else {
                return false
            }
        }
        return true
    }

    private func undoSearch(redo: Bool) {
        guard let editor = panel.search.currentEditor(), let manager = editor.undoManager else { return }
        let revision = editNumber
        let before = editor.string
        if redo { manager.redo() } else { manager.undo() }
        // The field editor can restore its value without sending controlTextDidChange.
        if editNumber == revision && before != editor.string { edit(editor.string) }
    }

    func activateRow(_ index: Int, operation: Operation = .run) {
        guard shown, confirmation == nil, rows.indices.contains(index) else { return }
        guard operation == .run || (operation == .reveal && rows[index].canReveal) else { return }
        move(index - selected)
        execute(operation)
    }

    func move(_ amount: Int) {
        guard !rows.isEmpty, confirmation == nil else { return }
        selected = max(0, min(rows.count - 1, selected + amount))
        render(selectionOnly: true)
    }

    func ask(_ item: ResultItem, operation: Operation, title: String, detail: String) {
        pending?.cancel()
        confirmation = (item, operation)
        rows = [
            ResultItem(
                id: "confirm", title: title, detail: detail, key: "↩",
                icon: .symbol("exclamationmark.triangle"), action: .none)
        ]
        selected = 0
        first = 0
        render()
    }

    func execute(_ operation: Operation) {
        guard shown, rows.indices.contains(selected) else { return }
        if operation == .cancel {
            if confirmation != nil { edit(panel.search.stringValue) } else { hide() }
            return
        }
        if operation == .configure {
            settings()
            return
        }
        if operation == .copy, let selection = panel.selectionForCopy() {
            do { try writeClipboard(selection) } catch { notify?(.error(error.localizedDescription)) }
            return
        }
        let item = rows[selected]
        if operation == .reveal && (!item.canReveal || !preferences.isCommandEnabled("find")) { return }
        if let confirmed = confirmation {
            guard operation == .run else { return }
            confirmation = nil
            switch confirmed.item.action {
            case .process(let process, _):
                let force = confirmed.operation == .force
                perform { try await ProcessManager.terminate(process, force: force) }
            case .system(let command) where preferences.isCommandEnabled(command.rawValue):
                perform { [performSystem] in try await performSystem(command) }
            default: break
            }
            return
        }
        if operation == .complete {
            switch item.action {
            case .input(let text): complete(text, retry: item.id == "fileRetry")
            case .copy(let result) where item.id == "answer":
                guard let value = query.continuation else { return }
                complete("=" + value, motion: value == result ? .answer : .expression)
            case .launch: complete(item.title)
            case .file(let url, let reveal):
                let path = url.path + (url.hasDirectoryPath && !url.path.hasSuffix("/") ? "/" : "")
                complete((reveal ? preferences.keywords.prefix(for: "find") : "") + path)
            default: break
            }
            return
        }
        do { try apply(item, operation) } catch { notify?(.error(error.localizedDescription)) }
    }

    private func complete(_ value: String, motion: CompletionMotion = .suggestion, retry: Bool = false) {
        guard !panel.isComposing else { return }
        let revision = editNumber
        let field = panel.search
        let changed = field.stringValue != value
        // A footer press can end field editing. Reopen the original text so
        // the replacement is still one validated, undoable edit.
        if field.currentEditor() == nil { panel.focus(field.stringValue) }
        guard field.replaceForCompletion(value) else { return }
        // Validated replacement normally delivers the edit synchronously.
        if editNumber == revision && (changed || retry) { edit(value) }
        if changed { field.showCompletion(motion) }
    }

    func confirmEmptyTrash() {
        // Confirm this exact action, independent of the user's keywords and ranking.
        let trash = SystemAction.emptyTrash
        guard preferences.isCommandEnabled(trash.rawValue) else { return }
        ask(
            ResultItem(
                id: trash.rawValue, title: trash.title, icon: .symbol("trash"), action: .system(trash)),
            operation: .run, title: tr("Empty the Trash?"),
            detail: tr("Finder will permanently delete the items in the Trash."))
    }

    // Global shortcuts and launcher results share the same confirmation policy.
    func runSystemAction(_ command: SystemAction, item: ResultItem? = nil) {
        guard preferences.isCommandEnabled(command.rawValue) else { return }
        let confirmations = preferences.confirmations
        let confirmPartial =
            switch command {
            case .lockScreen: confirmations[.lockScreen]
            case .sleep: confirmations[.sleep]
            case .sleepDisplay: confirmations[.sleepDisplay]
            default: false
            }
        if command == .emptyTrash && confirmations[.emptyTrash] {
            if shown { confirmEmptyTrash() } else { present(command.rawValue) }
        } else if let item, confirmPartial,
            !command.isExplicit(query.term, keywords: preferences.keywords)
        {
            ask(
                item, operation: .run, title: tr("%@?", item.title),
                detail: tr("This will interrupt your current session."))
        } else {
            perform(remembering: item) { [performSystem] in try await performSystem(command) }
        }
    }

    private func apply(_ item: ResultItem, _ operation: Operation) throws {
        if operation == .undoDelete {
            try preferences.history?.undoDelete()
            return
        }
        if operation == .copy {
            switch item.action {
            case .clip(let entry):
                try preferences.history?.restore(entry.id)
                hide()
            case .copy(let text): try copy(text)
            case .file(let url, _): try copy(url.path)
            case .dictionary:
                if let definition = item.preview { try copy(definition) }
            default: break
            }
            return
        }
        switch item.action {
        case .launch(let app):
            if operation == .reveal {
                try FileSearch.reveal(app.url)
                hide()
            } else if operation == .run {
                perform(remembering: item) { try await AppCatalog.launch(app) }
            }
        case .input(let prefix) where operation == .run:
            remember(item)
            complete(prefix, retry: item.id == "fileRetry")
        case .system(let command) where operation == .run:
            runSystemAction(command, item: item)
        case .settings(let tab) where operation == .run: settings(tab)
        case .route(let direction, let device):
            if operation == .pin {
                try preferences.audio.setPinned(device.priority == nil, id: device.id, for: direction)
            } else if operation == .run, device.isConnected {
                try preferences.audio.select(device.id, for: direction)
                hide()
            }
        case .process(let process, let kill) where operation == .force || operation == .run:
            // Bind the action to the displayed row. A click, Return and ⌘1 must agree.
            let force = kill || operation == .force
            guard preferences.confirmations[force ? .forceQuit : .quit] else {
                perform { try await ProcessManager.terminate(process, force: force) }
                return
            }
            let question =
                kill
                ? tr("Kill %@?", process.name)
                : force ? tr("Force Quit %@?", process.name) : tr("Quit %@?", process.name)
            let consequence =
                force ? tr("Unsaved changes will be lost.") : tr("Air will request a normal exit.")
            ask(
                item, operation: force ? .force : .run, title: question,
                detail: tr("PID %@ · %@", String(process.pid), consequence))
        case .dictionary(let word) where operation == .run:
            perform { try await DictionaryLookup.open(word) }
        case .file(let url, let reveal):
            if operation == .reveal || (operation == .run && reveal) {
                try FileSearch.reveal(url)
                hide()
            } else if operation == .run {
                try FileSearch.open(url)
                hide()
            }
        case .copy(let value) where operation == .run: try copy(value)
        case .clip(let entry):
            if operation == .pin { try preferences.history?.togglePin(entry.id) }
            if operation == .delete, let history = preferences.history {
                try history.delete(entry.id)
                // Keep the next keystroke off the deleted row while a large search refills the list.
                if history.prefersBackgroundSearch {
                    setRows(rows.filter { $0.id != item.id }, keep: true)
                }
            }
            if operation == .run {
                let target = pasteTarget
                hide()
                try preferences.history?.restore(entry.id, pasteTo: target)
            }
        case .enableHistory where operation == .run:
            preferences.clipboardEnabled = true
            refreshClips(keep: false)
        case .resumeHistory where operation == .run: preferences.history?.isPaused = false
        case .moreHistory where operation == .run:
            limit += 100
            refreshClips(keep: true)
        case .website(let url) where operation == .run:
            guard NSWorkspace.shared.open(url) else {
                throw MacActionFailure(tr("Couldn’t open your browser."))
            }
            hide()
        default: break
        }
    }

    private func remember(_ item: ResultItem) {
        if commands.remember(item) {
            commands.update(catalog.applications)
            prepareHome()
        }
    }

    func perform(
        remembering item: ResultItem? = nil, _ action: @escaping @MainActor () async throws -> Void
    ) {
        hide()
        Task { @MainActor in
            do {
                try await action()
                if let item { remember(item) }
            } catch {
                if let target = (error as? MacActionFailure)?.automationTarget {
                    notify?(.automationPermission(target))
                } else {
                    notify?(.error(error.localizedDescription))
                }
            }
        }
    }

    private func writeClipboard(_ text: String) throws {
        let board = preferences.pasteboard
        board.clearContents()
        guard board.setString(text, forType: .string) else { throw ClipboardError.write }
    }

    private func copy(_ text: String) throws {
        try writeClipboard(text)
        hide()
    }
}
