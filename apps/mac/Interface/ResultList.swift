import AppKit

// Native Shell delivers actions on its engine thread. Discard an old action if
// the panel closed or a more recent query replaced the list.
private func openResult(_ generation: UInt64, _ index: UInt32, _ reveal: Bool) {
    Task { @MainActor in
        guard let list = ResultList.live, list.generation == generation else { return }
        list.onOpen?(Int(index), reveal ? .reveal : .run)
    }
}

private func setImage(_ raw: UnsafeMutableRawPointer?, _ generation: UInt64, _ index: UInt32) {
    guard let raw else { return }
    let slot = Unmanaged<NSView>.fromOpaque(raw).takeUnretainedValue()
    MainActor.assumeIsolated {
        for child in slot.subviews { child.removeFromSuperview() }
        guard let list = ResultList.live, list.generation == generation,
            let icon = list.artwork?(Int(index))
        else { return }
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
            image.image = picture
            if picture.isTemplate { list.registerSymbol(image, row: Int(index)) }
            image.wantsLayer = true
            image.layer?.cornerRadius = 5
            image.layer?.masksToBounds = true
        }
        image.frame = slot.bounds
        image.autoresizingMask = [.width, .height]
        slot.addSubview(image)
    }
}

@MainActor final class ResultList {
    private struct Line: Encodable {
        let title: String
        let detail: String
        let badge: String
        let key: String
        let enabled: Bool
        let canReveal: Bool
    }

    private struct Frame: Encodable {
        let generation: UInt64
        let rows: [Line]?
        let selected: Int
        let top: Int?
        let dark: Bool
        let contrast: Bool
        let palette: LauncherPalette?
    }

    fileprivate static weak var live: ResultList?
    fileprivate private(set) var generation: UInt64 = 0
    private var owner: UnsafeMutableRawPointer?
    private let icons = NSCache<NSURL, NSImage>()
    var artwork: ((Int) -> Artwork?)?
    var onOpen: ((Int, Operation) -> Void)?
    private let symbols = NSHashTable<NSImageView>.weakObjects()
    private var selected = 0
    private var ink: LauncherInk?
    let view: NSView

    init() {
        var raw: UnsafeMutableRawPointer?
        owner = air_create(openResult, setImage, &raw)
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

    func invalidateFileIcons() {
        icons.removeAllObjects()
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

    func display(_ items: [ResultItem]?, selected: Int, top: Int?) {
        guard let owner else { return }
        if items != nil {
            generation &+= 1
            symbols.removeAllObjects()
        }
        if self.selected != selected {
            self.selected = selected
            for symbol in symbols.allObjects { tint(symbol) }
        }
        let dark = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let lines = items?.enumerated().map { index, item in
            let enabled = if case .none = item.action { false } else { true }
            let shortcut = index < 9 && enabled ? "⌘\(index + 1)" : ""
            return Line(
                title: String(item.title.prefix(220)), detail: String(item.detail.prefix(180)),
                badge: item.badge, key: item.key.isEmpty ? shortcut : item.key, enabled: enabled,
                canReveal: item.canReveal)
        }
        let frame = Frame(
            generation: generation, rows: lines, selected: selected, top: top,
            dark: dark, contrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast,
            palette: ink?.palette)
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
