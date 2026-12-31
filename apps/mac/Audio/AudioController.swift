import Foundation
import Observation

enum AudioDirection: String {
    case input, output, camera

    static let audio: [Self] = [.input, .output]
}

struct AudioDevice: Identifiable, Equatable {
    let id: String
    let name: String
    let symbol: String
    var isCurrent = false
    var isConnected = true
    /// One-based position in the preferred list, including offline devices.
    var priority: Int?
}

enum AudioRoutingError: LocalizedError {
    case disconnected
    case notPinned
    case switchFailed(AudioDirection)
    case competingRoute(AudioDirection)
    case listener(Int32)

    var errorDescription: String? {
        switch self {
        case .disconnected: tr("Device disconnected. Reconnect it and try again.")
        case .notPinned: tr("Pin the device before changing its priority.")
        case .switchFailed(.input):
            tr("The audio input did not switch. Check the device and try again.")
        case .switchFailed(.output):
            tr("The audio output did not switch. Check the device and try again.")
        case .switchFailed(.camera):
            tr("Could not change the camera. Check the device and try again.")
        case .competingRoute(.camera):
            tr("Could not keep the selected camera. Check other video apps.")
        case .competingRoute(.input):
            tr("Could not keep the selected audio input. Check other audio apps.")
        case .competingRoute(.output):
            tr("Could not keep the selected audio output. Check other audio apps.")
        case .listener(let status):
            tr("Cannot monitor device changes (%@). Air will retry.", String(status))
        }
    }
}

@MainActor
@Observable
final class AudioController {
    private struct Selection {
        let id: String
        let promote: Bool
        let deadline: ContinuousClock.Instant
        var superseded: Set<String>
    }

    private struct Repair {
        let id: String
        let attempt: Int
        let verifyAt: ContinuousClock.Instant
        let retryAt: ContinuousClock.Instant
        var error: Error?
    }

    private let directions: [AudioDirection]
    private let defaults: UserDefaults
    private let history: DeviceHistory
    private let now: () -> ContinuousClock.Instant
    private let routing: any AudioRouting
    private var rows: [AudioDirection: [AudioDevice]] = [:]
    private var lastError: Error?
    var errorMessage: String? { lastError?.localizedDescription }
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored var onSelectionFailure: ((String) -> Void)?

    @ObservationIgnored private var running = false
    @ObservationIgnored private var dayChange: NotificationCenter.ObservationToken?
    @ObservationIgnored private var monitorError: Error?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var settling: Task<Void, Never>?
    @ObservationIgnored private var selections: [AudioDirection: Selection] = [:]
    @ObservationIgnored private var repairs: [AudioDirection: Repair] = [:]
    @ObservationIgnored private var recovery: Task<Void, Never>?
    @ObservationIgnored private var serviceFailures = 0

    init(
        defaults: UserDefaults = .standard, routing: any AudioRouting = CoreAudioRouting(),
        directions: [AudioDirection] = AudioDirection.audio,
        date: @escaping () -> Date = Date.init,
        now: @escaping () -> ContinuousClock.Instant = { .now }
    ) {
        history = DeviceHistory(defaults: defaults, directions: directions, date: date)
        self.directions = directions
        self.now = now
        self.defaults = defaults
        self.routing = routing
    }

    var historyRetentionDays: Int {
        get { history.retentionDays }
        set {
            guard newValue == 0 || DeviceHistory.periods.contains(newValue) else { return }
            history.retentionDays = newValue
        }
    }

    func isPresent(_ id: String, for direction: AudioDirection) -> Bool {
        history.isPresent(id, for: direction)
    }

    func lastSeen(_ id: String, for direction: AudioDirection) -> Date? {
        history.lastSeen(id, for: direction)
    }

    func offlineDevices(_ direction: AudioDirection, olderThan days: Int = 0) -> [AudioDevice] {
        let pinned = Set(devices(direction).filter { $0.priority != nil }.map(\.id))
        return history.offline(direction, pins: pinned, olderThan: days)
    }

