import Foundation

@MainActor func testDeviceHistory() throws {
    try testOfflinePriorities()
    try testHistoryCleanup()
    try testBackgroundDayChange()
    try testHistoryReset()
    testRenamedDevice()
    try testDeviceCleanupPreview()
    testCameraHistory()
}

@MainActor private func testBackgroundDayChange() throws {
    let midnight = try Date("2027-01-01T00:00:00Z", strategy: .iso8601)
    var date = midnight.addingTimeInterval(-30 * 86_400)
    let center = NotificationCenter()
    let defaults = MemoryDefaults()
    let sound = TestAudioRouting()
    let video = TestAudioRouting()
    let audio = AudioController(defaults: defaults, routing: sound, date: { date })
    let camera = AudioController(defaults: defaults, routing: video, directions: [.camera], date: { date })
    audio.historyRetentionDays = 30
    audio.start(notificationCenter: center)
    camera.start(notificationCenter: center)
    defer {
        audio.stop()
        camera.stop()
    }

    sound.inputs = ["internal"]
    date = midnight.addingTimeInterval(-1)
    audio.refresh()
    precondition(audio.lastSeen("headset", for: .input) != nil)
    sound.inputs.append("mic")
    sound.outputs.append("monitor")
    video.cameras = ["phone"]
    date = midnight.addingTimeInterval(1)
    DispatchQueue.global(qos: .userInteractive).async {
        precondition(!Thread.isMainThread)
        center.post(name: .NSCalendarDayChanged, object: nil)
    }
    waitFor {
        audio.isPresent("mic", for: .input) && audio.isPresent("monitor", for: .output)
            && camera.isPresent("phone", for: .camera)
    }
    precondition(audio.lastSeen("headset", for: .input) == nil)
    precondition(camera.lastSeen("phone", for: .camera) == date)
}

@MainActor private func testOfflinePriorities() throws {
    let defaults = MemoryDefaults()
    let routing = TestAudioRouting()
    let first = AudioController(defaults: defaults, routing: routing)
    first.start()
    first.stop()

    // The headset disappeared while Air was closed. It still has a live output.
    routing.inputs = ["internal"]
    let audio = AudioController(defaults: defaults, routing: routing)
    audio.start()
    defer { audio.stop() }
    let offline = audio.offlineDevices(.input)
    precondition(Set(offline.map(\.id)) == ["headset", "usb"])
    precondition(offline.allSatisfy { !$0.isConnected && !$0.isCurrent && $0.priority == nil })
    precondition(offline.allSatisfy { $0.pinAction(in: []).title == tr("Pin") })
    precondition(audio.devices(.input).map(\.id) == ["internal"])
    precondition(ResultItem.devices(audio, query: .parse("in usb")).isEmpty)
    precondition(audio.offlineDevices(.output).isEmpty)
    precondition(audio.lastSeen("usb", for: .input) != nil)

    try audio.setPinned(true, id: "usb", for: .input)
    audio.forget("usb", for: .input)
    precondition(audio.devices(.input).first?.id == "usb")
    precondition(audio.devices(.input).first?.priority == 1)
    precondition(audio.offlineDevices(.input).map(\.id) == ["headset"])
    let action = audio.offlineDevices(.input).first?.pinAction(in: audio.devices(.input))
    precondition(action?.title == tr("Pin as Fallback"))
    precondition(routing.selections.isEmpty)

    routing.inputs.append("usb")
    audio.refresh()
    precondition(routing.input == "usb" && routing.selections.count == 1)
    precondition(audio.devices(.input).filter { $0.id == "usb" }.count == 1)
    routing.inputs.removeLast()
    routing.input = "internal"
    audio.refresh()
    try audio.setPinned(false, id: "usb", for: .input)
    precondition(audio.offlineDevices(.input).contains { $0.id == "usb" })
    audio.forget("usb", for: .input)
    precondition(audio.offlineDevices(.input).map(\.id) == ["headset"])
    precondition(audio.lastSeen("usb", for: .input) == nil)

    // A forgotten device can be discovered again on its next connection.
    routing.inputs.append("usb")
    audio.refresh()
    precondition(audio.devices(.input).contains { $0.id == "usb" && $0.priority == nil })
    precondition(routing.input == "internal")
}

