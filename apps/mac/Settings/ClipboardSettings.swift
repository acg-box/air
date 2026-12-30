import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ClipboardSettings: View {
    @Bindable var preferences: Preferences

    var body: some View {
        Form {
            if let history = preferences.history {
                Section {
                    Toggle("Save clipboard history", isOn: $preferences.clipboardEnabled)
                    if preferences.clipboardEnabled {
                        if history.isPaused {
                            LabeledContent("Recording is paused") {
                                Button("Resume") { history.isPaused = false }
                            }
                        } else if !history.hasEnabledTypes {
                            Label(
                                "No new copies will be saved. Turn on a content type below.",
                                systemImage: "info.circle"
                            )
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        } else if history.accessBehavior == .ask || history.accessBehavior == .alwaysDeny {
                            SettingsActionRow {
                                Button("Privacy & Security…") { openPrivacy() }
                            } label: {
                                Text("Paste from Other Apps")
                                Text("Choose Always Allow for Air to save new copies.")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                        } else if let message = history.statusMessage {
                            Label(message, systemImage: "info.circle")
                                .fixedSize(horizontal: false, vertical: true)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let action = preferences.actions.first(where: { $0.id == "clip" }) {
                        ShortcutRow(preferences: preferences, action: action)
                        KeywordRow(preferences: preferences, action: action, title: "Keywords")
                    }
                    DirectPaste(enabled: $preferences.directPasteEnabled)
                } footer: {
                    Text(
                        "History stays on this Mac. Turning off recording keeps saved items until they expire."
                    )
                }

                HistoryLimits(history: history, enabled: preferences.clipboardEnabled) {
                    preferences.settingsMessage = $0
                }
                ExcludedApps(history: history) { preferences.settingsMessage = $0 }
            } else {
                ContentUnavailableView(
                    "Clipboard History Unavailable", systemImage: "clipboard",
                    description: Text("Restart Air to open your history again."))
            }
        }
        .onAppear { refreshAccess() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in
            refreshAccess()
        }
    }

    private func refreshAccess() {
        if preferences.clipboardEnabled { preferences.history?.refreshAccess() }
    }

    private func openPrivacy() {
        let pane = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"
        if let url = URL(string: pane), NSWorkspace.shared.open(url) { return }
        preferences.settingsMessage = "Open System Settings and choose Privacy & Security."
    }
}

extension ClipboardEntry.Kind {
    fileprivate var name: String {
        switch self {
        case .text: "Text"
        case .image: "Images"
        case .files: "File links"
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .text: "text.alignleft"
        case .image: "photo"
        case .files: "doc.on.doc"
        }
    }
}

private struct HistoryLimits: View {
    let history: ClipboardHistory
    let enabled: Bool
    let report: (String) -> Void

    @State private var confirmClear = false
    @State private var reduction: Reduction?

    private enum Reduction {
        case age(ClipboardEntry.Kind, Int)
        case count(Int)
    }

    var body: some View {
        Section {
            ForEach(ClipboardEntry.Kind.allCases, id: \.self) { kind in
                contentRow(kind)
            }
        } header: {
            Text("Content and retention")
        } footer: {
            Text(
                "Air saves local file links only. It skips hidden paths, temporary folders and common credential filenames."
            )
        }

        Section {
            SettingsActionRow {
                if enabled && !history.isPaused && history.hasEnabledTypes {
                    Button("Pause") { history.isPaused = true }
                }
                Button("Clear History…") { confirmClear = true }
                    .disabled(history.count == 0)
                    .confirmationDialog("Clear clipboard history?", isPresented: $confirmClear) {
                        Button("Clear Unpinned Items", role: .destructive) { clear(includingPinned: false) }
                        Button("Clear All, Including Pinned Items", role: .destructive) {
                            clear(includingPinned: true)
                        }
                    } message: {
                        Text(
                            "This permanently deletes saved items from Air. It keeps the current clipboard and the original files."
                        )
                    }
            } label: {
                Text("Saved items")
                Text(history.count, format: .number)
                    .monospacedDigit()
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Picker(
                "Maximum items",
                selection: Binding(
                    get: { history.maxItems },
                    set: { count in
                        if count < history.count && count < history.maxItems {
                            reduction = .count(count)
                        } else {
                            history.maxItems = count
                        }
                    }
                )
            ) {
                let counts = Set([50, 100, 500, 1_000, 5_000, 10_000, 25_000, 50_000, history.maxItems])
                ForEach(counts.sorted(), id: \.self) { count in
                    Text(count, format: .number).tag(count)
                }
            }
        } footer: {
            Text(
                "Air removes the oldest unpinned items first. Pinned items never expire and count toward the limit."
            )
        }
        .alert(
            "Reduce clipboard history?",
            isPresented: Binding(
                get: { reduction != nil },
                set: { if !$0 { reduction = nil } }
            ), presenting: reduction
        ) { change in
            Button("Reduce History", role: .destructive) {
                switch change {
                case .age(let kind, let days): history.setRetentionDays(days, for: kind)
                case .count(let count): history.maxItems = count
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { change in
            switch change {
            case .age(let kind, let days):
                Text(
                    "Air will permanently remove unpinned \(kind.name.lowercased()) older than \(days == 1 ? "1 day" : "\(days) days")."
                )
            case .count(let count):
                Text(
                    "Air will permanently remove the oldest unpinned items to keep up to \(count.formatted()) items."
                )
            }
        }
    }

    private func contentRow(_ kind: ClipboardEntry.Kind) -> some View {
        let capture = Binding(
            get: { history.captures(kind) },
            set: { history.setCapture($0, for: kind) })
        let current = history.retentionDays(for: kind)
        let retention = Binding(
            get: { history.retentionDays(for: kind) },
            set: { days in
                if days > 0 && (current == 0 || days < current) && history.count > 0 {
                    reduction = .age(kind, days)
                } else {
                    history.setRetentionDays(days, for: kind)
                }
            })
        return HStack(spacing: 12) {
            Label(kind.name, systemImage: kind.symbol)
            Spacer()
            Picker("Keep \(kind.name.lowercased()) for", selection: retention) {
                let choices = Set([1, 7, 30, 90, 365, current]).filter { $0 > 0 }
                ForEach(choices.sorted(), id: \.self) { days in
                    Text(days == 1 ? "1 day" : "\(days) days").tag(days)
                }
                Text("No time limit").tag(0)
            }
            .labelsHidden()
            .fixedSize()
            Toggle("Save \(kind.name.lowercased())", isOn: capture)
                .labelsHidden()
                .accessibilityAction { capture.wrappedValue.toggle() }
        }
    }

    private func clear(includingPinned: Bool) {
        do { try history.clear(includingPinned: includingPinned) } catch {
            report(error.localizedDescription)
        }
    }
}

private struct ExcludedApps: View {
    let history: ClipboardHistory
    let report: (String) -> Void
    @State private var choosing = false

    var body: some View {
        Section {
            ForEach(history.excludedBundleIDs.sorted(), id: \.self) { id in
                ExcludedApp(id: id) { history.excludedBundleIDs.remove(id) }
            }
            Button("Exclude Apps…", systemImage: "plus") { choosing = true }
                .fileImporter(
                    isPresented: $choosing, allowedContentTypes: [.applicationBundle],
                    allowsMultipleSelection: true
                ) { result in
                    do {
                        var updated = history.excludedBundleIDs
                        for url in try result.get() {
                            guard let id = Bundle(url: url)?.bundleIdentifier else {
                                report(
                                    "Air could not identify \(url.lastPathComponent). Choose an app with a bundle identifier."
                                )
                                continue
                            }
                            updated.insert(id)
                        }
                        history.excludedBundleIDs = updated
                    } catch { report(error.localizedDescription) }
                }
                .fileDialogDefaultDirectory(URL(fileURLWithPath: "/Applications", isDirectory: true))
        } header: {
            Text("Excluded apps")
        } footer: {
            Text("Air ignores new copies from these apps and items marked as confidential.")
        }
    }
}

private struct ExcludedApp: View {
    let id: String
    let remove: () -> Void
    @State private var url: URL?

    private var name: String { url?.deletingPathExtension().lastPathComponent ?? id }

    var body: some View {
        HStack {
            if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable().frame(width: 22, height: 22)
                    .accessibilityHidden(true)
            }
            Text(name).lineLimit(1).help(id)
            Spacer()
            Button("Remove \(name) from exclusions", systemImage: "minus.circle", action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Remove \(name) from exclusions")
        }
        .onAppear { url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }
    }
}
