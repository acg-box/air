import AppKit

// Native Shell delivers actions on its engine thread. Discard an old action if
// the panel closed or a more recent query replaced the list.
private func openResult(_ generation: UInt64, _ index: UInt32, _ reveal: Bool) {
    Task { @MainActor in
        ResultList.live?.open(Int(index), generation: generation, reveal: reveal)
    }
}

// Some providers reuse an ID ("web", "answer") as the query changes. Compare
// the action as well, even when the visible part of two titles is identical.
private func sameTarget(_ lhs: ResultItem, _ rhs: ResultItem) -> Bool {
    guard lhs.id == rhs.id else { return false }
    return switch (lhs.action, rhs.action) {
    case (.clip(let a), .clip(let b)): a.id == b.id
    case (.launch(let a), .launch(let b)): a.url == b.url
    case (.process(let a, let forceA), .process(let b, let forceB)): a.id == b.id && forceA == forceB
    case (.file(let a, let revealA), .file(let b, let revealB)): a == b && revealA == revealB
    case (.website(let a), .website(let b)): a == b
    case (.system(let a), .system(let b)): a == b
    case (.settings(let a), .settings(let b)): a == b
    case (.route(let a, let deviceA), .route(let b, let deviceB)): a == b && deviceA.id == deviceB.id
    case (.input(let a), .input(let b)), (.copy(let a), .copy(let b)),
        (.dictionary(let a), .dictionary(let b)):
        a == b
    case (.enableHistory, .enableHistory), (.resumeHistory, .resumeHistory), (.moreHistory, .moreHistory),
        (.none, .none):
        true
    default: false
    }
}

private func selectResult(_ generation: UInt64, _ index: UInt32, _ revision: UInt64, _ afterScroll: Bool) {
    Task { @MainActor in
        guard let list = ResultList.live, list.generation == generation, list.hoverRevision == revision
        else { return }
        list.onSelect?(Int(index), afterScroll)
    }
}

private func setImage(_ raw: UnsafeMutableRawPointer?, _ generation: UInt64, _ index: UInt32) {
    guard let raw else { return }
    let slot = Unmanaged<NSView>.fromOpaque(raw).takeUnretainedValue()
    MainActor.assumeIsolated {
        guard let list = ResultList.live, list.generation == generation else { return }
        for child in slot.subviews { child.removeFromSuperview() }
        guard let icon = list.artwork(Int(index)) else { return }
        // The first icon arrives in the same mount batch as the row labels.
        if list.view.isHidden { list.view.isHidden = false }
        let image = NSImageView()
        image.setAccessibilityElement(false)
        image.imageScaling = .scaleProportionallyUpOrDown
        switch icon {
        case .file(let url):
            image.image = list.fileImage(url)
        case .symbol(let name):
            image.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
                .applying(.preferringMonochrome())
            image.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
            image.imageScaling = .scaleProportionallyDown
            list.registerSymbol(image, row: Int(index))
        case .picture(let picture):
            image.showPicture(picture)
            if picture.isTemplate { list.registerSymbol(image, row: Int(index)) }
        }
        image.frame = slot.bounds
        image.autoresizingMask = [.width, .height]
        slot.addSubview(image)
    }
}

extension NSImageView {
    fileprivate func showPicture(_ picture: NSImage) {
        symbolConfiguration = nil
        contentTintColor = nil
        imageScaling = .scaleProportionallyUpOrDown
        image = picture
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.masksToBounds = true
    }
}

@MainActor final class ResultList {
    private struct Line: Encodable, Equatable {
        let title: String
        let detail: String
        let badge: String
        let key: String
        let enabled: Bool
        let calculation: Bool
        let revealTitle: String?
    }

    private struct Frame: Encodable, Equatable {
        var generation: UInt64
        let rows: [Line]?
        let selected: Int
        let top: Int?
        let dark: Bool
        let contrast: Bool
        let hasActions: Bool
        let alwaysShowScroller: Bool
        let overflow: Bool
        let palette: LauncherPalette?
    }

    fileprivate static weak var live: ResultList?
    private(set) var generation: UInt64 = 0
    private var firstMatchingGeneration: UInt64 = 0
    private var displayed: [ResultItem] = []
    private var prepared: Frame?
    fileprivate private(set) var hoverRevision: UInt64 = 0
    private var owner: UnsafeMutableRawPointer?
    private let icons = NSCache<NSURL, NSImage>()
    var thumbnail: ((Int64) -> NSImage?)?
    var onOpen: ((Int, Operation) -> Void)?
    var onSelect: ((Int, Bool) -> Void)?
    private let symbols = NSHashTable<NSImageView>.weakObjects()
    private(set) var selected = 0
    private var ink: LauncherInk?
    let view: NSView

