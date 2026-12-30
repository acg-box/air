import Foundation

@MainActor
final class TestAudioRouting: AudioRouting {
    private(set) var selections: [(AudioDirection, String)] = []
    private(set) var observeCount = 0
    private(set) var notify: (@MainActor @Sendable (AudioUpdate) -> Void)?
    var unavailable = false
    var monitorUnavailable = false
    var blocked: AudioDirection?
    var ignoresWrites = false
    var inputs = ["internal", "usb", "headset"]
    var outputs = ["speakers", "headset"]
    var cameras: [String] = []
    var input = "internal"
    var output = "speakers"
    var camera = "internal"

    func read() throws -> [AudioDirection: [AudioDevice]] {
        if unavailable { throw AudioRoutingError.disconnected }
        return [
            .input: inputs.map {
                AudioDevice(id: $0, name: $0, symbol: "mic", isCurrent: $0 == input)
            },
            .output: outputs.map {
                AudioDevice(id: $0, name: $0, symbol: "speaker", isCurrent: $0 == output)
            },
            .camera: cameras.map {
                AudioDevice(id: $0, name: $0, symbol: "video", isCurrent: $0 == camera)
            },
        ]
    }

    func select(_ id: String, for direction: AudioDirection) throws {
        if direction == blocked { throw AudioRoutingError.disconnected }
        selections.append((direction, id))
        guard !ignoresWrites else { return }
        switch direction {
        case .input: input = id
        case .output: output = id
        case .camera: camera = id
        }
    }

    func observe(_ notify: @escaping @MainActor @Sendable (AudioUpdate) -> Void) throws {
        observeCount += 1
        guard !monitorUnavailable else { throw AudioRoutingError.listener(-1) }
        self.notify = notify
    }

    func stop() { notify = nil }
}

@MainActor
func testAudio() throws {
    var instant = ContinuousClock.now
    let defaults = MemoryDefaults()
    let routing = TestAudioRouting()
    let audio = AudioController(defaults: defaults, routing: routing, now: { instant })
    defer { audio.stop() }
    var changes = 0
    audio.onChange = { changes += 1 }
    audio.start()
    audio.start()
    audio.refresh()
    precondition(changes == 1 && routing.observeCount == 1 && routing.selections.isEmpty)

    func pinTitle(_ id: String) -> String? {
        let inputs = audio.devices(.input)
        return inputs.first { $0.id == id }?.pinAction(in: inputs).title
    }
    precondition(audio.devices(.input).first?.isCurrent == true)
    precondition(pinTitle("usb") == "Use & Pin" && pinTitle("internal") == "Pin")
    try audio.setPinned(true, id: "usb", for: .input)
    precondition(routing.input == "usb")
    precondition(audio.devices(.input).first?.priority == 1)

    // A headset can become the output without also taking over the microphone.
    routing.input = "headset"
    routing.output = "headset"
    audio.refresh()
    audio.refresh()
    precondition(routing.input == "usb" && routing.output == "headset")
    precondition(routing.selections.count == 2)

    // With no available pin, both system changes and one-off switches are allowed.
    routing.inputs.removeAll { $0 == "usb" }
    routing.input = "headset"
    audio.refresh()
    precondition(audio.devices(.input).first?.isConnected == false)
    precondition(routing.input == "headset")
    try audio.select("internal", for: .input)
    precondition(routing.input == "internal")
    precondition(audio.devices(.input).first?.id == "usb")

    // Adding a fallback while the primary is offline must preserve its place.
    precondition(pinTitle("headset") == "Use & Pin as Fallback")
    try audio.setPinned(true, id: "headset", for: .input)
    precondition(routing.input == "headset")
    precondition(audio.devices(.input).prefix(2).map(\.id) == ["usb", "headset"])
    routing.inputs.append("usb")
    audio.refresh()
    precondition(routing.input == "usb")
    try audio.setPinned(false, id: "headset", for: .input)

    // Priority edits, a second-choice fallback, and unpinning an offline device.
    precondition(pinTitle("internal") == "Pin as Fallback" && pinTitle("usb") == "Unpin")
    let beforePin = routing.selections.count
    try audio.setPinned(true, id: "internal", for: .input)
    precondition(routing.input == "usb" && routing.selections.count == beforePin)
    precondition(pinTitle("usb") == "Unpin & Switch" && pinTitle("internal") == "Unpin")
    precondition(audio.devices(.input).prefix(2).map(\.id) == ["usb", "internal"])
    try audio.movePinned("internal", to: 0, for: .input)
    precondition(routing.input == "internal")
    try audio.movePinned("usb", to: 0, for: .input)
    precondition(routing.input == "usb")
    routing.inputs.removeAll { $0 == "usb" }
    routing.input = "headset"
    audio.refresh()
    precondition(routing.input == "internal")
    try audio.setPinned(false, id: "usb", for: .input)
    precondition(!audio.devices(.input).contains(where: { $0.id == "usb" }))
    do {
        try audio.select("usb", for: .input)
        preconditionFailure("A disconnected device was selected")
    } catch AudioRoutingError.disconnected {}

    // Switching through Air promotes the choice only when an existing pin is active.
    routing.inputs.append("usb")
    try audio.select("usb", for: .input)
    precondition(audio.devices(.input).prefix(2).map(\.id) == ["usb", "internal"])
    try audio.setPinned(true, id: "speakers", for: .output)
    routing.blocked = .input
    do {
        try audio.select("headset", for: .input)
        preconditionFailure("The failed switch was accepted")
    } catch AudioRoutingError.disconnected {}
    precondition(audio.errorMessage != nil)
    precondition(audio.devices(.input).first?.id == "usb")
    routing.output = "headset"
    routing.input = "headset"
    audio.refresh()
    precondition(routing.output == "speakers" && audio.errorMessage != nil)
    routing.blocked = nil
    instant += .milliseconds(350)
    audio.refresh()
    precondition(audio.errorMessage == nil && routing.input == "usb")
    routing.unavailable = true
    audio.refresh()
    precondition(audio.errorMessage != nil)
    routing.unavailable = false
    routing.notify?(.serviceRestarted)
    precondition(routing.observeCount == 2)
    audio.stop()
    precondition(routing.notify == nil)

    testRecovery(defaults: defaults, routing: routing)
    try testDevicePriorities()
    try testDurablePins()
    try testManualSelection()
    try testAudioResults()
}

