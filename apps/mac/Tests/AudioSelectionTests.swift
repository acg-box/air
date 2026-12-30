import Foundation

@MainActor func testAudioSelection() throws {
    let routing = TestAudioRouting()
    var instant = ContinuousClock.now
    let audio = AudioController(defaults: MemoryDefaults(), routing: routing, now: { instant })
    var failures = [String]()
    audio.onSelectionFailure = { failures.append($0) }
    audio.start()
    defer { audio.stop() }

    // The first request is still pending when the user returns to the current input.
    routing.ignoresWrites = true
    try audio.select("usb", for: .input)
    try audio.select("internal", for: .input)
    precondition(routing.selections.map(\.1) == ["usb", "internal"])
    routing.input = "usb"
    routing.ignoresWrites = false
    instant += .milliseconds(100)
    audio.refresh()
    precondition(routing.input == "internal" && audio.devices(.input).first?.isCurrent == true)
    precondition(routing.selections.map(\.1) == ["usb", "internal", "internal"])
    precondition(audio.devices(.input).allSatisfy { $0.priority == nil })

    // An ordinary switch permits another app to change the default immediately.
    try audio.select("usb", for: .input)
    routing.input = "headset"
    audio.refresh()
    precondition(routing.input == "headset" && routing.selections.count == 4)

    // A stale result can arrive after the new target was already acknowledged.
    // If the correction is ignored, report it once without repeated writes.
    routing.ignoresWrites = true
    try audio.select("usb", for: .input)
    try audio.select("internal", for: .input)
    routing.input = "internal"
    audio.refresh()
    routing.input = "usb"
    for _ in 0..<10 {
        instant += .milliseconds(50)
        audio.refresh()
    }
    precondition(failures.isEmpty && routing.selections.count == 7)
    instant += .seconds(1)
    audio.refresh()
    audio.refresh()
    precondition(failures.count == 1 && routing.selections.count == 7)

    // Drop the guard after the handoff so a later system switch is respected.
    try audio.select("headset", for: .output)
    try audio.select("speakers", for: .output)
    instant += .seconds(1)
    audio.refresh()
    routing.output = "headset"
    routing.ignoresWrites = false
    audio.refresh()
    precondition(routing.output == "headset" && failures.count == 1)
    precondition(routing.selections.suffix(2).map(\.1) == ["headset", "speakers"])
}
