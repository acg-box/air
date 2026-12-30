import AppKit
import Carbon.HIToolbox
import Observation

extension ClipboardEntry.Kind {
    fileprivate var captureKey: String { "clipboard.capture.\(rawValue)" }
    fileprivate var daysKey: String { "clipboard.days.\(rawValue)" }
    fileprivate var defaultDays: Int { self == .text ? 30 : 7 }
}

@MainActor @Observable
final class ClipboardHistory {
    enum RestoreResult { case copied, pasting, needsPermission }

    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored var onThumbnails: (() -> Void)?
    @ObservationIgnored var onPasteFallback: ((PasteMenu.Failure) -> Void)?
    private let store: ClipboardStore
    private let defaults: UserDefaults
    private let board: NSPasteboard
    private let imageDecoder = ImageDecoder()
    private let thumbnails = NSCache<NSNumber, NSImage>()
    @ObservationIgnored private var pending: [Int64] = []
    @ObservationIgnored private var deletions: [(id: Int64, item: ClipboardStore.Deletion)] = []
    var deletionCount: Int { deletions.count }
    var canUndoDelete: Bool { deletionCount > 0 }
    @ObservationIgnored private var loading = false
    @ObservationIgnored private var failedImages: Set<Int64> = []
    @ObservationIgnored private var trimRevision = 0
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var retention: Timer?
    @ObservationIgnored private var appSwitch: NotificationCenter.ObservationToken?
    @ObservationIgnored private var lastChange = 0
    @ObservationIgnored private var pasteTask: Task<Void, Never>?
    @ObservationIgnored private var awaitingContents = false
    @ObservationIgnored private var nextTrim = Date.distantPast
    private(set) var isRunning = false
    private(set) var count = 0
    private(set) var prefersBackgroundSearch = false
    private(set) var accessBehavior: NSPasteboard.AccessBehavior = .default
    private var issue: ClipboardError?

    var statusMessage: String? {
        if isRunning, !isPaused, accessBehavior == .ask || accessBehavior == .alwaysDeny {
            return tr("In System Settings, set Air’s pasteboard access to Always Allow.")
        }
        return issue?.localizedDescription
    }

    var isPaused: Bool {
        didSet {
            guard isPaused != oldValue else { return }
            defaults.set(isPaused, forKey: "clipboard.paused")
            if isRunning { skipCurrent() }
            onChange?()
        }
    }

    var excludedBundleIDs: Set<String> {
        didSet {
            defaults.set(excludedBundleIDs.sorted(), forKey: "clipboard.excluded")
            if isRunning { skipCurrent() }
        }
    }

    private var enabledKinds: Set<ClipboardEntry.Kind> = []
    private var days: [ClipboardEntry.Kind: Int] = [:]

    var hasEnabledTypes: Bool { !enabledKinds.isEmpty }

    func captures(_ kind: ClipboardEntry.Kind) -> Bool {
        enabledKinds.contains(kind)
    }

    func setCapture(_ enabled: Bool, for kind: ClipboardEntry.Kind) {
        guard captures(kind) != enabled else { return }
        if enabled { enabledKinds.insert(kind) } else { enabledKinds.remove(kind) }
        defaults.set(enabled, forKey: kind.captureKey)
        if isRunning { skipCurrent() }
        onChange?()
    }

    func retentionDays(for kind: ClipboardEntry.Kind) -> Int {
        days[kind] ?? kind.defaultDays
    }

    func setRetentionDays(_ value: Int, for kind: ClipboardEntry.Kind) {
        let limit = min(max(0, value), 3_650)
        guard limit != retentionDays(for: kind) else { return }
        days[kind] = limit
        defaults.set(limit, forKey: kind.daysKey)
        prune()
    }

    private var itemLimit: Int
    var maxItems: Int {
        get { itemLimit }
        set {
            itemLimit = min(max(1, newValue), 50_000)
            defaults.set(itemLimit, forKey: "clipboard.maxItems")
            prune()
        }
    }