@MainActor private func testDevicePriorities() throws {
    let defaults = MemoryDefaults()
    let sound = TestAudioRouting()
    let video = TestAudioRouting()
    sound.inputs.append("phone")
    sound.outputs.append("display")
    video.cameras = ["internal", "phone", "display"]
    let inputs = ["usb", "phone", "internal"]
    let outputs = ["headset", "display", "speakers"]
    let audio = AudioController(defaults: defaults, routing: sound)
    let camera = AudioController(defaults: defaults, routing: video, directions: [.camera])
    audio.start()
    camera.resumeIfConfigured()
    precondition(video.observeCount == 0 && video.selections.isEmpty)
    camera.start()
    for id in inputs { try audio.setPinned(true, id: id, for: .input) }
    for id in outputs { try audio.setPinned(true, id: id, for: .output) }
    for id in ["phone", "display", "internal"] { try camera.setPinned(true, id: id, for: .camera) }
    precondition(sound.input == "usb" && sound.output == "headset" && video.camera == "phone")

    sound.inputs.removeAll { $0 == "headset" }
    sound.outputs.removeAll { $0 == "headset" }
    sound.output = "speakers"
    video.cameras = ["internal", "display"]
    video.camera = "internal"
    audio.refresh()
    camera.refresh()
    precondition(sound.input == "usb" && sound.output == "display" && video.camera == "display")

    sound.inputs = ["phone", "internal"]
    sound.outputs = ["speakers"]
    video.cameras = ["internal"]
    audio.refresh()
    camera.refresh()
    precondition(sound.input == "phone" && sound.output == "speakers" && video.camera == "internal")
    sound.inputs = ["internal"]
    audio.refresh()
    precondition(sound.input == "internal")
    // Change the camera order while both higher-priority cameras are offline.
    try camera.movePinned("display", to: 0, for: .camera)
    audio.stop()
    camera.stop()

    var instant = ContinuousClock.now
    let restored = AudioController(defaults: defaults, routing: sound, now: { instant })
    let restoredCamera = AudioController(defaults: defaults, routing: video, directions: [.camera])
    restored.start()
    restoredCamera.resumeIfConfigured()
    defer {
        restored.stop()
        restoredCamera.stop()
    }
    let cameras = restoredCamera.devices(.camera)
    precondition(cameras.map(\.id) == ["display", "phone", "internal"])
    precondition(cameras.map(\.isConnected) == [false, false, true])
    precondition(cameras.compactMap(\.priority) == [1, 2, 3])
    precondition(restored.devices(.input).map(\.id) == inputs)
    precondition(restored.devices(.output).map(\.id) == outputs)
    precondition(restored.devices(.camera).isEmpty && restoredCamera.devices(.input).isEmpty)

    sound.inputs += ["phone", "usb"]
    sound.outputs.append("display")
    video.cameras.append("phone")
    restored.refresh()
    restoredCamera.refresh()
    precondition(sound.input == "usb" && sound.output == "display" && video.camera == "phone")

    // Bluetooth changes both defaults. Only the microphone needs correction.
    instant += .seconds(1)
    let prior = sound.selections.count
    sound.inputs.append("headset")
    sound.outputs.append("headset")
    sound.input = "headset"
    sound.output = "headset"
    video.cameras.append("display")
    restored.refresh()
    restoredCamera.refresh()
    precondition(sound.input == "usb" && sound.output == "headset" && video.camera == "display")
    precondition(sound.selections.dropFirst(prior).map(\.0) == [.input])
    precondition(video.selections.allSatisfy { $0.0 == .camera })
}