    func cleanupCandidates(olderThan days: Int) -> Set<DeviceKey> {
        Set(
            directions.flatMap { direction in
                offlineDevices(direction, olderThan: days).map { DeviceKey(direction: direction, id: $0.id) }
            })
    }

    func forget(_ id: String, for direction: AudioDirection) {
        clearHistory(olderThan: 0, matching: [DeviceKey(direction: direction, id: id)])
    }

    // Intersect with the preview so a device that disconnected during confirmation is safe.
    func clearHistory(olderThan days: Int, matching preview: Set<DeviceKey>? = nil) {
        let eligible = cleanupCandidates(olderThan: days)
        history.remove(preview.map { eligible.intersection($0) } ?? eligible)
    }

    func resetDevices() {
        selections.removeAll()
        repairs.removeAll()
        for direction in directions { defaults.removeObject(forKey: key(direction)) }
        history.reset(directions)
        refresh()
    }

    func start(notificationCenter: NotificationCenter = .default) {
        guard !running else { return }
        running = true
        // Foundation can post the midnight notification from a worker thread.
        dayChange = notificationCenter.addObserver(of: Calendar.self, for: .calendarDayChanged) {
            [weak self] _ in
            await self?.refreshForNewDay()
        }
        listen()
        refresh()
    }

    private func refreshForNewDay() {
        guard running else { return }
        refresh()
    }

    func stop() {
        running = false
        dayChange = nil
        routing.stop()
        monitorError = nil
        pending?.cancel()
        pending = nil
        settling?.cancel()
        recovery?.cancel()
        serviceFailures = 0
        repairs.removeAll()
        selections.removeAll()
    }

    func devices(_ direction: AudioDirection) -> [AudioDevice] {
        rows[direction] ?? []
    }

    /// A successful switch in Air can replace an active pin. Wait for the HAL
    /// to report the new default before changing the saved order.
    func select(_ id: String, for direction: AudioDirection) throws {
        do {
            let available = try routing.read()[direction] ?? []
            guard let device = available.first(where: { $0.id == id && $0.isConnected }) else {
                throw AudioRoutingError.disconnected
            }
            let active = ordered(available, for: direction).first { $0.priority != nil && $0.isConnected }
            // A queued switch can still replace the current device. Send the
            // latest choice even when the HAL still reports it as current.
            var superseded = Set<String>()
            if let previous = selections[direction], now() < previous.deadline {
                superseded = previous.superseded
                superseded.insert(previous.id)
                superseded.remove(id)
                if let current = available.first(where: \.isCurrent) { superseded.remove(current.id) }
            }
            if !device.isCurrent || !superseded.isEmpty { try routing.select(id, for: direction) }
            repairs[direction] = nil
            selections[direction] = Selection(
                id: id, promote: active != nil && active?.id != id,
                deadline: now() + .seconds(1), superseded: superseded)
            refresh()
        } catch {
            publish(nil, error: error)
            throw error
        }
    }

    func setPinned(_ pinned: Bool, id: String, for direction: AudioDirection) throws {
        try editPins(direction) { order in
            if pinned {
                guard !order.contains(where: { $0.id == id }) else { return }
                if let saved = offlineDevices(direction).first(where: { $0.id == id }) {
                    order.append(saved)
                } else if let device = try routing.read()[direction]?.first(where: { $0.id == id }) {
                    order.append(device)
                } else {
                    throw AudioRoutingError.disconnected
                }
            } else {
                order.removeAll { $0.id == id }
            }
        }
    }

    func movePinned(_ id: String, to index: Int, for direction: AudioDirection) throws {
        try editPins(direction) { order in
            guard let old = order.firstIndex(where: { $0.id == id }) else {
                throw AudioRoutingError.notPinned
            }
            let device = order.remove(at: old)
            order.insert(device, at: max(0, min(index, order.count)))
        }
    }

