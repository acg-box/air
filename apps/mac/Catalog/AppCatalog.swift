import AppKit

struct CatalogApp: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let aliases: [String]
    let url: URL
    let bundleID: String?
    let isRunning: Bool
    var pinyin: [String] = []
}

@MainActor
final class AppCatalog: NSObject {
    private(set) var applications: [CatalogApp] = []
    var onChange: (() -> Void)?

    private var changes: NSMetadataQuery?
    private var scan: Task<Void, Never>?
    private var debounce: Task<Void, Never>?

    isolated deinit { stop() }

    func start() {
        guard changes == nil else { return }
        refresh()

        // Spotlight supplies change notifications. A direct scan also finds unindexed apps.
        let query = NSMetadataQuery()
        query.operationQueue = .main
        query.searchScopes = AppInventory.locations.filter { $0.pathExtension != "app" }
        query.predicate = NSPredicate(
            format: "%K == %@", NSMetadataItemContentTypeKey,
            "com.apple.application-bundle")
        NotificationCenter.default.addObserver(
            self, selector: #selector(scheduleRefresh),
            name: .NSMetadataQueryDidUpdate, object: query)
        changes = query
        query.start()

        let center = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didWakeNotification,
        ] {
            center.addObserver(self, selector: #selector(scheduleRefresh), name: name, object: nil)
        }
    }

    func refresh() {
        debounce?.cancel()
        scan?.cancel()
        let running = NSWorkspace.shared.runningApplications
        let ids = Set(running.compactMap(\.bundleIdentifier))
        let foreground = running.filter { $0.activationPolicy == .regular }.compactMap(\.bundleURL)
        scan = Task { [weak self] in
            let apps = await AppInventory.collect(foreground: foreground, runningIDs: ids)
            guard !Task.isCancelled, let self, applications != apps else { return }
            applications = apps
            onChange?()
        }
    }

    func stop() {
        debounce?.cancel()
        scan?.cancel()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        changes?.stop()
        changes = nil
    }

    static func launch(_ app: CatalogApp) async throws {
        _ = try await NSWorkspace.shared.openApplication(at: app.url, configuration: .init())
    }

    @objc private func scheduleRefresh(_ notification: Notification) {
        debounce?.cancel()
        debounce = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(180))
                self?.refresh()
            } catch {}
        }
    }
}

enum AppInventory {
    static let locations = [
        URL(filePath: "/System/Applications"),
        URL(filePath: "/Applications"),
        URL.homeDirectory.appending(path: "Applications"),
        URL(filePath: "/System/Library/CoreServices/Applications"),
        URL(filePath: "/System/Library/CoreServices/Finder.app"),
        URL(filePath: "/System/Cryptexes/App/System/Applications"),
        URL.homeDirectory.appending(path: ".nix-profile/Applications"),
        URL(filePath: "/run/current-system/sw/Applications"),
    ]

    @concurrent static func collect(foreground: [URL], runningIDs: Set<String>) async -> [CatalogApp] {
        scan(roots: locations, foreground: foreground, runningIDs: runningIDs)
    }

