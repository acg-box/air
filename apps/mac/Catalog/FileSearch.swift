import AppKit

/// One request at a time. Plain terms search Spotlight file names in the user's home.
/// An explicit path also works outside the home folder and without Spotlight.
@MainActor
final class FileSearch {
    private var task: Task<Void, Never>?
    private var query: NSMetadataQuery?
    private var results: (([URL]) -> Void)?
    private var observer: NSObjectProtocol?
    private var request: UUID?
    private var lastResults: [URL]?
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        return queue
    }()

    isolated deinit { cancel() }

    func search(_ query: String, limit: Int = 60, onResults: @escaping ([URL]) -> Void) {
        cancel()
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains("\0"), limit > 0 else {
            onResults([])
            return
        }
        let count = min(limit, 500)
        task = Task { [weak self] in
            if text == "~" || text.hasPrefix("~/") || text.hasPrefix("/") || text.hasPrefix("file://") {
                let urls = await FileMatches.atPath(text, limit: count)
                if !Task.isCancelled { onResults(urls) }
            } else {
                do {
                    try await Task.sleep(for: .milliseconds(65))
                    self?.startQuery(text, limit: count, onResults: onResults)
                } catch {}
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        request = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        query?.stop()
        query = nil
        results = nil
        lastResults = nil
    }

    static func open(_ url: URL) throws {
        guard url.isFileURL, NSWorkspace.shared.open(url) else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSURLErrorKey: url])
        }
    }

    static func reveal(_ url: URL) {
        guard url.isFileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func startQuery(_ text: String, limit: Int, onResults: @escaping ([URL]) -> Void) {
        let id = UUID()
        request = id
        results = onResults
        let search = NSMetadataQuery()
        query = search
        search.operationQueue = queue
        search.searchScopes = [NSMetadataQueryUserHomeScope]
        search.predicate = NSPredicate(format: "%K CONTAINS[cd] %@", NSMetadataItemFSNameKey, text)
        search.notificationBatchingInterval = 0.1
        observer = NotificationCenter.default.addObserver(forName: nil, object: search, queue: queue) {
            [weak self] event in
            let finished = event.name == .NSMetadataQueryDidFinishGathering
            guard finished || event.name == .NSMetadataQueryGatheringProgress,
                let query = event.object as? NSMetadataQuery, !query.isStopped
            else { return }
            // Reading metadata can block. Only send resolved URLs to the main actor.
            let hits = FileMatches.gather(query, for: text, limit: limit)
            Task { @MainActor in
                guard let self, self.request == id, let show = self.results else { return }
                guard finished || !hits.isEmpty else { return }
                let publish = hits != self.lastResults
                self.lastResults = hits
                if finished || hits.count == limit { self.cancel() }
                if publish { show(hits) }
            }
        }
        if !search.start() {
            cancel()
            onResults([])
        }
    }
}

enum FileMatches {
    static func gather(_ query: NSMetadataQuery, for term: String, limit: Int) -> [URL] {
        query.disableUpdates()
        defer { query.enableUpdates() }
        let paths = (0..<query.resultCount).lazy.prefix { _ in !query.isStopped }.compactMap { index in
            let item = query.result(at: index) as? NSMetadataItem
            return item?.value(forAttribute: NSMetadataItemPathKey) as? String
        }
        return indexed(paths, for: term, limit: limit)
    }

    static func indexed(_ paths: some Sequence<String>, for term: String, limit: Int) -> [URL] {
        let root = URL.homeDirectory.path + "/"
        var exact = [URL]()
        var prefixes = [URL]()
        var others = [URL]()
        for path in paths {
            guard path.hasPrefix(root), !path.hasPrefix(root + "Library/"),
                !path.contains("/."), !path.contains(".app/")
            else { continue }
            let url = URL(filePath: path, directoryHint: .inferFromPath)
            let name = url.lastPathComponent
            guard let match = name.range(of: term, options: [.caseInsensitive, .diacriticInsensitive])
            else { continue }
            if match == name.startIndex..<name.endIndex {
                exact.append(url)
            } else if match.lowerBound == name.startIndex {
                prefixes.append(url)
            } else {
                others.append(url)
            }
            // Sample extra matches for ranking. Hidden paths must not use the result budget.
            if exact.count + prefixes.count + others.count >= 2 * limit { break }
        }
        return Array((exact + prefixes + others).prefix(limit))
    }

    @concurrent static func atPath(_ text: String, limit: Int) async -> [URL] {
        directory(text, limit: limit)
    }

    static func directory(_ text: String, limit: Int) -> [URL] {
        if text == "~" { return [URL.homeDirectory] }
        let path: String
        if text.hasPrefix("file://") {
            guard let url = URL(string: text), url.isFileURL,
                ["", "localhost"].contains(url.host ?? "")
            else { return [] }
            path = url.path(percentEncoded: false)
        } else if text.hasPrefix("~/") {
            path = URL.homeDirectory.path + text.dropFirst()
        } else {
            path = text
        }
        guard path.hasPrefix("/"), !path.hasPrefix("//"), !path.contains("\0") else { return [] }
        let location = URL(filePath: path, directoryHint: .inferFromPath).standardizedFileURL
        let folder = path.hasSuffix("/") ? location : location.deletingLastPathComponent()
        let prefix = path.hasSuffix("/") ? "" : location.lastPathComponent
        let manager = FileManager.default
        var matches = [URL]()
        var isDirectory: ObjCBool = false
        if manager.fileExists(atPath: location.path, isDirectory: &isDirectory),
            !prefix.isEmpty || isDirectory.boolValue
        {
            matches.append(location)
        }
        let options: FileManager.DirectoryEnumerationOptions =
            prefix.hasPrefix(".") ? [] : [.skipsHiddenFiles]
        if matches.count < limit,
            let children = try? manager.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: [], options: options)
        {
            var siblings = [URL]()
            for child in children {
                if Task.isCancelled { return [] }
                let name = child.lastPathComponent
                guard
                    prefix.isEmpty
                        || name.range(
                            of: prefix,
                            options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
                else { continue }
                if !matches.isEmpty, name.caseInsensitiveCompare(prefix) == .orderedSame { continue }
                siblings.append(child)
            }
            siblings.sort {
                $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }
            matches += siblings.prefix(limit - matches.count)
        }
        return matches
    }
}
