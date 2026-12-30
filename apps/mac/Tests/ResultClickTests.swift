import AppKit

@MainActor func testPreparedHome(_ launcher: Launcher) {
    let list = launcher.panel.results
    let original = list.onOpen
    var opened: [Int] = []
    list.onOpen = { index, _ in opened.append(index) }
    defer { list.onOpen = original }

    func openHome() {
        waitFor { !list.view.isHidden }
        let ready = list.generation
        precondition(ready > 0 && !launcher.shown && launcher.rows.isEmpty)
        launcher.shown = true
        launcher.enter("")
        precondition(list.generation == ready && !list.view.isHidden)
        precondition(launcher.selected == 0 && launcher.first == 0 && list.selected == 0)
    }

    openHome()
    let previous = list.generation
    launcher.move(2)
    launcher.hide()
    precondition(list.view.isHidden)
    openHome()
    list.open(0, generation: previous, reveal: false)
    precondition(opened.isEmpty)
    list.open(0, generation: list.generation, reveal: false)
    precondition(opened == [0])

    launcher.enter("6*7")
    launcher.hide()
    launcher.preferences.conflicts["search"] = HotkeyError.occupied
    openHome()
    precondition(launcher.rows.first?.id != "answer")
    launcher.preferences.conflicts.removeAll()
    launcher.hide()
    waitFor { !list.view.isHidden }
    let ready = list.generation
    launcher.shown = true
    launcher.enter(launcher.preferences.keywords.prefix(for: "df"))
    precondition(list.generation > ready && launcher.query.scope == "dictionary")
    list.open(0, generation: ready, reveal: false)
    precondition(opened == [0])
    waitFor { !list.view.isHidden }
    launcher.hide()
}

@MainActor func testResultClicks(_ launcher: Launcher) {
    let list = launcher.panel.results
    let original = list.onOpen
    defer {
        list.onOpen = original
        list.display(launcher.rows, selected: launcher.selected, top: nil)
    }
    var opened: [Int] = []
    list.onOpen = { index, operation in
        precondition(operation == .run)
        opened.append(index)
    }

    func clip(_ id: Int64) -> ResultItem {
        let entry = ClipboardEntry(
            id: id, kind: .text, storedTitle: "Same title", fileCount: 0, text: nil, isTruncated: false,
            date: .distantPast, source: nil, isPinned: false)
        return ResultItem(
            id: "clip.\(id)", title: entry.title, icon: .symbol("clipboard"), action: .clip(entry))
    }

    let rows = [clip(1), clip(2), .note("End")]
    list.display(rows, selected: 0, top: 0)
    let clicked = list.generation
    // Deliver the click after an appearance refresh and the Undo hint expiring.
    list.display(rows, selected: 1, top: nil)
    list.display(rows, selected: 0, top: nil)
    list.open(1, generation: clicked, reveal: false)
    list.open(2, generation: clicked, reveal: false)
    list.open(3, generation: clicked, reveal: false)
    precondition(opened == [1])

    list.display([rows[1], rows[0], rows[2]], selected: 0, top: 0)
    list.open(1, generation: clicked, reveal: false)
    list.display(rows, selected: 0, top: 0)
    list.open(1, generation: clicked, reveal: false)
    let beforeClose = list.generation
    list.display([], selected: 0, top: nil)
    list.display(rows, selected: 0, top: 0)
    list.open(1, generation: beforeClose, reveal: false)
    precondition(opened == [1])

    // The same provider ID and title can represent a different destination.
    func answer(_ value: String) -> ResultItem {
        ResultItem(id: "answer", title: "Result", icon: .symbol("equal"), action: .copy(value))
    }
    list.display([answer("1")], selected: 0, top: 0)
    let oldAnswer = list.generation
    list.display([answer("2")], selected: 0, top: 0)
    list.open(0, generation: oldAnswer, reveal: false)
    list.open(0, generation: list.generation, reveal: false)
    precondition(opened == [1, 0])
}
