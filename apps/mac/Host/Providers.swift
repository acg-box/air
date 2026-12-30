import AppKit

extension ResultItem {
    @MainActor static func devices(_ audio: AudioController, query: Query) -> [ResultItem] {
        AudioDirection.allCases.filter { query.scope == "audio" || query.scope == $0.rawValue }
            .flatMap { direction in
                let devices = audio.devices(direction)
                let activePin = devices.first { $0.priority != nil && $0.isConnected }
                return devices.filter {
                    query.term.isEmpty || $0.name.localizedStandardContains(query.term)
                }.map { device in
                    let label = direction == .input ? "Input" : "Output"
                    let current = device.isCurrent ? "Current \(label.lowercased())" : label
                    let mode: String
                    if !device.isConnected {
                        mode = "Disconnected"
                    } else if let activePin, device.id != activePin.id {
                        mode = "\(current) · Use & Pin First"
                    } else {
                        mode = current
                    }
                    let pin = device.priority.map { "Pinned · \($0)" } ?? ""
                    return ResultItem(
                        id: direction.rawValue + device.id, title: device.name, detail: mode,
                        badge: pin,
                        icon: .symbol(device.symbol, device.isCurrent ? .systemGreen : .systemBlue),
                        action: .route(direction, device))
                }
            }
    }

    static func processes(_ all: [ProcessEntry], term: String, appsOnly: Bool = false) -> [ResultItem] {
        let pid = Int32(term)
        var exact = [ProcessEntry]()
        var partial = [ProcessEntry]()
        for item in all where !appsOnly || item.isForegroundApp {
            if let pid {
                if item.pid == pid { exact.append(item) }
            } else if term.isEmpty {
                partial.append(item)
            } else if item.name.localizedStandardContains(term) {
                if item.name.localizedCaseInsensitiveCompare(term) == .orderedSame {
                    exact.append(item)
                } else {
                    partial.append(item)
                }
            }
        }
        let matching = exact + partial
        if appsOnly && matching.isEmpty {
            return [
                .note(
                    "No matching app is running",
                    "Type axe and a name or PID to include background processes.", symbol: "app.dashed")
            ]
        }
        return matching.map { item in
            let icon: Artwork = item.appURL.map { .file($0) } ?? .symbol("terminal", .secondaryLabelColor)
            let memory = ByteCountFormatter.string(
                fromByteCount: Int64(clamping: item.memoryBytes), countStyle: .memory)
            return ResultItem(
                id: item.id, title: item.name,
                detail: item.isForegroundApp ? "PID \(item.pid)" : "Background process · PID \(item.pid)",
                badge: memory, icon: icon, action: .process(item))
        }
    }

    @MainActor static func clips(
        _ preferences: Preferences, term: String, limit: Int, entries supplied: [ClipboardEntry]? = nil
    ) -> [ResultItem] {
        guard let history = preferences.history else {
            return [
                .note("Clipboard history is unavailable", preferences.settingsMessage ?? "Open Air Settings.")
            ]
        }
        var items = [ResultItem]()
        if !preferences.clipboardEnabled {
            items.append(
                ResultItem(
                    id: "enable", title: "Turn On Clipboard History",
                    detail:
                        "Save new copies on this Mac. Choose content types and retention in Settings.",
                    icon: .symbol("clipboard.fill", .systemIndigo), action: .enableHistory))
        } else if history.isPaused {
            items.append(
                ResultItem(
                    id: "resume", title: "Resume Clipboard History",
                    detail: "Air isn’t saving new copies.", icon: .symbol("play.fill", .systemBlue),
                    action: .resumeHistory))
        } else if !history.hasEnabledTypes {
            items.append(
                ResultItem(
                    id: "types", title: "Choose Clipboard Content",
                    detail: "Turn on text, images or file links to save new items.",
                    icon: .symbol("clipboard", .systemIndigo), action: .settings(.clipboard)))
        } else if let error = history.statusMessage {
            items.append(
                ResultItem(
                    id: "access", title: "Clipboard Settings", detail: error,
                    icon: .symbol("exclamationmark.triangle", .systemOrange), action: .settings(.clipboard)))
        }
        let entries = supplied ?? history.search(term, limit: limit + 1)
        items += entries.prefix(limit).map { entry in
            let name =
                switch entry.kind {
                case .text: "text.alignleft"
                case .image: "photo"
                case .files: "doc.on.doc"
                }
            return ResultItem(
                id: "clip.\(entry.id)", title: entry.title, detail: entry.subtitle,
                badge: entry.isPinned ? "Pinned" : "", icon: .symbol(name, .systemIndigo),
                action: .clip(entry), preview: entry.text)
        }
        if entries.count > limit {
            items.append(
                ResultItem(
                    id: "more", title: "Show More History", icon: .symbol("ellipsis", .systemBlue),
                    action: .moreHistory))
        }
        if items.isEmpty && history.count == 0 {
            let examples = ClipboardEntry.Kind.allCases.compactMap { kind -> String? in
                guard history.captures(kind) else { return nil }
                return switch kind {
                case .text: "text"
                case .image: "an image"
                case .files: "a file"
                }
            }
            let content = examples.formatted(.list(type: .or).locale(Locale(identifier: "en")))
            items.append(
                .note("No copies yet", "Copy \(content) in another app to see it here.", symbol: "clipboard"))
        }
        return items
    }

    static func time(_ term: String, now: Date = .now) -> [ResultItem] {
        let date: Date
        if term.isEmpty {
            date = now
        } else if let number = Double(term), number.isFinite, abs(number) <= 253_402_300_799_999 {
            date = Date(timeIntervalSince1970: abs(number) >= 100_000_000_000 ? number / 1_000 : number)
        } else if let iso = try? Date(term, strategy: .iso8601) {
            date = iso
        } else {
            return [
                .note(
                    "Enter a Unix timestamp or ISO date",
                    "Use seconds, milliseconds or 2026-01-01T00:00:00Z.", symbol: "clock")
            ]
        }
        let values = [
            (date.formatted(date: .abbreviated, time: .standard), "Local time"),
            (String(Int64(floor(date.timeIntervalSince1970))), "Unix seconds"),
            (String(Int64((date.timeIntervalSince1970 * 1_000).rounded())), "Unix milliseconds"),
            (date.ISO8601Format(), "UTC"),
        ]
        return values.map { value, label in
            ResultItem(
                id: label, title: value, detail: label, icon: .symbol("clock", .systemPurple),
                action: .copy(value))
        }
    }

    static func addresses(_ term: String) -> [ResultItem] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let list else { return [] }
        defer { freeifaddrs(list) }
        var result = [ResultItem]()
        for node in sequence(first: list, next: { $0.pointee.ifa_next }) {
            let network = node.pointee
            guard network.ifa_flags & UInt32(IFF_UP | IFF_LOOPBACK) == IFF_UP,
                let address = network.ifa_addr, address.pointee.sa_family == AF_INET
            else { continue }
            var bytes = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard
                getnameinfo(
                    address, socklen_t(address.pointee.sa_len), &bytes, socklen_t(bytes.count),
                    nil, 0, NI_NUMERICHOST) == 0
            else { continue }
            let ip = String(
                decoding: bytes.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
            let name = String(cString: network.ifa_name)
            guard term.isEmpty || name.localizedStandardContains(term) || ip.contains(term) else { continue }
            result.append(
                ResultItem(
                    id: name + ip, title: ip, detail: name, icon: .symbol("network", .systemTeal),
                    action: .copy(ip)))
        }
        return result
    }
}
