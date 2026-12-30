import AppKit
import SwiftUI

struct ReadingPane: View {
    enum Preview {
        case text(String)
        case image(NSImage)
        case loadingImage, imageUnavailable, empty
    }

    typealias Loaded = (id: Int64, text: String?, image: NSImage?)

    var title = ""
    var bodyText: String?
    var query = ""
    var thumbnail: NSImage?
    var imageLabel = tr("Image preview")
    var imageLimit: CGFloat?
    var mounted: (NSTextView) -> Void = { _ in }
    var entryID: Int64?
    var loadText: (@MainActor (Int64) async -> String?)?
    var loadImage: (@MainActor (Int64) async -> NSImage?)?
    @State private var loaded: Loaded?

    func preview(after result: Loaded?) -> Preview {
        let current = result?.id == entryID ? result : nil
        if let image = current?.image ?? thumbnail { return .image(image) }
        if loadImage != nil { return current == nil ? .loadingImage : .imageUnavailable }
        if let text = current?.text ?? bodyText { return .text(text) }
        return .empty
    }

    @concurrent static func firstHit(in text: String, query: String) async -> NSRange? {
        let value = text as NSString
        let words = query.split(maxSplits: 15, whereSeparator: \.isWhitespace).map(String.init)
        let candidates = words.count > 1 ? [words.joined(separator: " ")] + words : words
        for term in candidates {
            if Task.isCancelled { return nil }
            let range = value.range(
                of: term, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                range: NSRange(location: 0, length: value.length), locale: Locale(identifier: "en_US_POSIX"))
            if range.location != NSNotFound { return range }
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty {
                Text(title).lineLimit(2).font(.callout).foregroundStyle(.primary.opacity(0.76))
            }
            switch preview(after: loaded) {
            case .image(let image):
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                    .clipShape(.rect(cornerRadius: 8))
                    // ImageIO can rotate a camera image during decoding.
                    .frame(maxWidth: imageLimit, maxHeight: imageLimit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .accessibilityLabel(imageLabel)
            case .loadingImage:
                ProgressView().controlSize(.small).accessibilityLabel(tr("Loading image preview"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .imageUnavailable:
                Label(tr("Image preview unavailable"), systemImage: "photo")
                    .font(.callout).foregroundStyle(.primary.opacity(0.76))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .text(let text):
                // A previous item can still be animating a page scroll. Keep that
                // scroll and selection local to the item, including its full text.
                PreviewText(text: text, query: query, mounted: mounted).id(entryID)
            case .empty: EmptyView()
            }
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: entryID) {
            loaded = nil
            guard let entryID, loadText != nil || loadImage != nil else { return }
            do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
            let text = await loadText?(entryID)
            let image = await loadImage?(entryID)
            guard !Task.isCancelled else { return }
            loaded = (entryID, text, image)
        }
    }
}

// Use the AppKit responder chain for an exact, selectable substring of a preview.
private struct PreviewText: NSViewRepresentable {
    let text: String
    let query: String
    let mounted: (NSTextView) -> Void

    final class Coordinator {
        var query = ""
        var lookup: Task<Void, Never>?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        coordinator.lookup?.cancel()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        AirScroller.install(on: scroll)
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.isSelectable = true
            view.isRichText = false
            view.drawsBackground = false
            view.textContainer?.lineFragmentPadding = 0
            view.font = .systemFont(ofSize: 13)
            view.textColor = .labelColor
            view.setAccessibilityLabel(tr("Preview"))
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 2
            style.paragraphSpacing = 6
            view.defaultParagraphStyle = style
            mounted(view)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        let state = context.coordinator
        let sameQuery = state.query == query
        guard !sameQuery || view.string != text else { return }
        state.lookup?.cancel()
        state.query = query
        let expanding = sameQuery && !view.string.isEmpty && text.hasPrefix(view.string)
        let selection = view.selectedRange()
        let origin = scroll.contentView.bounds.origin
        view.layoutManager?.allowsNonContiguousLayout = text.utf16.count > 65_536
        view.string = text
        view.textStorage?.removeAttribute(
            .backgroundColor, range: NSRange(location: 0, length: text.utf16.count))
        if expanding {
            view.setSelectedRange(selection)
            scroll.contentView.scroll(to: origin)
        } else {
            view.setSelectedRange(NSRange(location: 0, length: 0))
            view.scrollToBeginningOfDocument(nil)
        }
        guard !query.isEmpty else { return }
        // Highlight without selecting. Command-C still copies the entire item until
        // the user selects a range. Do not undo manual scrolling when a preview grows.
        let jump = !expanding || (selection.length == 0 && origin.y == 0)
        state.lookup = Task { @MainActor [weak view, query, text] in
            guard let hit = await ReadingPane.firstHit(in: text, query: query), !Task.isCancelled, let view
            else { return }
            view.textStorage?.addAttribute(
                .backgroundColor, value: NSColor.systemYellow.withAlphaComponent(0.36), range: hit)
            guard jump, view.selectedRange().length == 0 else { return }
            view.window?.contentView?.layoutSubtreeIfNeeded()
            view.scrollRangeToVisible(hit)
            // The vertical scroller can reduce the line width on the first layout.
            // Check the hit again after the text has wrapped at its final width.
            await Task.yield()
            if !Task.isCancelled && view.selectedRange().length == 0 {
                view.scrollRangeToVisible(hit)
            }
        }
    }

}

private final class Canvas: NSView {
    override var isFlipped: Bool { true }
    var changed: (() -> Void)?
    var glass = LauncherGlass()

    func refreshTint() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        layer?.backgroundColor = glass.background(dark: dark, reduceTransparency: reduced).cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        changed?()
    }
}

@MainActor final class Panel: NSPanel, NSTextFieldDelegate {
    private enum Metrics {
        static let width: CGFloat = 560
        static let row = CGFloat(air_row_height())
        static let header: CGFloat = 48
        static let footer: CGFloat = 32
        // Native Shell insets a row by one point. Leave six points around its highlight.
        static let bottomInset: CGFloat = 5
        static let footerArea = footer + 4
        static let iconCenter: CGFloat = 26
        static let initialRows = 7
    }

    let results = ResultList()
    let search = SearchField()
    private(set) weak var readingText: NSTextView?
    private let canvas = Canvas()
    private let glass = NSGlassEffectView()
    private let resize = PanelResize()
    private var currentSymbol: String?
    private var ink: LauncherInk?
    private let lens = NSImageView()
    private let gear = NSButton()
    private let footer = NSHostingView(rootView: Footer())
    private var footerSelection: String?
    private var footerPress: (generation: UInt64, row: Int)?
    private let preview = NSHostingView(rootView: ReadingPane())
    private let footerRule = NSBox()
    private let previewRule = NSBox()
    var onEdit: ((String) -> Void)?
    var onKey: ((NSEvent) -> Bool)?
    var onSettings: (() -> Void)?
    var onDismiss: (() -> Void)?
    var onAppearance: (() -> Void)?
    private var anchor: NSScreen?
    private var anchorArea: CGRect?
    private var position = LauncherPosition()
    private var openingHeight: CGFloat?
    private var reserveRows = false
    private var rowLimit = Metrics.initialRows
    private(set) var capacity = Metrics.initialRows
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(
            contentRect: NSRect(
                x: 0, y: 0, width: Metrics.width,
                height: Metrics.header + CGFloat(Metrics.initialRows) * Metrics.row + Metrics.bottomInset),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Air"
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        hasShadow = true
        animationBehavior = .none

        // Clip the material's own halo inside the window. The system draws
        // the window shadow outside this continuous contour.
        let clip = NSView(frame: NSRect(origin: .zero, size: frame.size))
        clip.wantsLayer = true
        clip.layer?.cornerCurve = .continuous
        clip.layer?.cornerRadius = 18
        clip.layer?.masksToBounds = true
        contentView = clip
        glass.frame = clip.bounds
        glass.autoresizingMask = [.width, .height]
        glass.cornerRadius = 18
        glass.contentView = canvas
        clip.addSubview(glass)
        canvas.frame = glass.bounds
        canvas.autoresizingMask = [.width, .height]
        canvas.wantsLayer = true
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(displayOptionsChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(displayOptionsChanged), name: NSColor.systemColorsDidChangeNotification,
            object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(displayOptionsChanged),
            name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenLayoutChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        search.wantsLayer = true
        search.isBordered = false
        search.drawsBackground = false
        search.isEditable = true
        search.focusRingType = .none
        search.usesSingleLineMode = true
        search.font = .systemFont(ofSize: 18)
        search.delegate = self
        search.cell?.isScrollable = true
        search.lineBreakMode = .byClipping

        lens.wantsLayer = true
        lens.contentTintColor = .secondaryLabelColor
        lens.setAccessibilityElement(false)
        lens.imageScaling = .scaleProportionallyDown
        lens.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)
            .applying(.preferringMonochrome())
        gear.symbolConfiguration = .init(pointSize: 14, weight: .regular)
        gear.imagePosition = .imageOnly
        gear.isBordered = false
        gear.contentTintColor = .secondaryLabelColor
        gear.target = self
        gear.action = #selector(configure)
        refreshLocalization()
        // Native Shell defaults to filling its parent. Its viewport must
        // keep the final row count while the glass changes size around it.
        results.view.autoresizingMask = []
        footer.sizingOptions = []
        preview.sizingOptions = []
        footerRule.boxType = .separator
        previewRule.boxType = .separator
        for view in [search, lens, gear, results.view, footer, preview, footerRule, previewRule] {
            canvas.addSubview(view)
        }
        canvas.changed = { [weak self] in self?.displayOptionsChanged() }
        initialFirstResponder = search
    }

    @objc private func configure() { onSettings?() }

    func refreshLocalization() {
        search.placeholderString = tr("Search")
        search.setAccessibilityLabel(tr("Search Air"))
        readingText?.setAccessibilityLabel(tr("Preview"))
        let settingsTitle = tr("Air Settings")
        gear.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: settingsTitle)
        gear.setAccessibilityLabel(settingsTitle)
        gear.toolTip = settingsTitle + "  ⌘,"
    }

    func applyGlass(_ settings: LauncherGlass) {
        glass.style = settings.style == .regular ? .regular : .clear
        canvas.glass = settings
        refreshColors()
    }

    private func refreshColors() {
        canvas.refreshTint()
        let dark = canvas.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        let ink = LauncherInk(theme: canvas.glass.theme, dark: dark, contrast: contrast)
        self.ink = ink
        results.refreshAppearance(ink)
        search.textColor = ink.primary
        lens.contentTintColor = ink.selectedIcon
        gear.contentTintColor = ink.idleIcon
        updateCaret()
    }

    private func updateCaret() {
        (search.currentEditor() as? NSTextView)?.insertionPointColor =
            ink?.selectedIcon ?? .controlAccentColor
    }

    @objc private func displayOptionsChanged() {
        if !LauncherMotion.allowed {
            cancelMotion()
            search.resetCursor()
        }
        results.invalidateFileIcons()
        refreshColors()
        onAppearance?()
    }

    func revealContent() {
        LauncherMotion.reveal(canvas)
    }

    func cancelMotion() {
        resize.stop()
        search.cancelCompletionMotion()
        for view in [canvas, lens, footer, preview] as [NSView] {
            view.layer?.removeAnimation(forKey: LauncherMotion.revealKey)
        }
    }

    func locate(_ position: LauncherPosition, reserveRows: Bool = false, limit: Int = 7) {
        self.position = position
        self.reserveRows = reserveRows
        rowLimit = limit
        locate(on: NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? .main)
    }

    @objc private func screenLayoutChanged() {
        guard isVisible, (screen ?? .main)?.visibleFrame != anchorArea else { return }
        resize.stop()
        locate(on: screen ?? .main)
        onAppearance?()
    }

    private func locate(on screen: NSScreen?) {
        openingHeight = nil
        anchor = screen
        anchorArea = screen?.visibleFrame
        let height = anchorArea?.height ?? 800
        let available = height - Metrics.header - Metrics.footerArea - 36
        capacity = min(rowLimit, max(1, Int(available / Metrics.row)))
    }

    func layout(
        rows: Int, split: Bool, definition: String?, symbol: String, showsFooter: Bool,
        selectionOnly: Bool = false
    ) {
        // A move can add a footer or change a definition. Otherwise the existing
        // frames, shadow and any in-flight resize are still correct.
        if selectionOnly, currentSymbol == symbol, footer.isHidden == !showsFooter,
            definition == nil, split || preview.isHidden
        {
            return
        }
        let area = (anchor ?? .main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1_024, height: 768)
        let wide = split && area.width > 640
        let width = min(wide ? 760 : Metrics.width, area.width - 28)
        let count = wide ? capacity : min(max(1, rows), capacity)
        let listHeight = CGFloat(count) * Metrics.row
        let definitionHeight: CGFloat
        if let definition {
            let maxHeight = CGFloat(capacity - 1) * Metrics.row
            let textBounds = (definition as NSString).boundingRect(
                with: NSSize(width: width - 44, height: maxHeight),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: NSFont.systemFont(ofSize: 13)])
            definitionHeight = min(maxHeight, ceil(textBounds.height * 1.25) + 30)
        } else {
            definitionHeight = 0
        }
        let height =
            Metrics.header + listHeight + definitionHeight
            + (showsFooter ? Metrics.footerArea : Metrics.bottomInset)
        let left = wide ? floor(width * 0.51) : width
        // Anchor the field at its opening height while results shrink or grow.
        let transition = openingHeight != nil && !isComposing
        if openingHeight == nil {
            openingHeight = height + (reserveRows ? CGFloat(capacity - count) * Metrics.row : 0)
        }
        let rect = position.frame(
            in: area.insetBy(dx: 14, dy: 18), size: NSSize(width: width, height: height),
            openingHeight: openingHeight ?? height)
        resize.update(self, to: rect, animated: transition)
        if currentSymbol != symbol {
            currentSymbol = symbol
            lens.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            LauncherMotion.reveal(lens)
        }
        let start = Metrics.header
        let middle = start / 2
        lens.frame = NSRect(x: Metrics.iconCenter - 12, y: middle - 12, width: 24, height: 24)
        search.frame = NSRect(x: 44, y: middle - 12, width: width - 88, height: 26)
        gear.frame = NSRect(x: width - Metrics.iconCenter - 14, y: middle - 14, width: 28, height: 28)
        results.view.frame = NSRect(x: 0, y: start, width: left, height: listHeight)
        footer.isHidden = !showsFooter
        footerRule.isHidden = !showsFooter
        if showsFooter {
            let bottom = height - Metrics.footer
            footer.frame = NSRect(x: 0, y: bottom, width: width, height: Metrics.footer)
            footerRule.frame = NSRect(x: 16, y: bottom, width: width - 32, height: 1)
        }
        previewRule.isHidden = !wide
        preview.isHidden = !wide && definition == nil
        if wide {
            previewRule.frame = NSRect(x: left, y: start, width: 1, height: listHeight)
            preview.frame = NSRect(x: left + 1, y: start, width: width - left - 1, height: listHeight)
        } else if definition != nil {
            preview.frame = NSRect(x: 6, y: start + listHeight, width: width - 12, height: definitionHeight)
        }
        invalidateShadow()
    }

