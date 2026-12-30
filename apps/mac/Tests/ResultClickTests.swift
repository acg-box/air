import AppKit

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
