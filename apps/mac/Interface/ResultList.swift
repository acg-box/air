import AppKit

// Native Shell delivers actions on its engine thread. Discard an old action if
// the panel closed or a more recent query replaced the list.
private func openResult(_ generation: UInt64, _ index: UInt32) {
    Task { @MainActor in
        guard let list = ResultList.live, list.generation == generation else { return }
        list.onOpen?(Int(index))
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
        case .symbol(let name, let color):
            let configuration = NSImage.SymbolConfiguration(pointSize: 21, weight: .medium)
                .applying(.init(hierarchicalColor: color))
            image.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration)
            image.contentTintColor = color
            image.imageScaling = .scaleProportionallyDown
        case .picture(let picture):
            image.image = picture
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
    }

    private struct Frame: Encodable {
        let generation: UInt64
        let rows: [Line]?
        let selected: Int
        let top: Int?
        let dark: Bool
        let contrast: Bool
    }

    fileprivate static weak var live: ResultList?
    fileprivate private(set) var generation: UInt64 = 0
    private var owner: UnsafeMutableRawPointer?
    private let icons = NSCache<NSURL, NSImage>()
    var artwork: ((Int) -> Artwork?)?
    var onOpen: ((Int) -> Void)?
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

    func display(_ items: [ResultItem]?, selected: Int, top: Int?) {
        guard let owner else { return }
        if items != nil { generation &+= 1 }
        let dark = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let lines = items?.enumerated().map { index, item in
            let enabled = if case .none = item.action { false } else { true }
            let shortcut = index < 9 && enabled ? "⌘\(index + 1)" : ""
            return Line(
                title: String(item.title.prefix(220)), detail: String(item.detail.prefix(180)),
                badge: item.badge, key: item.key.isEmpty ? shortcut : item.key, enabled: enabled)
        }
        let frame = Frame(
            generation: generation, rows: lines, selected: selected, top: top,
            dark: dark, contrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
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