    init(
        directory: URL? = nil, defaults: UserDefaults = .standard,
        pasteboard: NSPasteboard = .general
    ) throws {
        self.defaults = defaults
        board = pasteboard
        let folder = directory ?? URL.applicationSupportDirectory.appending(path: "Air/Clipboard")
        store = try ClipboardStore(directory: folder)
        isPaused = defaults.bool(forKey: "clipboard.paused")
        excludedBundleIDs = Set(defaults.stringArray(forKey: "clipboard.excluded") ?? [])
        let savedLimit = defaults.object(forKey: "clipboard.maxItems") as? Int ?? 5_000
        itemLimit = min(max(1, savedLimit), 50_000)
        // The old 30-day default was implicit. Resolve the new defaults before the
        // first trim so a later launch cannot mistake a new history for a legacy one.
        var sharedDays = defaults.object(forKey: "clipboard.days") as? Int
        if sharedDays == nil,
            ClipboardEntry.Kind.allCases.allSatisfy({ defaults.object(forKey: $0.daysKey) == nil }),
            try store.statistics().count > 0
        {
            sharedDays = 30
        }
        for kind in ClipboardEntry.Kind.allCases {
            if defaults.object(forKey: kind.captureKey) as? Bool ?? true { enabledKinds.insert(kind) }
            let savedDays = defaults.object(forKey: kind.daysKey) as? Int
            let limit = min(max(0, savedDays ?? sharedDays ?? kind.defaultDays), 3_650)
            days[kind] = limit
            if savedDays == nil { defaults.set(limit, forKey: kind.daysKey) }
        }
        thumbnails.countLimit = 100
        try store.trim(to: limits(at: .now))
        try refresh()
        nextTrim = Date.now.addingTimeInterval(3_600)
        // Recording can be off for months. Expiry does not require clipboard access.
        let retention = Timer(timeInterval: 3_600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.expire() }
        }
        retention.tolerance = 60
        RunLoop.main.add(retention, forMode: .common)
        self.retention = retention
    }

    isolated deinit {
        pasteTask?.cancel()
        timer?.invalidate()
        retention?.invalidate()
    }

    func expire(at date: Date = .now) {
        if date >= nextTrim, count > 0, days.values.contains(where: { $0 > 0 }) { prune(at: date) }
    }

    /// Never import the current clipboard at startup or on resume.
    func start() {
        guard !isRunning else { return }
        isRunning = true
        skipCurrent()
        accessBehavior = board.accessBehavior
        if board.name == .general {
            // A copy followed by a quick app switch must still honor the source's exclusion.
            appSwitch = NSWorkspace.shared.notificationCenter.addObserver(
                of: NSWorkspace.self, for: .didDeactivateApplication
            ) { [weak self] message in
                guard let self, self.isRunning, !self.isPaused else { return }
                self.poll(front: message.application)
            }
        }
        let timer = Timer(timeInterval: 0.3, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            MainActor.assumeIsolated { self.poll() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        onChange?()
    }

    func stop() {
        cancelPaste()
        guard isRunning else { return }
        timer?.invalidate()
        timer = nil
        appSwitch = nil
        isRunning = false
        onChange?()
    }

    func refreshAccess() {
        let current = board.accessBehavior
        guard current != accessBehavior else { return }
        accessBehavior = current
        onChange?()
    }

    private func limits(at now: Date) -> ClipboardStore.Limits {
        let cutoffs = days.compactMapValues {
            $0 == 0 ? nil : now.addingTimeInterval(-Double($0) * 86_400)
        }
        return .init(cutoffs: cutoffs, maxItems: maxItems)
    }

    private func prune(at date: Date = .now) {
        nextTrim = date.addingTimeInterval(3_600)
        do {
            try store.trim(to: limits(at: date))
            try refresh()
        } catch { report(error) }
    }

    private func refresh() throws {
        revision &+= 1
        if trimRevision != store.trimRevision {
            trimRevision = store.trimRevision
            clearThumbnails()
        }
        let totals = try store.statistics()
        count = totals.count
        prefersBackgroundSearch = totals.bytes >= 8 << 20 || count >= 10_000
        issue = nil
        onChange?()
    }

    private func report(_ error: Error) {
        let problem = error as? ClipboardError ?? .storage
        guard issue != problem else { return }
        issue = problem
        onChange?()
    }

    private func skipCurrent() {
        lastChange = board.changeCount
        awaitingContents = false
    }

    /// Changes that occur while a provider fulfills a lazy item invalidate the entire snapshot.
    func poll(at date: Date = .now, front: NSRunningApplication? = nil) {
        guard isRunning else { return }
        expire(at: date)
        guard !isPaused, hasEnabledTypes else { return }
        let change = board.changeCount
        let retry = change == lastChange
        guard !retry || awaitingContents else { return }
        awaitingContents = false
        lastChange = change
        refreshAccess()
        guard accessBehavior == .alwaysAllow || accessBehavior == .default else { return }
        defer { refreshAccess() }
        let current = board.name == .general ? NSWorkspace.shared.frontmostApplication : nil
        let app = front ?? current
        let frontID = app?.bundleIdentifier ?? ""
        guard !ClipboardContent.excluded(frontID, by: excludedBundleIDs),
            !ClipboardContent.excluded(current?.bundleIdentifier ?? "", by: excludedBundleIDs)
        else { return }
        guard let items = board.pasteboardItems, !items.isEmpty else {
            // clearContents changes the count. A later write by the same owner does
            // not. Retry once if a poll landed between these two operations.
            awaitingContents = !retry
            return
        }
        do {
            guard
                let (content, bundle) = try ClipboardContent.read(
                    from: board, items: items, enabled: enabledKinds,
                    exclusions: excludedBundleIDs, frontID: frontID
                ), board.changeCount == change, isRunning, !isPaused, lastChange == change,
                captures(ClipboardContent.kind(for: content.type))
            else { return }
            let name = bundle == app?.bundleIdentifier ? app?.localizedName ?? bundle : bundle
            try store.save(content, app: name, bundle: bundle, at: date, limits: limits(at: date))
            try refresh()
        } catch { report(error) }
    }

    func search(_ query: String, limit: Int = 100, offset: Int = 0) -> [ClipboardEntry] {
        expire()
        do { return try store.search(query, limit: limit, offset: offset) } catch {
            report(error)
            return []
        }
    }

    func searchAsync(_ query: String, limit: Int = 100, offset: Int = 0) async -> [ClipboardEntry] {
        expire()
        do {
            return try await readLatest { try await $0.search(query, limit: limit, offset: offset) }
        } catch is CancellationError {
            return []
        } catch {
            if !Task.isCancelled { report(error) }
            return []
        }
    }

    func fullText(_ id: Int64) throws -> String? {
        try store.read(id).content.text
    }

    func loadFullText(_ id: Int64) async -> String? {
        try? await readLatest { try await $0.fullText(id) }
    }

    // A writer can interrupt a read even if the write later fails. Retry the
    // current query, but never publish a result from before a change.
    func readLatest<Value: Sendable>(_ fetch: @MainActor (ClipboardStore.Reader) async throws -> Value)
        async throws -> Value
    {
        while !Task.isCancelled {
            let start = revision
            do {
                let value = try await fetch(store.reader)
                if start == revision && !Task.isCancelled { return value }
            } catch is CancellationError {
                continue
            }
        }
        throw CancellationError()
    }

    // Decode one image at a time without holding the database lock or delaying searches.
    private actor ImageDecoder {
        func decode(
            _ id: Int64, from reader: ClipboardStore.Reader, maxPixelSize: Int
        ) async throws -> CGImage? {
            let content = try await reader.content(id)
            try Task.checkCancellation()
            return content.thumbnail(maxPixelSize: maxPixelSize)
        }
    }

    private func loadImage(_ id: Int64, maxPixelSize: Int) async -> NSImage? {
        let image = try? await readLatest { reader in
            try await imageDecoder.decode(id, from: reader, maxPixelSize: maxPixelSize)
        }
        guard let image else { return nil }
        // Keep the decoded pixels. A resolution-independent NSImage can advertise
        // a synthesized 2× representation even when no more detail is available.
        let bitmap = NSBitmapImageRep(cgImage: image)
        let result = NSImage(size: bitmap.size)
        result.addRepresentation(bitmap)
        return result
    }

    // The reading pane is about 350 points wide. Keep the Retina preview only in that pane.
    func loadImagePreview(_ id: Int64) async -> NSImage? {
        await loadImage(id, maxPixelSize: 768)
    }

    /// Call only for visible rows. A pending request uses an ordinary image icon in the list.
    func thumbnail(_ id: Int64) -> NSImage? {
        if let image = thumbnails.object(forKey: NSNumber(value: id)) { return image }
        guard pending.count < 24, !failedImages.contains(id), !pending.contains(id)
        else { return nil }
        pending.append(id)
        if !loading {
            loading = true
            Task(priority: .utility) { [weak self] in await self?.loadThumbnails() }
        }
        return nil
    }

    private func loadThumbnails() async {
        defer { loading = false }
        var notifyAfter = Date.now.addingTimeInterval(0.1)
        while let id = pending.first {
            let image = await loadImage(id, maxPixelSize: 128)
            // A delete or a clear can cancel the request during decoding.
            guard pending.first == id else { continue }
            pending.removeFirst()
            if let image {
                thumbnails.setObject(image, forKey: NSNumber(value: id))
            } else {
                failedImages.insert(id)
            }
            if pending.isEmpty || Date.now >= notifyAfter {
                notifyAfter = Date.now.addingTimeInterval(0.1)
                onThumbnails?()
            }
        }
    }

    func togglePin(_ id: Int64) throws {
        let now = Date.now
        try store.togglePin(id, limits: limits(at: now), at: now)
        try refresh()
    }

    func delete(_ id: Int64) throws {
        deletions.append((id, try store.delete(id)))
        // The task retains the ID only. Clearing the search releases all deleted payloads.
        while deletions.count > 20 || deletions.reduce(0, { $0 + $1.item.content.data.count }) > 32 << 20 {
            deletions.removeFirst()
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard let self, let index = self.deletions.firstIndex(where: { $0.id == id }) else { return }
            self.deletions.remove(at: index)
            self.onChange?()
        }
        thumbnails.removeObject(forKey: NSNumber(value: id))
        pending.removeAll { $0 == id }
        failedImages.remove(id)
        try refresh()
    }

    func undoDelete() throws {
        guard let deleted = deletions.last?.item else { return }
        try store.save(
            deleted.content, app: deleted.app, bundle: deleted.bundle, at: deleted.copied,
            limits: limits(at: .now), restoringPin: deleted.pinned)
        deletions.removeLast()
        try refresh()
    }

    func discardDeletion() { deletions.removeAll() }

    private func clearThumbnails() {
        thumbnails.removeAllObjects()
        pending.removeAll()
        failedImages.removeAll()
    }

    func clear(includingPinned: Bool = false) throws {
        try store.clear(includingPinned: includingPinned)
        discardDeletion()
        clearThumbnails()
        if isRunning { skipCurrent() }
        try refresh()
    }

    func cancelPaste() {
        pasteTask?.cancel()
        pasteTask = nil
    }

    /// Dismiss the panel first. Send the paste command only to the intended active process,
    /// and only if the item still owns the pasteboard at delivery time.
    @discardableResult
    func restore(_ id: Int64, pasteTo target: NSRunningApplication? = nil) throws -> RestoreResult {
        cancelPaste()
        let (content, bundle) = try store.read(id)
        let change = try content.write(to: board, source: bundle)
        lastChange = change
        awaitingContents = false
        guard board.name == .general, let target, !target.isTerminated,
            target != .current
        else { return .copied }
        guard PasteAccess.forTarget(target) != .unavailable else { return .needsPermission }
        if !target.isActive {
            guard NSRunningApplication.current.isActive, target.activate(options: [])
            else { return .copied }
        }
        pasteTask = Task { @MainActor [weak self] in
            var failure: PasteMenu.Failure? = .unavailable
            defer {
                if !Task.isCancelled, let self {
                    self.pasteTask = nil
                    if let failure, self.board.changeCount == change { self.onPasteFallback?(failure) }
                }
            }
            for _ in 0..<12 {
                try? await Task.sleep(for: .milliseconds(25))
                guard !Task.isCancelled, let self, self.board.changeCount == change, !target.isTerminated
                else { return }
                let active = NSWorkspace.shared.frontmostApplication
                if active == .current || active == nil { continue }
                guard active == target, target.isActive else { return }
                let access = PasteAccess.forTarget(target)
                if access == .selectedApps {
                    failure = await PasteMenu.press(in: target.processIdentifier) {
                        self.board.changeCount == change && !target.isTerminated && target.isActive
                            && NSWorkspace.shared.frontmostApplication == target
                            && PasteAccess.forTarget(target) == .selectedApps
                    }
                    return
                }
                guard access == .keyboard,
                    let source = CGEventSource(stateID: .privateState),
                    let down = CGEvent(
                        keyboardEventSource: source,
                        virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
                    let up = CGEvent(
                        keyboardEventSource: source,
                        virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false),
                    self.board.changeCount == change, target.isActive,
                    NSWorkspace.shared.frontmostApplication == target
                else { return }
                down.flags = .maskCommand
                up.flags = .maskCommand
                down.postToPid(target.processIdentifier)
                up.postToPid(target.processIdentifier)
                failure = nil
                return
            }
        }
        return .pasting
    }
}
