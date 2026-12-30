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

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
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
        AirL10n.select(preferences.language)
        preferences.applyAppearance()
        installMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        launcher.openSettings = { [weak self] in self?.showSettings($0) }
        launcher.notify = { [weak self] in self?.notify($0) }
        preferences.audio.onSelectionFailure = { [weak self] in self?.notify(.error($0)) }
        preferences.onUpdate = { [weak self] in self?.launcher.index() }
        preferences.onLanguageChange = { [weak self] in
            guard let self else { return }
            self.installMenu()
            self.settings?.title = tr("Air Settings")
            self.launcher.panel.refreshLocalization()
            if self.launcher.shown && !self.launcher.panel.isComposing {
                self.launcher.edit(self.launcher.panel.search.stringValue)
            }
        }
        preferences.onMenuBarChange = { [weak self] in self?.installStatus() }
        preferences.keys.onPress = { [weak self] in self?.shortcut($0) }
        preferences.registerShortcuts()
        installStatus()
        launcher.catalog.start()
        if !preferences.needsShortcutSetup && preferences.clipboardEnabled { preferences.history?.start() }
        if !loggedIn && !CommandLine.arguments.dropFirst().contains("--background") { openAir() }
        Task { @MainActor in self.preferences.audio.start() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openAir()
        return false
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

    private func openAir() {
        dismissFeedback()
        guard preferences.needsShortcutSetup else {
            launcher.present()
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
        dismissFeedback()
        if preferences.needsShortcutSetup { return openAir() }
        if let command = SystemAction(rawValue: id) {
            if command == .emptyTrash {
                launcher.present()
                launcher.confirmEmptyTrash()
            } else {
                launcher.perform { try await SystemActions.perform(command) }
            }
        } else {
            launcher.present(id, toggle: true)
        }
    }

    private func installStatus() {
        guard preferences.showInMenuBar else {
            if let status { NSStatusBar.system.removeStatusItem(status) }
            status = nil
            return
        }
        guard status == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let button = item.button
        if let url = Bundle.main.url(forResource: "AirMenuTemplate", withExtension: "svg"),
            let mark = NSImage(contentsOf: url)
        {
            mark.isTemplate = true
            mark.size = NSSize(width: 18, height: 18)
            button?.image = mark
        } else {
            button?.image = NSImage(systemSymbolName: "wind", accessibilityDescription: "Air")
        }
        button?.setAccessibilityLabel("Air")
        button?.toolTip = "Air"
        let menu = NSMenu(title: "Air")
        menu.delegate = self
        item.menu = menu
        status = item
    }

    func menuWillOpen(_ menu: NSMenu) {
        dismissFeedback()
        launcher.hide()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ action: ShortcutAction) {
            let item = menu.addItem(
                withTitle: action.title, action: #selector(openItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = action.id
            item.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil)
            if !preferences.label(action.id).isEmpty, let key = preferences.shortcut(action) {
                if let equivalent = key.menuEquivalent {
                    item.keyEquivalent = equivalent
                    item.keyEquivalentModifierMask = key.modifiers
                } else {
                    item.title += "    " + key.displayString
                }
            }
        }
        add(.openAir)
        if preferences.needsShortcutSetup {
            menu.item(at: 0)?.title = tr("Set Up Air…")
        } else {
            let settings = menu.addItem(
                withTitle: tr("Settings…"), action: #selector(configure), keyEquivalent: ",")
            settings.target = self
            settings.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
            menu.addItem(.separator())
            for action in preferences.actions where action.showsInMenu {
                add(action)
            }
            if preferences.clipboardEnabled, let history = preferences.history {
                menu.addItem(.separator())
                let label = history.isPaused ? tr("Resume Clipboard History") : tr("Pause Clipboard History")
                let item = menu.addItem(withTitle: label, action: #selector(pause), keyEquivalent: "")
                item.target = self
                item.image = NSImage(
                    systemSymbolName: history.isPaused ? "play" : "pause", accessibilityDescription: nil)
            }
        }
        menu.addItem(.separator())
        menu.addItem(
            withTitle: tr("Quit Air"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
        )
        .target = NSApp
    }

    @objc private func pause() { preferences.history?.isPaused.toggle() }

    @objc private func openItem(_ sender: NSMenuItem) {
        shortcut(sender.representedObject as? String ?? "search")
    }

    private func installMenu() {
        let bar = NSMenu()
        let app = NSMenu(title: "Air")
        app.addItem(
            withTitle: tr("About Air"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: tr("Open Air"), action: #selector(openItem(_:)), keyEquivalent: "n").target =
            self
        app.addItem(withTitle: tr("Settings…"), action: #selector(configure), keyEquivalent: ",").target =
            self
        app.addItem(.separator())
        app.addItem(withTitle: tr("Hide Air"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(
            withTitle: tr("Quit Air"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        bar.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = app
        let edit = NSMenu(title: tr("Edit"))
        edit.addItem(withTitle: tr("Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: tr("Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: tr("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: tr("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: tr("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: tr("Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        bar.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
        let window = NSMenu(title: tr("Window"))
        window.addItem(
            withTitle: tr("Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        bar.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = window
        NSApp.mainMenu = bar
    }

    @objc private func configure() {
        if preferences.needsShortcutSetup { return openAir() }
        if launcher.shown { launcher.settings() } else { showSettings(preferences.settingsTab) }
    }

    private func showSettings(_ tab: SettingsTab) {
        dismissFeedback()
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
            window.title = tr("Air Settings")
            let content = AirFormHost(rootView: SettingsView(preferences: preferences))
            content.sizingOptions = []
            window.contentView = content
            window.setContentSize(size)
            window.center()
            settings = window
        }
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    private func dismissFeedback() {
        expiry?.cancel()
        expiry = nil
        toast?.orderOut(nil)
        toast = nil
    }

    private func notify(_ feedback: Feedback) {
        dismissFeedback()
        let frame = (launcher.panel.screen ?? .main)?.visibleFrame ?? launcher.panel.frame
        let panel = feedback.panel(in: frame) { [weak self] in
            self?.dismissFeedback()
            if !PasteAccess.openSettings() { self?.showSettings(.clipboard) }
        }
        panel.orderFrontRegardless()
        toast = panel
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [
                .announcement: feedback.announcement, .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ])
        expiry = Task { @MainActor in
            do { try await Task.sleep(for: feedback.duration) } catch { return }
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                await NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.12
                    panel.animator().alphaValue = 0
                }
            }
            if self.toast === panel { self.dismissFeedback() }
        }
    }
}
