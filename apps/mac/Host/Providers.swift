import AppKit

extension ResultItem {
    @MainActor static func devices(_ audio: AudioController, query: Query) -> [ResultItem] {
        let results = AudioDirection.audio.filter { query.scope == "audio" || query.scope == $0.rawValue }
            .flatMap { direction in
                let devices = audio.devices(direction)
                let activePin = devices.first { $0.priority != nil && $0.isConnected }
                return devices.filter {
                    query.term.isEmpty || $0.name.localizedStandardContains(query.term)
                }.map { device in
                    let label = direction == .input ? tr("Input") : tr("Output")
                    let current =
                        device.isCurrent
                        ? (direction == .input ? tr("Current input") : tr("Current output")) : label
                    let mode: String
                    if !device.isConnected {
                        mode = tr("%@ · %@", label, tr("Disconnected"))
                    } else if let activePin, device.id != activePin.id {
                        mode = tr("%@ · Use & Pin First", current)
                    } else {
                        mode = current
                    }
                    let pin = device.priority.map { tr("Pinned · %@", String($0)) } ?? ""
                    return ResultItem(
                        id: direction.rawValue + device.id, title: device.name, detail: mode,
                        badge: pin, icon: .symbol(device.symbol),
                        action: .route(direction, device))
                }
            }
        guard results.isEmpty else { return results }
        // A failed switch on a live device does not explain a search miss.
        if let message = audio.errorMessage,
            !AudioDirection.audio.contains(where: { audio.devices($0).contains(where: \.isConnected) })
        {
            return [
                ResultItem(
                    id: "audioSettings", title: tr("Device Settings"), detail: message,
                    icon: .symbol("exclamationmark.triangle"), action: .settings(.audio))
            ]
        }
        return query.term.isEmpty ? [.note(tr("No devices connected"), symbol: "waveform")] : []
    }

    static func processes(
        _ all: [ProcessEntry], term: String, appsOnly: Bool = false, processKeyword: String? = nil
    ) -> [ResultItem] {
        let pid = Int32(term)
        var exact = [ProcessEntry]()
        var partial = [ProcessEntry]()
        var backgroundMatch = false
        for item in all {
            let matchesExactly: Bool
            if let pid {
                guard item.pid == pid else { continue }
                matchesExactly = true
            } else if term.isEmpty {
                matchesExactly = false
            } else {
                guard
                    item.name.localizedStandardContains(term) || item.command.localizedStandardContains(term)
                else { continue }
                matchesExactly =
                    item.name.localizedCaseInsensitiveCompare(term) == .orderedSame
                    || item.command.localizedCaseInsensitiveCompare(term) == .orderedSame
            }
            if appsOnly && !item.isForegroundApp {
                backgroundMatch = true
            } else if matchesExactly {
                exact.append(item)
            } else {
                partial.append(item)
            }
        }
        let matching = exact + partial
        if appsOnly && matching.isEmpty {
            // Switching searches must never terminate the first match on the same keypress.
            if backgroundMatch, !term.isEmpty, let processKeyword {
                return [
                    ResultItem(
                        id: "searchProcesses", title: tr("Search processes for “%@”", term),
                        detail: tr("Only background processes match."), key: "↩",
                        icon: .symbol("magnifyingglass"), action: .input(processKeyword + " " + term))
                ]
            }
            return [.note(tr("No matching app is running"), symbol: "app.dashed")]
        }
        return matching.map { item in
            let icon: Artwork = item.appURL.map { .file($0) } ?? .symbol("terminal")
            let memory = ByteCountFormatter.string(
                fromByteCount: Int64(clamping: item.memoryBytes), countStyle: .memory)
            return ResultItem(
                id: item.id, title: item.name,
                detail: item.isForegroundApp
                    ? tr("PID %@", String(item.pid)) : tr("Background process · PID %@", String(item.pid)),
                badge: memory, icon: icon, action: .process(item, force: !appsOnly))
        }
    }

    @MainActor static func clips(
        _ preferences: Preferences, term: String, limit: Int, entries supplied: [ClipboardEntry]? = nil
    ) -> [ResultItem] {
        guard let history = preferences.history else {
            return [
                .note(
                    tr("Clipboard history is unavailable"),
                    preferences.settingsMessage ?? tr("Open Air Settings."))
            ]
        }
        var items = [ResultItem]()
        if !preferences.clipboardEnabled {
            items.append(
                ResultItem(
                    id: "enable", title: tr("Turn On Clipboard History"),
                    detail:
                        tr("Save new copies on this Mac. Choose content types and retention in Settings."),
                    icon: .symbol("clipboard"), action: .enableHistory))
        } else if history.isPaused {
            items.append(
                ResultItem(
                    id: "resume", title: tr("Resume Clipboard History"),
                    detail: tr("Air isn’t saving new copies."), icon: .symbol("play"),
                    action: .resumeHistory))
        } else if !history.hasEnabledTypes {
            items.append(
                ResultItem(
                    id: "types", title: tr("Choose Clipboard Content"),
                    detail: tr("Turn on text, images or file links to save new items."),
                    icon: .symbol("clipboard"), action: .settings(.clipboard)))
        } else if let error = history.statusMessage {
            items.append(
                ResultItem(
                    id: "access",
                    title: history.needsClipboardAccess ? tr("Permissions") : tr("Clipboard Settings"),
                    detail: error, icon: .symbol("exclamationmark.triangle"),
                    action: .settings(history.needsClipboardAccess ? .permissions : .clipboard)))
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
                badge: entry.isPinned ? tr("Pinned") : "", icon: .symbol(name),
                action: .clip(entry), preview: entry.text)
        }
        if entries.count > limit {
            items.append(
                ResultItem(
                    id: "more", title: tr("Show More History"), icon: .symbol("ellipsis"),
                    action: .moreHistory))
        }
        if items.isEmpty && history.count == 0 {
            let examples = ClipboardEntry.Kind.allCases.compactMap { kind -> String? in
                guard history.captures(kind) else { return nil }
                return switch kind {
                case .text: tr("text")
                case .image: tr("an image")
                case .files: tr("a file")
                }
            }
            let content = examples.formatted(.list(type: .or).locale(AirL10n.locale))
            items.append(
                .note(
                    tr("No copies yet"), tr("Copy %@ in another app to see it here.", content),
                    symbol: "clipboard"))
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
                    tr("Enter a Unix timestamp or ISO date"),
                    tr("Use seconds, milliseconds or 2026-01-01T00:00:00Z."), symbol: "clock")
            ]
        }
        let values = [
            (
                date.formatted(
                    .dateTime.locale(AirL10n.locale).year().month().day().hour().minute().second()),
                tr("Local time")
            ),
            (String(Int64(floor(date.timeIntervalSince1970))), tr("Unix seconds")),
            (String(Int64((date.timeIntervalSince1970 * 1_000).rounded())), tr("Unix milliseconds")),
            (date.ISO8601Format(), "UTC"),
        ]
        return values.map { value, label in
            ResultItem(
                id: label, title: value, detail: label, icon: .symbol("clock"),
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
                    id: name + ip, title: ip, detail: name, icon: .symbol("network"),
                    action: .copy(ip)))
        }
        return result
    }
}
