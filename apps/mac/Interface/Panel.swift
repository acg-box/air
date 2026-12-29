import AppKit
import SwiftUI

enum Operation {
    case run, copy, pin, delete, undoDelete, reveal, force, cancel, configure, complete
}

struct Hint {
    let title: String
    let key: String
    let command: Operation

    init(_ title: String, _ key: String, _ command: Operation) {
        self.title = title
        self.key = key
        self.command = command
    }
}

struct Footer: View {
    var status = ""
    var warning = false
    var hints: [Hint] = []
    var action: (Operation) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 10) {
            if warning {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            } else {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().interpolation(.high).frame(width: 20, height: 20).accessibilityHidden(true)
            }
            Text(status).lineLimit(1).truncationMode(.tail).foregroundStyle(.primary.opacity(0.76)).help(
                status)
            Spacer(minLength: 8)
            ForEach(hints.indices, id: \.self) { index in
                let hint = hints[index]
                Button {
                    action(hint.command)
                } label: {
                    HStack(spacing: 6) {
                        Text(hint.title).lineLimit(1)
                        Text(hint.key).font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 20)
                            .background(.primary.opacity(0.085), in: .rect(cornerRadius: 5))
                    }
                    .padding(.vertical, 5).contentShape(.rect)
                }
                .accessibilityLabel(hint.title).buttonStyle(.plain).fixedSize()
            }
        }
        .font(.system(size: 12.5, weight: .medium))
        .padding(.horizontal, 18).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ReadingPane: View {
    var title = ""
    var bodyText: String?
    var query = ""
    var image: NSImage?
    var mounted: (NSTextView) -> Void = { _ in }
    var entryID: Int64?
    var load: (@MainActor (Int64) async -> String?)?
    @State private var fullText: (id: Int64, text: String)?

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
        VStack(alignment: .leading, spacing: 12) {
            if !title.isEmpty { Text(title).lineLimit(2).font(.headline).foregroundStyle(.secondary) }
            if let image {
                Image(nsImage: image).resizable().scaledToFit().clipShape(.rect(cornerRadius: 8))
            } else if let bodyText {
                let text = fullText?.id == entryID ? fullText?.text ?? bodyText : bodyText
                // A previous item can still be animating a page scroll. Keep that
                // scroll and selection local to the item, including its full text.
                PreviewText(text: text, query: query, mounted: mounted).id(entryID)
            }
            Spacer(minLength: 0)
        }
        .padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: entryID) {
            fullText = nil
            guard let entryID, let load else { return }
            do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
            guard let text = await load(entryID), !Task.isCancelled else { return }
            fullText = (entryID, text)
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
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.isSelectable = true
            view.isRichText = false
            view.drawsBackground = false
            view.textContainer?.lineFragmentPadding = 0
            view.font = .systemFont(ofSize: 15)
            view.textColor = .labelColor
            view.setAccessibilityLabel("Preview")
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
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        changed?()
    }
}

