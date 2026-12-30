import AppKit
import Carbon.HIToolbox
import SwiftUI

#if !AIR_TESTS
    @main
    enum AirApp {
        @MainActor static func main() {
            let app = NSApplication.shared
            let delegate = AppDelegate()
            app.delegate = delegate
            withExtendedLifetime(delegate) { app.run() }
        }
    }
#endif

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences: Preferences
    private lazy var launcher = Launcher(preferences)
    private var settings: NSWindow?
    private var setup: ShortcutSetupWindow?
    private var status: NSStatusItem?
    private var toast: NSPanel?
    private var expiry: Task<Void, Never>?
    private var loggedIn = false
    private var openAfterSetup = false

    init(preferences: Preferences = Preferences()) {
        self.preferences = preferences
        super.init()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        loggedIn =
            event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
            == OSType(keyAELaunchedAsLogInItem)
        NSApp.setActivationPolicy(preferences.showInDock ? .regular : .accessory)
        preferences.applyAppearance()
        installMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        launcher.openSettings = { [weak self] in self?.showSettings($0) }
        launcher.notify = { [weak self] in self?.notify($0) }
        preferences.audio.onSelectionFailure = { [weak self] in self?.notify($0) }
        preferences.history?.onPasteFallback = { [weak self] in
            self?.notify("Copied. If nothing pasted, press ⌘V.")
        }
        preferences.onUpdate = { [weak self] in self?.launcher.index() }
        preferences.keys.onPress = { [weak self] in self?.shortcut($0) }
        preferences.registerShortcuts()
        installStatus()
        launcher.catalog.start()
        if !preferences.needsShortcutSetup && preferences.clipboardEnabled { preferences.history?.start() }
        if !loggedIn { openAir() }
        Task { @MainActor in self.preferences.audio.start() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if settings?.isVisible != true { openAir() }
        return true
    }

    func applicationDidResignActive(_ notification: Notification) {
        guard openAfterSetup else { return }
        openAfterSetup = false
        launcher.present()
    }

    func applicationWillTerminate(_ notification: Notification) {
        launcher.hide()
        launcher.catalog.stop()
        preferences.keys.stop()
        preferences.audio.stop()
        preferences.history?.stop()
        launcher.panel.results.stop()
    }

    private func openAir(toggle: Bool = false) {
        guard preferences.needsShortcutSetup else {
            launcher.present(toggle: toggle)
            return
        }
        if setup == nil {
            setup = ShortcutSetupWindow(preferences: preferences) { [weak self] in
                guard let self else { return }
                self.setup?.orderOut(nil)
                self.setup = nil
                if self.preferences.settingsMessage != nil
                    || self.preferences.loginStatus == .requiresApproval
                {
                    self.showSettings(.general)
                } else if NSApp.isActive {
                    // Closing the welcome window returns activation to the previous app.
                    // Wait for that handoff before giving the nonactivating panel focus.
                    self.openAfterSetup = true
                    NSApp.deactivate()
                } else {
                    self.launcher.present()
                }
            }
        }
        NSApp.activate()
        setup?.makeKeyAndOrderFront(nil)
    }

    private func shortcut(_ id: String) {
        if preferences.needsShortcutSetup { return openAir() }
        if let command = SystemAction(rawValue: id) {
            if command == .emptyTrash {
                launcher.present()
                launcher.enter("emptytrash")
                if launcher.rows.first?.id == command.rawValue { launcher.execute(.run) }
            } else {
                launcher.perform { try await SystemActions.perform(command) }
            }
        } else {
            launcher.present(id, toggle: true)
        }
    }

    private func installStatus() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let button = item.button
        if let url = Bundle.main.url(forResource: "AirMenuTemplate", withExtension: "svg"),
            let mark = NSImage(contentsOf: url)
        {
            mark.isTemplate = true
            mark.size = NSSize(width: 18, height: 18)
            button?.image = mark
        } else {
            button?.image = NSImage(systemSymbolName: "wind", accessibilityDescription: "Open Air")
        }
        button?.setAccessibilityLabel("Open Air")
        button?.target = self
        button?.action = #selector(statusPressed)
        button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button?.toolTip = "Open Air · Right-click for shortcuts and settings"
        status = item
    }

    @objc private func statusPressed() {
        guard let button = status?.button else { return }
        if NSApp.currentEvent?.type == .rightMouseUp
            || NSApp.currentEvent?.modifierFlags.contains(.control) == true
        {
            launcher.hide()
            let menu = NSMenu()
            for action in preferences.actions.prefix(preferences.needsShortcutSetup ? 1 : 9) {
                let key = preferences.label(action.id)
                let name = key.isEmpty ? action.title : action.title + "    " + key
                let item = menu.addItem(withTitle: name, action: #selector(openItem(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = action.id
                item.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil)
            }
            menu.addItem(.separator())
            if !preferences.needsShortcutSetup, preferences.clipboardEnabled,
                let history = preferences.history
            {
                let label = history.isPaused ? "Resume Clipboard History" : "Pause Clipboard History"
                menu.addItem(withTitle: label, action: #selector(pause), keyEquivalent: "").target = self
            }
            menu.addItem(withTitle: "Settings…", action: #selector(configure), keyEquivalent: ",").target =
                self
            menu.addItem(
                withTitle: "Quit Air", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY - 5), in: button)
        } else {
            openAir(toggle: true)
        }
    }

    @objc private func pause() { preferences.history?.isPaused.toggle() }

    @objc private func openItem(_ sender: NSMenuItem) {
        shortcut(sender.representedObject as? String ?? "search")
    }

    private func installMenu() {
        let bar = NSMenu()
        let app = NSMenu(title: "Air")
        app.addItem(
            withTitle: "About Air", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Open Air", action: #selector(openItem(_:)), keyEquivalent: "n").target = self
        app.addItem(withTitle: "Settings…", action: #selector(configure), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Air", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit Air", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        bar.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = app
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        bar.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        bar.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = window
        NSApp.mainMenu = bar
    }

    @objc private func configure() {
        if preferences.needsShortcutSetup { return openAir() }
        launcher.settings()
    }

    private func showSettings(_ tab: SettingsTab) {
        preferences.settingsTab = tab
        if settings == nil {
            let size = NSSize(width: 736, height: 548)
            let window = NSPanel(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false)
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            window.toolbarStyle = .unified
            window.toolbar = NSToolbar(identifier: "AirSettings")
            window.isMovableByWindowBackground = true
            window.isRestorable = false
            window.minSize = NSSize(width: 680, height: 440)
            window.hidesOnDeactivate = false
            window.isReleasedWhenClosed = false
            window.title = "Air Settings"
            let content = NSHostingView(rootView: SettingsView(preferences: preferences))
            content.sizingOptions = []
            window.contentView = content
            window.setContentSize(size)
            window.center()
            settings = window
        }
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    private func notify(_ message: String) {
        expiry?.cancel()
        toast?.orderOut(nil)
        let content = NSHostingView(
            rootView:
                Text(message).font(.body.weight(.medium)).multilineTextAlignment(.center)
                .padding(.horizontal, 22).padding(.vertical, 15)
                .frame(maxWidth: 450).glassEffect(.regular, in: .rect(cornerRadius: 20)))
        let rect = (launcher.panel.screen ?? .main)?.visibleFrame ?? launcher.panel.frame
        let size = content.fittingSize
        let panel = NSPanel(
            contentRect: NSRect(
                x: rect.midX - size.width / 2, y: rect.minY + 65,
                width: size.width, height: size.height),
            styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.contentView = content
        panel.isOpaque = false
        panel.ignoresMouseEvents = true
        panel.backgroundColor = .clear
        panel.orderFrontRegardless()
        toast = panel
        expiry = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(message.count > 38 ? 5 : 1.4)) } catch { return }
            self.toast?.orderOut(nil)
            self.toast = nil
        }
    }
}
