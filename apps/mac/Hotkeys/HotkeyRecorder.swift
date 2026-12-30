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
            HStack(spacing: 6) {
                CaptureButton(
                    label: label, shortcut: shortcut, manager: manager,
                    begin: { errorMessage = nil }, commit: commit
                )
                .frame(width: 128, height: 26)
                .help(tr("Press a shortcut. Esc cancels and Delete clears it."))

                Button(tr("Clear %@ shortcut", label), systemImage: "xmark.circle.fill") { commit(nil) }
                    .buttonStyle(.plain)
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
                    .disabled(shortcut == nil)
                    .help(tr("Clear shortcut"))
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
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

struct CaptureButton: NSViewRepresentable {
    let label: String
    let shortcut: Hotkey?
    let manager: HotkeyManager
    let begin: () -> Void
    let commit: (Hotkey?) -> Void
    var lookup = false

    func makeNSView(context: Context) -> RecorderButton {
        let button = RecorderButton()
        button.bezelStyle = .glass
        button.target = button
        button.action = #selector(RecorderButton.toggle)
        return button
    }

    func updateNSView(_ button: RecorderButton, context: Context) {
        button.owner = self
        button.refresh()
    }

    static func dismantleNSView(_ button: RecorderButton, coordinator: ()) {
        button.cancel()
    }

    final class RecorderButton: NSButton {
        var owner: CaptureButton?
        private var monitor: Any?

        func refresh() {
            guard let owner else { return }
            let idle = owner.lookup ? tr("Listen") : (owner.shortcut?.displayString ?? tr("Record Shortcut"))
            title = monitor == nil ? idle : tr("Press keys…")
            if owner.lookup {
                image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: nil)
                imagePosition = monitor == nil ? .imageLeading : .noImage
                imageHugsTitle = true
            }
            setAccessibilityLabel(owner.lookup ? tr("Find by shortcut") : tr("%@ shortcut", owner.label))
            setAccessibilityValue(title)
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

        @objc func cancel() {
            guard let monitor else { return }
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
            NotificationCenter.default.removeObserver(
                self, name: NSWindow.didResignKeyNotification, object: nil)
            owner?.manager.recording = nil
            refresh()
        }
    }
}
