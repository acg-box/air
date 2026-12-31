import AppKit
import SwiftUI

@MainActor func testRecorder() {
    // Use an offscreen panel. No shortcut is registered with macOS.
    let panel = NSPanel(
        contentRect: NSRect(x: 0, y: 0, width: 280, height: 60),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let manager = HotkeyManager()
    var accepted: [Hotkey?] = []
    defer {
        panel.contentView = nil
        manager.stop()
        AirL10n.select(.english)
    }

    func target(_ view: NSView) -> CaptureButton.RecorderButton? {
        if let button = view as? CaptureButton.RecorderButton { return button }
        for child in view.subviews {
            if let button = target(child) { return button }
        }
        return nil
    }

    func mount(_ shortcut: Hotkey?, lookup: Bool = false, clear: Bool = true) -> CaptureButton.RecorderButton
    {
        let host = NSHostingView(
            rootView: CaptureButton(
                label: tr("Open Air"), shortcut: shortcut, manager: manager, begin: {},
                commit: { accepted.append($0) }, lookup: lookup, allowsClear: clear))
        panel.contentView = host
        host.layoutSubtreeIfNeeded()
        guard let button = target(host) else { preconditionFailure("Missing shortcut recorder") }
        precondition(button.font?.pointSize == NSFont.preferredFont(forTextStyle: .body).pointSize)
        precondition(!button.isBordered && button.intrinsicContentSize.height == 24)
        precondition(
            button.accessibilityLabel()
                == (lookup ? tr("Find by shortcut") : tr("%@ shortcut", tr("Open Air"))))
        return button
    }

    let assigned = mount(.commandSpace)
    precondition(assigned.title == "⌘Space")
    let size = panel.contentView!.fittingSize
    precondition(size.height == 24 && (70...96).contains(size.width))
    let welcome = mount(.commandSpace, clear: false)
    precondition(welcome.title == assigned.title && panel.contentView!.fittingSize.width < size.width)
    let empty = mount(nil)
    precondition(empty.imagePosition == .imageOnly && empty.image != nil)
    precondition(empty.toolTip == tr("Record Shortcut"))
    precondition(empty.intrinsicContentSize.width < welcome.intrinsicContentSize.width)
    empty.toggle()
    precondition(empty.title == tr("Press keys…") && empty.imagePosition == .noImage)
    manager.recording?(.optionSpace)
    precondition(accepted == [.optionSpace] && manager.recording == nil)
    precondition(empty.imagePosition == .imageOnly)

    AirL10n.select(.korean)
    let listen = mount(nil, lookup: true, clear: false)
    precondition(listen.title == tr("Listen") && listen.imagePosition == .imageLeading)
    listen.toggle()
    panel.contentView?.layoutSubtreeIfNeeded()
    precondition(listen.title == tr("Press keys…") && listen.imagePosition == .noImage)
    precondition(listen.intrinsicContentSize.width >= listen.attributedTitle.size().width)
    panel.makeFirstResponder(nil)
    precondition(listen.title == tr("Listen") && manager.recording == nil && accepted.count == 1)
}