    init() {
        var raw: UnsafeMutableRawPointer?
        owner = air_create(openResult, selectResult, setImage, &raw)
        guard let raw, owner != nil else { preconditionFailure("Could not create the Native Shell surface.") }
        view = Unmanaged<NSView>.fromOpaque(raw).takeUnretainedValue()
        icons.countLimit = 120
        Self.live = self
    }

    fileprivate func fileImage(_ url: URL) -> NSImage {
        if let image = icons.object(forKey: url as NSURL) { return image }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        icons.setObject(image, forKey: url as NSURL)
        return image
    }

    func cancelHover() {
        guard let owner else { return }
        // A completed hover may already be waiting for the main actor.
        hoverRevision &+= 1
        air_cancel_hover(owner, hoverRevision)
    }

    func open(_ index: Int, generation: UInt64, reveal: Bool) {
        guard generation >= firstMatchingGeneration, generation <= self.generation,
            displayed.indices.contains(index)
        else { return }
        if case .none = displayed[index].action { return }
        cancelHover()
        onOpen?(index, reveal ? .reveal : .run)
    }

    func invalidateFileIcons() {
        icons.removeAllObjects()
    }

    fileprivate func artwork(_ index: Int) -> Artwork? {
        guard displayed.indices.contains(index) else { return nil }
        let item = displayed[index]
        if case .clip(let entry) = item.action, entry.kind == .image, let image = thumbnail?(entry.id) {
            return .picture(image)
        }
        return item.icon
    }

    // A decoded thumbnail replaces its placeholder without invalidating pending row actions.
    func refreshThumbnails() {
        for symbol in symbols.allObjects where symbol.superview != nil {
            guard case .picture(let picture)? = artwork(symbol.tag), !picture.isTemplate else { continue }
            symbols.remove(symbol)
            symbol.showPicture(picture)
        }
    }

    func refreshAppearance(_ ink: LauncherInk) {
        self.ink = ink
        for symbol in symbols.allObjects { tint(symbol) }
    }

    fileprivate func registerSymbol(_ view: NSImageView, row: Int) {
        view.tag = row
        symbols.add(view)
        tint(view)
    }

    private func tint(_ symbol: NSImageView) {
        symbol.contentTintColor = symbol.tag == selected ? ink?.selectedIcon : ink?.idleIcon
    }

    func display(
        _ items: [ResultItem]?, selected: Int, top: Int?, calculation: Bool = false, hasActions: Bool = false,
        viewport: NSRect? = nil, preparing: Bool = false
    ) {
        guard let owner else { return }
        // Submit rows before resizing so Native Shell can mount both in the same layout pass.
        defer {
            if let viewport, viewport != view.frame { view.frame = viewport }
        }
        let dark = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let revealTitle = items == nil ? nil : tr("Show in Finder")
        let lines = items?.enumerated().map { index, item in
            let enabled = if case .none = item.action { false } else { true }
            let offline = if case .route(_, let device) = item.action { !device.isConnected } else { false }
            let shortcut = index < 9 && enabled && !offline ? "⌘\(index + 1)" : ""
            return Line(
                title: String(item.title.prefix(220)), detail: String(item.detail.prefix(180)),
                badge: item.badge, key: item.key.isEmpty ? shortcut : item.key, enabled: enabled,
                calculation: calculation, revealTitle: item.canReveal ? revealTitle : nil)
        }
        let overflow =
            CGFloat(items?.count ?? displayed.count) * air_row_height() > (viewport ?? view.frame).height
        var frame = Frame(
            generation: generation, rows: lines, selected: selected, top: top,
            dark: dark, contrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast,
            hasActions: hasActions,
            alwaysShowScroller: overflow && NSScroller.preferredScrollerStyle == .legacy,
            overflow: overflow,
            palette: ink?.palette)
        if let items {
            let sameTargets = displayed.elementsEqual(items, by: sameTarget)
            if let prepared, sameTargets, prepared == frame {
                if !preparing { self.prepared = nil }
                return
            }
            // A different shortcut must not expose the prepared suggestions.
            if items.isEmpty || preparing || prepared != nil { view.isHidden = true }
            generation &+= 1
            frame.generation = generation
            if preparing || !sameTargets { firstMatchingGeneration = generation }
            displayed = items
            symbols.removeAllObjects()
        }
        prepared = preparing ? frame : nil
        if self.selected != selected {
            let previous = self.selected
            self.selected = selected
            for symbol in symbols.allObjects where symbol.tag == previous || symbol.tag == selected {
                tint(symbol)
            }
        }
        if let data = try? JSONEncoder().encode(frame) {
            _ = air_display(owner, String(decoding: data, as: UTF8.self), dark)
        }
    }

    func stop() {
        view.removeFromSuperview()
        Self.live = nil
        air_destroy(owner)
        owner = nil
    }
}