    func describe(_ bar: Footer, _ reading: ReadingPane) {
        footerSelection = nil
        let previous = preview.rootView
        if previous.entryID != reading.entryID || previous.bodyText != reading.bodyText {
            // A new preview can arrive before SwiftUI detaches the old text view.
            readingText?.setSelectedRange(NSRange(location: 0, length: 0))
            LauncherMotion.reveal(preview)
        }
        let current = footer.rootView
        if !bar.warning && current.hints != bar.hints { LauncherMotion.reveal(footer) }
        if current.status != bar.status || current.warning != bar.warning || current.hints != bar.hints
            || current.actionsEnabled != bar.actionsEnabled
        {
            var content = bar
            content.action = { [weak self] operation in
                guard self?.footerTargetIsCurrent == true else { return }
                bar.action(operation)
            }
            footer.rootView = content
        }
        guard
            previous.entryID != nil || reading.entryID != nil || previous.bodyText != nil
                || reading.bodyText != nil
        else { return }
        var reading = reading
        reading.mounted = { [weak self] in self?.readingText = $0 }
        preview.rootView = reading
    }

    func focus(_ value: String) {
        search.cancelCompletionMotion()
        search.stringValue = value
        makeFirstResponder(search)
        if let editor = search.currentEditor() as? NSTextView {
            updateCaret()
            editor.isAutomaticQuoteSubstitutionEnabled = false
            editor.isAutomaticDashSubstitutionEnabled = false
            editor.isAutomaticTextReplacementEnabled = false
            editor.setSelectedRange(NSRange(location: value.utf16.count, length: 0))
        }
        search.resetCursor()
    }