@MainActor private func testAudioResults() throws {
    let routing = TestAudioRouting()
    let audio = AudioController(defaults: MemoryDefaults(), routing: routing)
    audio.start()
    defer { audio.stop() }
    // A switch error must not replace an unrelated search miss.
    do {
        try audio.select("missing", for: .input)
        preconditionFailure("The device is not connected.")
    } catch AudioRoutingError.disconnected {}
    precondition(audio.errorMessage != nil)
    precondition(ResultItem.devices(audio, query: .parse("out missing")).isEmpty)

    routing.unavailable = true
    audio.refresh()
    for prefix in ["in ", "out ", "audio "] {
        let rows = ResultItem.devices(audio, query: .parse(prefix))
        precondition(rows.count == 1 && rows[0].detail == audio.errorMessage)
        guard case .settings(.audio) = rows[0].action else {
            preconditionFailure("A failed device read must offer Device Settings.")
        }
    }
    routing.unavailable = false
    routing.inputs = []
    audio.refresh()
    let empty = ResultItem.devices(audio, query: .parse("in "))
    precondition(empty.first?.title == "No devices connected")

    // An offline headset can be pinned at the same priority in both directions.
    routing.inputs = ["headset"]
    for direction in AudioDirection.audio {
        try audio.setPinned(true, id: "headset", for: direction)
    }
    routing.inputs = []
    routing.outputs = []
    audio.refresh()
    let rows = ResultItem.devices(audio, query: .parse("audio headset"))
    precondition(rows.map(\.detail) == ["Input · Disconnected", "Output · Disconnected"])
    precondition(rows[0].id != rows[1].id && rows[0].badge == rows[1].badge)
    for (row, expected) in zip(rows, AudioDirection.audio) {
        guard case .route(let direction, let device) = row.action else {
            preconditionFailure("An offline pin must remain available to unpin.")
        }
        precondition(direction == expected && device.id == "headset" && !device.isConnected)
    }
}

@MainActor private func testDurablePins() throws {
    let defaults = MemoryDefaults()
    let routing = TestAudioRouting()
    let audio = AudioController(defaults: defaults, routing: routing)
    audio.start()
    try audio.setPinned(true, id: "usb", for: .input)
    try audio.setPinned(true, id: "internal", for: .input)
    routing.blocked = .input
    try audio.setPinned(false, id: "usb", for: .input)
    precondition(audio.errorMessage != nil && routing.input == "usb")
    precondition(audio.devices(.input).filter { $0.priority != nil }.map(\.id) == ["internal"])
    audio.stop()

    // Restart during an outage. The remaining pin must still be removable.
    routing.unavailable = true
    let reopened = AudioController(defaults: defaults, routing: routing)
    reopened.start()
    defer { reopened.stop() }
    precondition(reopened.devices(.input).map(\.id) == ["internal"])
    try reopened.setPinned(false, id: "internal", for: .input)
    precondition(reopened.devices(.input).isEmpty)
    routing.unavailable = false
    routing.blocked = nil
    routing.input = "headset"
    reopened.refresh()
    precondition(routing.input == "headset" && reopened.errorMessage == nil)
    precondition(reopened.devices(.input).allSatisfy { $0.priority == nil })
}