@MainActor final class Panel: NSPanel, NSTextFieldDelegate {
    let results = ResultList()
    let search = NSTextField()
    private(set) weak var readingText: NSTextView?
    private let canvas = Canvas()
    private let lens = NSImageView()
    private let gear = NSButton()
    private let footer = NSHostingView(rootView: Footer())
    private let preview = NSHostingView(rootView: ReadingPane())
    private let separators = [NSBox(), NSBox(), NSBox()]
    var onEdit: ((String) -> Void)?
    var onKey: ((NSEvent) -> Bool)?
    var onSettings: (() -> Void)?
    var onDismiss: (() -> Void)?
    var onAppearance: (() -> Void)?
    private var anchor: NSScreen?
    private(set) var capacity = 7
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 450),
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

        let glass = NSGlassEffectView(frame: NSRect(origin: .zero, size: frame.size))
        glass.cornerRadius = 28
        glass.style = .regular
        glass.contentView = canvas
        contentView = glass
        canvas.frame = glass.bounds
        canvas.autoresizingMask = [.width, .height]

        search.isBordered = false
        search.drawsBackground = false
        search.isEditable = true
        search.focusRingType = .none
        search.usesSingleLineMode = true
        search.font = .systemFont(ofSize: 25, weight: .regular)
        search.placeholderString = "Search apps and commands"
        search.setAccessibilityLabel("Search Air")
        search.delegate = self
        search.cell?.isScrollable = true
        search.lineBreakMode = .byClipping

        lens.contentTintColor = .secondaryLabelColor
        lens.setAccessibilityElement(false)
        lens.symbolConfiguration = .init(pointSize: 22, weight: .medium)
        gear.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Air Settings")
        gear.symbolConfiguration = .init(pointSize: 16, weight: .medium)
        gear.imagePosition = .imageOnly
        gear.isBordered = false
        gear.contentTintColor = .secondaryLabelColor
        gear.setAccessibilityLabel("Air Settings")
        gear.toolTip = "Air Settings  ⌘,"
        gear.target = self
        gear.action = #selector(configure)
        footer.sizingOptions = []
        preview.sizingOptions = []
        for box in separators { box.boxType = .separator }
        for view in [search, lens, gear, results.view, footer, preview] + separators {
            canvas.addSubview(view)
        }
        canvas.changed = { [weak self] in self?.onAppearance?() }
        initialFirstResponder = search
    }

    @objc private func configure() { onSettings?() }

    func locate() {
        anchor = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? .main
        let height = anchor?.visibleFrame.height ?? 800
        capacity = min(7, max(2, Int((height - 156) / 50)))
    }

    func layout(rows: Int, split: Bool, definition: String?, symbol: String) {
        let area = (anchor ?? .main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1_024, height: 768)
        let wide = split && area.width > 710
        let width = min(wide ? 868.0 : 680.0, area.width - 28)
        let count = wide ? capacity : min(max(1, rows), capacity)
        let listHeight = CGFloat(count * 50)
        let definitionHeight: CGFloat
        if let definition {
            let maxHeight = CGFloat(capacity - 1) * 50
            let textBounds = (definition as NSString).boundingRect(
                with: NSSize(width: width - 68, height: maxHeight),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: NSFont.systemFont(ofSize: 15)])
            definitionHeight = min(maxHeight, ceil(textBounds.height * 1.25) + 44)
        } else {
            definitionHeight = 0
        }
        let height = listHeight + definitionHeight + 116
        let left = wide ? floor(width * 0.51) : width
        let top = min(area.maxY - 18, max(area.maxY - floor(area.height * 0.20), area.minY + height + 18))
        let rect = NSRect(x: round(area.midX - width / 2), y: top - height, width: width, height: height)
        if frame != rect { setFrame(rect, display: true, animate: false) }
        lens.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        lens.frame = NSRect(x: 18, y: 17, width: 32, height: 32)
        search.frame = NSRect(x: 59, y: 16, width: width - 116, height: 36)
        gear.frame = NSRect(x: width - 50, y: 17, width: 32, height: 32)
        results.view.frame = NSRect(x: 0, y: 71, width: left, height: listHeight)
        footer.frame = NSRect(x: 0, y: height - 40, width: width, height: 40)
        separators[0].frame = NSRect(x: 18, y: 64, width: width - 36, height: 1)
        separators[1].frame = NSRect(x: 18, y: height - 41, width: width - 36, height: 1)
        separators[2].isHidden = !wide
        preview.isHidden = !wide && definition == nil
        if wide {
            separators[2].frame = NSRect(x: left, y: 72, width: 1, height: listHeight - 2)
            preview.frame = NSRect(x: left + 1, y: 70, width: width - left - 1, height: listHeight)
        } else if definition != nil {
            preview.frame = NSRect(x: 6, y: 71 + listHeight, width: width - 12, height: definitionHeight)
        }
        invalidateShadow()
    }

    func describe(_ bar: Footer, _ reading: ReadingPane) {
        footer.rootView = bar
        var reading = reading
        reading.mounted = { [weak self] in self?.readingText = $0 }
        preview.rootView = reading
    }

    func focus(_ value: String) {
        search.stringValue = value
        makeFirstResponder(search)
        if let editor = search.currentEditor() as? NSTextView {
            editor.isAutomaticQuoteSubstitutionEnabled = false
            editor.isAutomaticDashSubstitutionEnabled = false
            editor.isAutomaticTextReplacementEnabled = false
            editor.setSelectedRange(NSRange(location: value.utf16.count, length: 0))
        }
    }

    var isComposing: Bool { (search.currentEditor() as? NSTextView)?.hasMarkedText() == true }

    var selectedText: String? {
        guard let editor = firstResponder as? NSTextView, editor.selectedRange.length > 0 else { return nil }
        return (editor.string as NSString).substring(with: editor.selectedRange)
    }

    func controlTextDidChange(_ obj: Notification) {
        if !isComposing { onEdit?(search.stringValue) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Handle launcher shortcuts before the field editor consumes Edit menu commands.
        if isKeyWindow, event.type == .keyDown, event.modifierFlags.contains(.command),
            !isComposing, onKey?(event) == true
        {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, !isComposing,
            onKey?(event) == true
        {
            return
        }
        super.sendEvent(event)
    }

    override func resignKey() {
        super.resignKey()
        if isVisible { onDismiss?() }
    }
}