    private func editPins(
        _ direction: AudioDirection, change: (inout [AudioDevice]) throws -> Void
    ) throws {
        do {
            // Editing preferences must work even if the fallback cannot be used.
            var order = ordered([], for: direction)
            try change(&order)
            save(order, for: direction)
            selections[direction] = nil
            repairs[direction] = nil
            refresh()
            // A confirmed user edit is not a failed automatic repair. If a
            // headset takes over immediately, restore the pin without waiting.
            if let repair = repairs[direction],
                devices(direction).contains(where: { $0.id == repair.id && $0.isCurrent })
            {
                repairs[direction] = nil
            }
        } catch {
            publish(nil, error: error)
            throw error
        }
    }

    private func save(_ order: [AudioDevice], for direction: AudioDirection) {
        let saved = order.map { ["id": $0.id, "name": $0.name, "symbol": $0.symbol] }
        defaults.set(saved, forKey: key(direction))
    }

    private func checkSelections(_ live: [AudioDirection: [AudioDevice]]) -> AudioRoutingError? {
        var failure: AudioRoutingError?
        for (direction, selection) in selections {
            if let device = live[direction]?.first(where: { $0.id == selection.id && $0.isCurrent }) {
                if !selection.superseded.isEmpty && now() < selection.deadline { continue }
                if selection.promote {
                    let others = ordered([], for: direction).filter { $0.id != device.id }
                    save([device] + others, for: direction)
                }
            } else if now() >= selection.deadline {
                let error = AudioRoutingError.switchFailed(direction)
                failure = error
                onSelectionFailure?(error.localizedDescription)
            } else {
                continue
            }
            selections[direction] = nil
        }
        return failure
    }

    private func key(_ direction: AudioDirection) -> String {
        direction == .camera ? "camera.pinned" : "audio.\(direction.rawValue).pinned"
    }