@MainActor private func testHistoryCleanup() throws {
    let day: TimeInterval = 86_400
    let today = Date(timeIntervalSince1970: 1_800_000_000)
    var date = today.addingTimeInterval(-200 * day)
    let defaults = MemoryDefaults()
    let routing = TestAudioRouting()
    routing.inputs = ["internal", "phone"]
    let audio = AudioController(defaults: defaults, routing: routing, date: { date })
    audio.start()
    precondition(audio.historyRetentionDays == 180)
    audio.historyRetentionDays = 0
    try audio.setPinned(true, id: "phone", for: .input)
    routing.inputs = ["internal"]
    routing.input = "internal"
    audio.refresh()

    for age in [181, 91, 31, 29] {
        date = today.addingTimeInterval(-Double(age) * day)
        routing.inputs.append(String(age))
        audio.refresh()
        routing.inputs.removeLast()
        audio.refresh()
    }
    audio.stop()
    date = today
    let restored = AudioController(defaults: defaults, routing: routing, date: { date })
    restored.start()
    defer { restored.stop() }
    func ids() -> [String] { restored.offlineDevices(.input).map(\.id) }
    precondition(restored.historyRetentionDays == 0)
    precondition(ids() == ["29", "31", "91", "181"])
    precondition(restored.lastSeen("91", for: .input) == today.addingTimeInterval(-91 * day))
    restored.clearHistory(olderThan: 180)
    precondition(ids() == ["29", "31", "91"])
    restored.clearHistory(olderThan: 90)
    precondition(ids() == ["29", "31"])
    restored.clearHistory(olderThan: 30)
    precondition(ids() == ["29"])

    restored.historyRetentionDays = 30
    date = today.addingTimeInterval(2 * day)
    restored.refresh()
    precondition(ids().isEmpty)
    precondition(restored.devices(.input).map(\.id) == ["phone", "internal"])
    precondition(restored.devices(.input).first?.priority == 1)
    precondition(restored.lastSeen("internal", for: .input) != nil)
}

@MainActor private func testHistoryReset() throws {
    let defaults = MemoryDefaults()
    let sound = TestAudioRouting()
    let video = TestAudioRouting()
    video.cameras = ["internal", "headset"]
    let audio = AudioController(defaults: defaults, routing: sound)
    let camera = AudioController(defaults: defaults, routing: video, directions: [.camera])
    audio.start()
    camera.start()
    try audio.setPinned(true, id: "internal", for: .input)
    try audio.setPinned(true, id: "speakers", for: .output)
    sound.inputs = ["internal"]
    sound.outputs = ["speakers"]
    video.cameras = ["internal"]
    audio.refresh()
    camera.refresh()
    // A UID shared across streams must not link their saved preferences.
    audio.forget("headset", for: .input)
    precondition(audio.offlineDevices(.output).map(\.id) == ["headset"])
    precondition(camera.offlineDevices(.camera).map(\.id) == ["headset"])
    try audio.setPinned(true, id: "usb", for: .input)
    audio.clearHistory(olderThan: 0)
    precondition(audio.offlineDevices(.output).isEmpty)
    precondition(audio.devices(.input).compactMap(\.priority) == [1, 2])
    precondition(camera.offlineDevices(.camera).map(\.id) == ["headset"])

    try camera.setPinned(true, id: "internal", for: .camera)
    audio.resetDevices()
    precondition(camera.devices(.camera).first?.priority == 1)
    camera.resetDevices()
    audio.stop()
    camera.stop()
    let reopened = AudioController(defaults: defaults, routing: sound)
    let reopenedCamera = AudioController(defaults: defaults, routing: video, directions: [.camera])
    reopened.start()
    reopenedCamera.start()
    defer {
        reopened.stop()
        reopenedCamera.stop()
    }
    for direction in AudioDirection.audio {
        precondition(reopened.offlineDevices(direction).isEmpty)
        precondition(reopened.devices(direction).count == 1)
        precondition(reopened.devices(direction).first?.priority == nil)
    }
    precondition(reopenedCamera.offlineDevices(.camera).isEmpty)
    precondition(reopenedCamera.devices(.camera).first?.priority == nil)
    precondition(sound.selections.isEmpty && video.selections.isEmpty)
}