@MainActor private func testManualSelection() throws {
    let defaults = MemoryDefaults()
    let routing = TestAudioRouting()
    var instant = ContinuousClock.now
    let audio = AudioController(defaults: defaults, routing: routing, now: { instant })
    var failures = [String]()
    audio.onSelectionFailure = { failures.append($0) }
    audio.start()
    defer { audio.stop() }
    try audio.setPinned(true, id: "internal", for: .input)
    routing.ignoresWrites = true

    // An accepted request is not confirmation. Do not save or retry a dropped switch.
    try audio.select("usb", for: .input)
    precondition(audio.devices(.input).first?.id == "internal")
    instant += .seconds(1)
    audio.refresh()
    precondition(audio.errorMessage != nil && failures.count == 1)
    audio.refresh()
    precondition(audio.devices(.input).first?.id == "internal")
    precondition(failures.count == 1 && routing.selections.count == 1)

    // Allow the HAL to switch asynchronously, without fighting an intermediate default.
    try audio.select("usb", for: .input)
    routing.input = "headset"
    instant += .milliseconds(350)
    audio.refresh()
    precondition(routing.selections.count == 2 && audio.devices(.input).first?.id == "internal")
    routing.input = "usb"
    instant += .milliseconds(350)
    audio.refresh()
    precondition(audio.devices(.input).prefix(2).map(\.id) == ["usb", "internal"])

    // A new preference edit supersedes a pending switch, even if a late event arrives.
    try audio.select("headset", for: .input)
    try audio.setPinned(false, id: "usb", for: .input)
    routing.input = "headset"
    routing.ignoresWrites = false
    instant += .seconds(1)
    audio.refresh()
    precondition(routing.input == "internal" && failures.count == 1)
    precondition(audio.devices(.input).filter { $0.priority != nil }.map(\.id) == ["internal"])

    // A one-off switch also needs feedback if the service stops responding.
    routing.ignoresWrites = true
    try audio.select("headset", for: .output)
    routing.unavailable = true
    instant += .seconds(1)
    audio.refresh()
    precondition(failures.count == 2 && failures.last?.contains("output") == true)
}

@MainActor private func testRecovery(defaults: UserDefaults, routing: TestAudioRouting) {
    var instant = ContinuousClock.now
    // Reload the same preferences and bound retries if the system ignores a write.
    let reopened = AudioController(defaults: defaults, routing: routing, now: { instant })
    defer { reopened.stop() }
    routing.input = "headset"
    reopened.start()
    precondition(routing.input == "usb")
    precondition(reopened.devices(.input).prefix(2).map(\.id) == ["usb", "internal"])
    precondition(reopened.devices(.output).first?.id == "speakers")
    routing.ignoresWrites = true
    routing.output = "headset"
    let before = routing.selections.count
    for _ in 0..<30 {
        routing.notify?(.devicesChanged)
        reopened.refresh()
        instant += .milliseconds(60)
    }
    precondition(routing.selections.count - before == 3 && reopened.errorMessage != nil)
    precondition(reopened.devices(.output).first?.isCurrent == false)
    routing.ignoresWrites = false
    instant += .seconds(1)
    reopened.refresh()
    precondition(routing.output == "speakers" && reopened.errorMessage == nil)

    // At launch the HAL can accept a write before a USB device is ready, then
    // drop it without an event. Keep retrying until the preferred route sticks.
    reopened.stop()
    routing.input = "headset"
    routing.ignoresWrites = true
    reopened.start()
    for delay in [350, 700, 1_400] {
        instant += .milliseconds(delay)
        reopened.refresh()
    }
    precondition(reopened.errorMessage != nil)
    routing.ignoresWrites = false
    instant += .milliseconds(2_800)
    reopened.refresh()
    precondition(routing.input == "usb" && reopened.errorMessage == nil)

    // Another manager can switch the device back immediately after each
    // successful write. Short-lived success must not reset the retry interval.
    reopened.stop()
    let firstSwitch = routing.selections.count
    routing.input = "headset"
    reopened.start()
    for _ in 0..<30 {
        routing.input = "headset"
        routing.notify?(.defaultsChanged)
        reopened.refresh()
        instant += .milliseconds(60)
    }
    precondition(routing.selections.count - firstSwitch == 3)
    instant += .seconds(1)
    reopened.refresh()
    precondition(routing.input == "usb")
    instant += .milliseconds(350)
    reopened.refresh()
    routing.input = "headset"
    reopened.refresh()
    precondition(routing.input == "usb")

    // A stopped controller can read the current state without changing it.
    reopened.stop()
    routing.input = "headset"
    reopened.refresh()
    precondition(routing.input == "headset")
    precondition(reopened.devices(.input).first(where: { $0.isCurrent })?.id == "headset")

    // A failed listener registration must remain visible and be recoverable.
    routing.monitorUnavailable = true
    reopened.start()
    precondition(reopened.errorMessage != nil && routing.notify == nil)
    routing.monitorUnavailable = false
    reopened.refresh()
    precondition(reopened.errorMessage == nil && routing.notify != nil)
}