    private func ordered(
        _ available: [AudioDevice], for direction: AudioDirection
    ) -> [AudioDevice] {
        let pins = defaults.object(forKey: key(direction)) as? [[String: String]] ?? []
        var rows: [AudioDevice] = []
        for pin in pins {
            guard let id = pin["id"], let name = pin["name"], let symbol = pin["symbol"],
                !rows.contains(where: { $0.id == id })
            else { continue }
            var device =
                available.first(where: { $0.id == id })
                ?? history.remembered(id, for: direction)
                ?? AudioDevice(id: id, name: name, symbol: symbol, isConnected: false)
            device.priority = rows.count + 1
            rows.append(device)
        }
        let sorted = available.sorted {
            if $0.isCurrent != $1.isCurrent { return $0.isCurrent }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        for device in sorted {
            if !rows.contains(where: { $0.id == device.id }) { rows.append(device) }
        }
        return rows
    }

    private func publish(_ live: [AudioDirection: [AudioDevice]]?, error: Error? = nil) {
        var updated = rows
        if let live {
            for direction in directions {
                updated[direction] = ordered(live[direction] ?? [], for: direction)
            }
        }
        let issue = error ?? monitorError
        guard updated != rows || issue?.localizedDescription != errorMessage else { return }
        rows = updated
        lastError = issue
        onChange?()
    }

    func refresh() {
        if running, monitorError != nil { listen() }
        do {
            var live = try routing.read()
            guard running else {
                publish(live)
                return
            }
            var changed = false
            let instant = now()
            // Correct each late result once, within the original confirmation
            // window. Leave changes to other devices alone.
            for (direction, selection) in selections where instant < selection.deadline {
                guard let devices = live[direction], let current = devices.first(where: \.isCurrent),
                    selection.superseded.contains(current.id),
                    devices.contains(where: { $0.id == selection.id })
                else { continue }
                selections[direction]?.superseded.remove(current.id)
                // The original request may still succeed if this retry fails.
                try? routing.select(selection.id, for: direction)
                live = try routing.read()
            }
            let failure = checkSelections(live)
            // Do not reapply the old pin while a manual switch is in flight.
            for direction in directions where selections[direction] == nil {
                let list = ordered(live[direction] ?? [], for: direction)
                let preferred = list.first { $0.priority != nil && $0.isConnected }
                if repairs[direction]?.id != preferred?.id { repairs[direction] = nil }
                guard let preferred else { continue }

                // Device-change events can echo our own writes. Keep the deadline
                // for this UID even if the HAL emits many events in a row.
                if preferred.isCurrent {
                    if let repair = repairs[direction], instant >= repair.verifyAt {
                        repairs[direction] = nil
                    }
                    continue
                }
                if let repair = repairs[direction], instant < repair.retryAt { continue }
                let attempt = (repairs[direction]?.attempt ?? 0) + 1
                var repair = Repair(
                    id: preferred.id, attempt: attempt,
                    verifyAt: instant + retryDelay(1), retryAt: instant + retryDelay(attempt)
                )
                do {
                    try routing.select(preferred.id, for: direction)
                    changed = true
                } catch {
                    repair.error = error
                }
                repairs[direction] = repair
            }
            if changed { live = try routing.read() }
            for direction in directions {
                let pins = Set(ordered([], for: direction).map(\.id))
                history.observe(live[direction] ?? [], for: direction, pins: pins)
            }
            publish(live, error: failure ?? checkWrites(live))
            scheduleRecovery()
        } catch {
            // Keep saved pins visible and editable while the service is unavailable.
            publish([:], error: checkSelections([:]) ?? error)
            scheduleRecovery(readFailed: true)
        }
    }

    private func checkWrites(_ live: [AudioDirection: [AudioDevice]]) -> Error? {
        var failure: Error?
        for (direction, repair) in repairs {
            let current = live[direction]?.first(where: { $0.isCurrent })
            guard current?.id != repair.id else { continue }
            if let error = repair.error {
                failure = error
            } else if repair.attempt >= 3 {
                failure = AudioRoutingError.competingRoute(direction)
            }
        }
        return failure
    }

    private func retryDelay(_ attempt: Int) -> Duration {
        .milliseconds(min(30_000, 350 << min(7, attempt - 1)))
    }

    private func scheduleRecovery(readFailed: Bool = false) {
        recovery?.cancel()
        guard running else { return }
        var delay: Duration?
        if readFailed || monitorError != nil {
            serviceFailures += 1
            delay = retryDelay(serviceFailures)
        } else {
            serviceFailures = 0
        }
        for selection in selections.values {
            let remaining = max(.milliseconds(55), now().duration(to: selection.deadline))
            delay = min(delay ?? remaining, remaining, retryDelay(1))
        }
        if !readFailed {
            for (direction, repair) in repairs {
                // Confirm a successful change soon. A route that flips back
                // before confirmation keeps its original backoff deadline.
                let current = devices(direction).first(where: { $0.isCurrent })
                let next = current?.id == repair.id ? repair.verifyAt : repair.retryAt
                let wait = max(.milliseconds(55), now().duration(to: next))
                delay = min(delay ?? wait, wait)
            }
        }
        guard let delay else { return }
        recovery = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.recovery = nil
            self?.refresh()
        }
    }

    private func listen() {
        do {
            try routing.observe { [weak self] event in self?.receive(event) }
            monitorError = nil
        } catch {
            monitorError = error
        }
    }

    private func receive(_ event: AudioUpdate) {
        guard running else { return }
        if event == .serviceRestarted { listen() }
        if event != .defaultsChanged {
            // After wake or hot-plug, a device can appear before it is usable.
            settling?.cancel()
            settling = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { self?.refresh() }
            }
        }
        guard pending == nil else { return }
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(55))
            guard !Task.isCancelled else { return }
            self?.pending = nil
            self?.refresh()
        }
    }
}
