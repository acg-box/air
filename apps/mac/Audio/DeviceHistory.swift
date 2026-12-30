import Foundation
import Observation

/// Keys include the direction. A headset can be a preferred output and a forgotten input.
struct DeviceKey: Hashable {
    let direction: AudioDirection
    let id: String
}

@MainActor @Observable
final class DeviceHistory {
    static let periods = [30, 90, 180]
    static let defaultDays = 180
    private static let retentionKey = "devices.retentionDays"

    private struct Entry: Codable, Equatable {
        let name: String
        let symbol: String
        let lastSeen: Date
    }

    private let defaults: UserDefaults
    private let date: () -> Date
    private var records: [AudioDirection: [String: Entry]] = [:]
    private var present: [AudioDirection: Set<String>] = [:]
    var retentionDays: Int {
        didSet {
            if retentionDays != oldValue {
                defaults.set(retentionDays, forKey: Self.retentionKey)
            }
        }
    }

    init(defaults: UserDefaults, directions: [AudioDirection], date: @escaping () -> Date) {
        self.defaults = defaults
        self.date = date
        let days = defaults.object(forKey: Self.retentionKey) as? Int ?? Self.defaultDays
        retentionDays = days == 0 || Self.periods.contains(days) ? days : Self.defaultDays
        for direction in directions {
            if let data = defaults.object(forKey: Self.key(direction)) as? Data {
                records[direction] = try? PropertyListDecoder().decode([String: Entry].self, from: data)
            }
        }
    }

    private static func key(_ direction: AudioDirection) -> String {
        "devices.history.\(direction.rawValue)"
    }

    private func store(_ entries: [String: Entry], for direction: AudioDirection) {
        guard entries != (records[direction] ?? [:]) else { return }
        let key = Self.key(direction)
        if entries.isEmpty {
            defaults.removeObject(forKey: key)
        } else {
            defaults.set(try? PropertyListEncoder().encode(entries), forKey: key)
        }
        records[direction] = entries
    }

    /// A failed read is not a disconnect. Only reconcile complete inventories.
    func observe(_ devices: [AudioDevice], for direction: AudioDirection, pins: Set<String>) {
        let instant = date()
        let previous = present[direction] ?? []
        let current = Set(devices.map(\.id))
        var entries = records[direction] ?? [:]
        for device in devices where device.isConnected {
            // Do not rewrite preferences on every default-device notification.
            if let saved = entries[device.id], previous.contains(device.id),
                saved.name == device.name, saved.symbol == device.symbol,
                abs(instant.timeIntervalSince(saved.lastSeen)) < 3_600
            {
                continue
            }
            entries[device.id] = Entry(name: device.name, symbol: device.symbol, lastSeen: instant)
        }
        // The first snapshot after sleep can be much later than a physical disconnect.
        // Only a successful observation of a connected endpoint establishes its last seen date.
        if present[direction] != current { present[direction] = current }
        if retentionDays > 0 {
            let cutoff = instant.addingTimeInterval(-Double(retentionDays) * 86_400)
            entries = entries.filter {
                current.contains($0.key) || pins.contains($0.key) || $0.value.lastSeen >= cutoff
            }
        }
        store(entries, for: direction)
    }

    func remembered(_ id: String, for direction: AudioDirection) -> AudioDevice? {
        guard let entry = records[direction]?[id] else { return nil }
        return AudioDevice(id: id, name: entry.name, symbol: entry.symbol, isConnected: false)
    }

    func isPresent(_ id: String, for direction: AudioDirection) -> Bool {
        present[direction]?.contains(id) == true
    }

    func lastSeen(_ id: String, for direction: AudioDirection) -> Date? {
        records[direction]?[id]?.lastSeen
    }

    func offline(_ direction: AudioDirection, pins: Set<String>, olderThan days: Int = 0) -> [AudioDevice] {
        guard let current = present[direction], let entries = records[direction] else { return [] }
        let cutoff = date().addingTimeInterval(-Double(days) * 86_400)
        return entries.filter {
            !current.contains($0.key) && !pins.contains($0.key) && (days == 0 || $0.value.lastSeen < cutoff)
        }.sorted {
            if $0.value.lastSeen != $1.value.lastSeen { return $0.value.lastSeen > $1.value.lastSeen }
            return $0.key < $1.key
        }.map { AudioDevice(id: $0.key, name: $0.value.name, symbol: $0.value.symbol, isConnected: false) }
    }

    func remove(_ keys: Set<DeviceKey>) {
        for direction in Set(keys.map(\.direction)) {
            guard var entries = records[direction] else { continue }
            for key in keys where key.direction == direction { entries[key.id] = nil }
            store(entries, for: direction)
        }
    }

    func reset(_ directions: [AudioDirection]) {
        for direction in directions { defaults.removeObject(forKey: Self.key(direction)) }
        records.removeAll()
        present.removeAll()
        retentionDays = Self.defaultDays
    }
}
