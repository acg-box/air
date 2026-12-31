import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Use the supplied label for VoiceOver. The parent form owns the visible label.
struct HotkeyRecorder: View {
    private let label: String
    private let shortcut: Hotkey?
    private let manager: HotkeyManager
    private let apply: (Hotkey?) throws -> Void
    @State private var errorMessage: String?

    init(
        _ label: String, shortcut: Hotkey?, manager: HotkeyManager,
        onChange: @escaping (Hotkey?) throws -> Void
    ) {
        self.label = label
        self.shortcut = shortcut
        self.manager = manager
        apply = onChange
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            CaptureButton(
                label: label, shortcut: shortcut, manager: manager,
                begin: { errorMessage = nil }, commit: commit, allowsClear: true
            )
            if let errorMessage {
                Text(errorMessage)
                    .font(.settingsNote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 250, alignment: .trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: shortcut) { errorMessage = nil }
    }

    private func commit(_ candidate: Hotkey?) {
        do {
            try apply(candidate)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

enum HotkeyInput: Equatable {
    case cancel, clear, nextField
    case shortcut(Hotkey)

    init(code: UInt16, modifiers: NSEvent.ModifierFlags) {
        let key = Hotkey(keyCode: code, modifiers: modifiers)
        if Int(code) == kVK_Tab && key.modifiers.isSubset(of: .shift) {
            self = .nextField
        } else if key.modifiers.isEmpty && Int(code) == kVK_Escape {
            self = .cancel
        } else if key.modifiers.isEmpty && [kVK_Delete, kVK_ForwardDelete].contains(Int(code)) {
            self = .clear
        } else {
            self = .shortcut(key)
        }
    }
}

struct CaptureButton: View {
    @Environment(\.settingsTheme.accent) private var accent
    let label: String
    let shortcut: Hotkey?
    let manager: HotkeyManager
    let begin: () -> Void
    let commit: (Hotkey?) -> Void
    var lookup = false
    var allowsClear = false
    @State private var recording = false
    @State private var hovered = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 0) {
            // Keep the same AppKit control and first responder throughout capture.
            Target(owner: self)
                .fixedSize()
            if allowsClear && shortcut != nil && !recording {
                Button {
                    commit(nil)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 24)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Clear %@ shortcut", label))
                .help(tr("Clear shortcut"))
            }
        }
        .fixedSize()
        .background {
            let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
            let empty = shortcut == nil && !lookup
            let outline =
                recording ? accent : Color.primary.opacity(contrast == .increased ? 0.5 : 0)
            shape.fill(
                recording
                    ? accent.opacity(0.12)
                    : Color.primary.opacity(hovered ? 0.10 : (empty ? 0 : 0.06))
            )
            .overlay(shape.strokeBorder(outline, lineWidth: recording ? 1.5 : 1))
            .frame(height: 22)
        }
        .onHover { hovered = $0 }
    }

    private struct Target: NSViewRepresentable {
        let owner: CaptureButton

        func makeNSView(context: Context) -> RecorderButton {
            let button = RecorderButton()
            button.isBordered = false
            button.font = .preferredFont(forTextStyle: .body)
            button.focusRingType = .exterior
            button.imageHugsTitle = true
            button.symbolConfiguration = .init(pointSize: 11, weight: .medium)
            button.target = button
            button.action = #selector(RecorderButton.toggle)
            return button
        }

        func updateNSView(_ button: RecorderButton, context: Context) {
            button.owner = owner
            button.refresh()
        }

        static func dismantleNSView(_ button: RecorderButton, coordinator: ()) {
            button.cancel()
            button.owner = nil
        }
    }

    final class RecorderButton: NSButton {
        var owner: CaptureButton?
        private var monitor: Any?

        override var intrinsicContentSize: NSSize {
            if imagePosition == .imageOnly { return NSSize(width: 28, height: 24) }
            let icon: CGFloat = imagePosition == .imageLeading ? 24 : 0
            return NSSize(width: ceil(attributedTitle.size().width) + 16 + icon, height: 24)
        }

        func refresh() {
            guard let owner else { return }
            let idle = owner.lookup ? tr("Listen") : (owner.shortcut?.displayString ?? tr("Record Shortcut"))
            let value = monitor == nil ? idle : tr("Press keys…")
            let adding = monitor == nil && !owner.lookup && owner.shortcut == nil
            title = adding ? "" : value
            if monitor == nil && (owner.lookup || adding) {
                image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: nil)
                imagePosition = adding ? .imageOnly : .imageLeading
            } else {
                image = nil
                imagePosition = .noImage
            }
            contentTintColor = adding ? .secondaryLabelColor : .labelColor
            toolTip =
                adding
                ? idle : (owner.allowsClear ? tr("Press a shortcut. Esc cancels and Delete clears it.") : nil)
            setAccessibilityLabel(owner.lookup ? tr("Find by shortcut") : tr("%@ shortcut", owner.label))
            setAccessibilityValue(value)
        }

        @objc func toggle() {
            guard monitor == nil else { return cancel() }
            guard let owner, let window, window.makeFirstResponder(self) else { return }
            // A local monitor gets Command combinations before menu key equivalents.
            monitor = NSEvent.addLocalMonitorForEvents(
                matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
            ) { [weak self] event in
                guard let self else { return event }
                return self.handle(event)
            }
            guard monitor != nil else { return }
            owner.recording = true
            owner.begin()
            // Keep Air's bindings registered, but route them to this button during capture.
            owner.manager.recording = { [weak self] key in self?.accept(key) }
            NotificationCenter.default.addObserver(
                self, selector: #selector(cancel), name: NSWindow.didResignKeyNotification,
                object: window
            )
            refresh()
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            if event.type != .keyDown {
                if event.window !== window
                    || !bounds.contains(convert(event.locationInWindow, from: nil))
                {
                    cancel()
                }
                return event
            }
            guard !event.isARepeat else { return nil }
            switch HotkeyInput(code: event.keyCode, modifiers: event.modifierFlags) {
            case .nextField:
                cancel()
                return event
            case .cancel: cancel()
            case .clear: accept(nil)
            case .shortcut(let shortcut): accept(shortcut)
            }
            return nil
        }

        private func accept(_ shortcut: Hotkey?) {
            cancel()
            owner?.commit(shortcut)
        }

        override func resignFirstResponder() -> Bool {
            cancel()
            return super.resignFirstResponder()
        }

        @objc func cancel(_ notification: Notification? = nil) {
            guard let monitor else { return }
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
            NotificationCenter.default.removeObserver(
                self, name: NSWindow.didResignKeyNotification, object: nil)
            owner?.manager.recording = nil
            owner?.recording = false
            refresh()
        }
    }
}