@MainActor private func testRenamedDevice() {
    let routing = RenamedMicrophone()
    let audio = AudioController(defaults: MemoryDefaults(), routing: routing)
    audio.start()
    defer { audio.stop() }
    for name in ["USB Mic", "Studio Mic"] {
        routing.name = name
        audio.refresh()
        precondition(audio.offlineDevices(.input).isEmpty)
        routing.name = nil
        audio.refresh()
        precondition(audio.offlineDevices(.input).map(\.name) == [name])
    }
}

@MainActor private final class RenamedMicrophone: AudioRouting {
    var name: String?

    func read() throws -> [AudioDirection: [AudioDevice]] {
        guard let name else { return [:] }
        return [.input: [AudioDevice(id: "usb", name: name, symbol: "mic")]]
    }

    func select(_ id: String, for direction: AudioDirection) throws {
        preconditionFailure("History must not select an unpinned device.")
    }

    func observe(_ notify: @escaping @MainActor @Sendable (AudioUpdate) -> Void) throws {}
    func stop() {}
}

@MainActor private func testDeviceCleanupPreview() throws {
    let routing = TestAudioRouting()
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    var date = start
    let audio = AudioController(defaults: MemoryDefaults(), routing: routing, date: { date })
    audio.start()
    defer { audio.stop() }
    // A service failure or sleep must not change the last known connection time.
    routing.unavailable = true
    routing.inputs = ["internal"]
    date = start.addingTimeInterval(100 * 86_400)
    audio.refresh()
    precondition(audio.offlineDevices(.input).isEmpty)
    routing.unavailable = false
    audio.refresh()
    precondition(audio.lastSeen("usb", for: .input) == start)
    precondition(audio.cleanupCandidates(olderThan: 90).count == 2)
    let preview = audio.cleanupCandidates(olderThan: 0)
    // The confirmation remains open while one device reconnects, another is pinned,
    // and a different device disconnects. None is eligible for this deletion.
    routing.inputs = ["internal", "usb"]
    routing.outputs = ["speakers"]
    audio.refresh()
    try audio.setPinned(true, id: "headset", for: .input)
    audio.clearHistory(olderThan: 0, matching: preview)
    precondition(audio.lastSeen("usb", for: .input) == date)
    precondition(audio.lastSeen("headset", for: .input) == start)
    precondition(audio.offlineDevices(.output).map(\.id) == ["headset"])
    precondition(audio.devices(.input).first?.id == "headset")
}

@MainActor private func testCameraHistory() {
    let defaults = MemoryDefaults()
    let key = "devices.history.camera"
    defaults.set(Data([0xff]), forKey: key)
    let routing = TestAudioRouting()
    let camera = AudioController(defaults: defaults, routing: routing, directions: [.camera])
    camera.start()
    defer { camera.stop() }
    camera.historyRetentionDays = 0
    camera.resetDevices()
    precondition(defaults.object(forKey: key) == nil)
    precondition(camera.historyRetentionDays == 180)
    let history = DeviceHistory(defaults: defaults, directions: [.camera], date: Date.init)
    let cameraDevice = AudioDevice(id: "video", name: "Camera", symbol: "video")
    history.observe([cameraDevice], for: .camera, pins: [])
    var suspended = cameraDevice
    suspended.isConnected = false
    history.observe([suspended], for: .camera, pins: [])
    precondition(history.isPresent("video", for: .camera))
    precondition(history.offline(.camera, pins: []).isEmpty)
    history.observe([], for: .camera, pins: [])
    precondition(history.offline(.camera, pins: []).map(\.id) == ["video"])
}