    static func scan(
        roots: [URL], foreground: [URL] = [], runningIDs: Set<String> = []
    ) -> [CatalogApp] {
        var apps = [String: CatalogApp]()
        let active = Set(foreground.map { $0.resolvingSymlinksInPath().path })
        let (installed, links) = candidates(in: roots)
        for url in installed + foreground {
            if Task.isCancelled { return [] }
            guard let bundle = Bundle(url: url), bundle.executableURL != nil else { continue }
            let background = bundle.object(forInfoDictionaryKey: "LSBackgroundOnly")
            if background as? Bool == true || (background as? NSString)?.boolValue == true { continue }

            let identifier = bundle.bundleIdentifier
            if let identifier, identifier == Bundle.main.bundleIdentifier { continue }
            let path = url.resolvingSymlinksInPath().path
            let id = identifier ?? path
            if let previous = apps[id],
                !active.contains(path) || active.contains(previous.url.resolvingSymlinksInPath().path)
            {
                continue
            }
            let stem = url.deletingPathExtension().lastPathComponent
            let display = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            let name = display.flatMap { $0.isEmpty ? nil : $0 } ?? stem
            let labels = aliases(for: bundle, name: name, stem: stem, links: links[path] ?? [])
            apps[id] = CatalogApp(
                id: id, name: name, aliases: labels.names,
                url: url, bundleID: identifier, isRunning: runningIDs.contains(id) || active.contains(path),
                pinyin: labels.pinyin)
        }
        return apps.values.sorted {
            if $0.name == $1.name { return $0.id < $1.id }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private static func candidates(in roots: [URL]) -> ([URL], [String: Set<String>]) {
        let keys: [URLResourceKey] = [
            .isAliasFileKey, .isDirectoryKey, .isPackageKey, .isHiddenKey,
            .isSymbolicLinkKey,
        ]
        let attributes = Set(keys)
        var links = [String: Set<String>]()
        var apps = roots.filter { $0.pathExtension == "app" }
        var folders = roots.filter { $0.pathExtension != "app" }
        var visited = Set<String>()
        // Visit top-level installs before nested copies. Never descend into an app's helpers.
        for _ in 0..<5 {
            var next = [URL]()
            for folder in folders {
                if Task.isCancelled { return ([], [:]) }
                guard visited.insert(folder.resolvingSymlinksInPath().path).inserted,
                    let children = try? FileManager.default.contentsOfDirectory(
                        at: folder,
                        includingPropertiesForKeys: keys)
                else { continue }
                for child in children.sorted(by: { $0.path < $1.path }) {
                    guard !child.lastPathComponent.hasPrefix("."),
                        let info = try? child.resourceValues(forKeys: attributes),
                        info.isHidden != true || info.isSymbolicLink == true
                    else { continue }
                    // Safari can be a hidden symlink. Nix can supply links or Finder aliases.
                    if info.isAliasFile == true {
                        guard
                            let target = try? URL(
                                resolvingAliasFileAt: child,
                                options: [.withoutUI, .withoutMounting])
                        else { continue }
                        if target.pathExtension.lowercased() == "app" {
                            let stem = child.deletingPathExtension().lastPathComponent
                            links[target.resolvingSymlinksInPath().path, default: []].insert(stem)
                            apps.append(info.isSymbolicLink == true ? child : target)
                        } else if target.lastPathComponent == "Applications" {
                            next.append(target)
                        }
                    } else if child.pathExtension.lowercased() == "app" {
                        apps.append(child)
                    } else if info.isDirectory == true, info.isPackage != true {
                        next.append(child)
                    }
                }
            }
            folders = next
        }
        return (apps, links)
    }

    private static func aliases(
        for bundle: Bundle, name: String, stem: String, links: Set<String>
    ) -> (names: [String], pinyin: [String]) {
        var names = links.union([name, stem])
        if let short = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String,
            !short.isEmpty
        {
            names.insert(short)
        }
        for locale in ["en", "zh-Hans", "zh-Hant"] {
            for key in ["CFBundleDisplayName", "CFBundleName"] {
                let label = bundle.localizedString(
                    forKey: key, value: nil, table: "InfoPlist",
                    localizations: [Locale.Language(identifier: locale)])
                if label != key, !label.isEmpty { names.insert(label) }
            }
        }
        var pinyin = Set<String>()
        for label in names where label.unicodeScalars.contains(where: { $0.properties.isIdeographic }) {
            // ICU reads 乐 as lè even in the name of the Music app.
            let pronunciation = label == "音乐" || label == "音樂" ? "yin yue" : label
            guard let latin = pronunciation.applyingTransform(.mandarinToLatin, reverse: false)
            else { continue }
            let words = latin.folding(
                options: [.diacriticInsensitive, .caseInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            ).split(whereSeparator: \.isWhitespace)
            if !words.isEmpty { pinyin.insert(words.joined()) }
            if words.count > 1 { pinyin.insert(String(words.compactMap(\.first))) }
        }
        pinyin.subtract(names)
        names.remove(name)
        return (names.sorted(), pinyin.sorted())
    }
}