    var isComposing: Bool { (search.currentEditor() as? NSTextView)?.hasMarkedText() == true }

    var selectedText: String? {
        guard let editor = firstResponder as? NSTextView, editor.selectedRange.length > 0 else { return nil }
        return (editor.string as NSString).substring(with: editor.selectedRange)
    }

    func prepareFooterAction() {
        // Pressing a button can move focus away from the selection before its action runs.
        results.cancelHover()
        footerSelection = selectedText
        footerPress = (results.generation, results.selected)
    }

    // A held button must never delete or pin a different item after a refresh.
    var footerTargetIsCurrent: Bool {
        guard let footerPress else { return true }
        return footerPress == (results.generation, results.selected)
    }

    func selectionForCopy() -> String? {
        defer { footerSelection = nil }
        return footerSelection ?? selectedText
    }

    func controlTextDidChange(_ obj: Notification) {
        if isComposing { search.cancelCompletionMotion() } else { onEdit?(search.stringValue) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Handle launcher shortcuts before the field editor consumes Edit menu commands.
        if isKeyWindow, event.type == .keyDown, event.modifierFlags.contains(.command),
            onKey?(event) == true
        {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            footerPress = nil
            search.cancelCompletionMotion()
        }
        if event.type == .leftMouseDown, !footer.isHidden,
            footer.bounds.contains(footer.convert(event.locationInWindow, from: nil))
        {
            prepareFooterAction()
        }
        defer {
            if event.type == .leftMouseUp {
                footerPress = nil
                footerSelection = nil
            }
        }
        if event.type == .keyDown, onKey?(event) == true { return }
        super.sendEvent(event)
    }

    override func resignKey() {
        super.resignKey()
        if isVisible { onDismiss?() }
    }
}
