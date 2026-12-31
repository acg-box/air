import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ClipboardSettings: View {
    @Bindable var preferences: Preferences

    var body: some View {
        SettingsPage {
            if let history = preferences.history {
                Section {
                    PreferenceToggle(tr("Save clipboard history"), isOn: $preferences.clipboardEnabled)
                    if preferences.clipboardEnabled && !history.isPaused {
                        if !history.hasEnabledTypes {
                            Label(
                                tr("No new copies will be saved. Turn on a content type below."),
                                systemImage: "info.circle"
                            )
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        } else if history.needsClipboardAccess {
                            SettingsActionRow {
                                Button(tr("Permissions")) { preferences.settingsTab = .permissions }
                            } label: {
                                Text(tr("Paste from Other Apps"))
                                Text(tr("Choose Always Allow for Air to save new copies."))
                                    .font(.settingsNote)
                                    .foregroundStyle(.secondary)
                            }
                        } else if let message = history.statusMessage {
                            Label(message, systemImage: "info.circle")
                                .fixedSize(horizontal: false, vertical: true)
                                .foregroundStyle(.secondary)
                        }
                    }
                    DirectPaste(enabled: $preferences.directPasteEnabled)
                } header: {
                    HStack {
                        Text(tr("Clipboard History"))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        if preferences.clipboardEnabled && (history.isPaused || history.hasEnabledTypes) {
                            if history.isPaused {
                                Text(tr("Recording is paused"))
                                    .font(.settingsNote)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Button(history.isPaused ? tr("Resume") : tr("Pause")) {
                                history.isPaused.toggle()
                            }
                            .settingsAction().fixedSize()
                        }
                    }
                } footer: {
                    Text(
                        tr(
                            "History stays on this Mac. Turning off recording keeps saved items until they expire."
                        )
                    )
                }

                CommandSection(preferences: preferences, ids: ["clip"])
                HistoryManagement(history: history, confirmations: preferences.confirmations) {
                    preferences.settingsIssue = $0
                }
            } else {
                ContentUnavailableView {
                    Label(tr("Clipboard History Unavailable"), systemImage: "clipboard")
                } description: {
                    Text(tr("Restart Air to open your history again."))
                }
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

}

extension ClipboardEntry.Kind {
    fileprivate var name: String {
        switch self {
        case .text: tr("Text")
        case .image: tr("Images")
        case .files: tr("File links")
        }
    }

    fileprivate var retentionLabel: String {
        switch self {
        case .text: tr("Keep text for")
        case .image: tr("Keep images for")
        case .files: tr("Keep file links for")
        }
    }

    fileprivate var captureLabel: String {
        switch self {
        case .text: tr("Save text")
        case .image: tr("Save images")
        case .files: tr("Save file links")
        }
    }

    fileprivate func removalMessage(olderThan age: String) -> String {
        switch self {
        case .text: tr("Air will permanently remove unpinned text older than %@.", age)
        case .image: tr("Air will permanently remove unpinned images older than %@.", age)
        case .files: tr("Air will permanently remove unpinned file links older than %@.", age)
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

private struct HistoryManagement: View {
    let history: ClipboardHistory
    let confirmations: ConfirmationPreferences
    @Environment(\.locale) private var locale
    let report: (SettingsIssue) -> Void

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
            Text(tr("Content and retention"))
        } footer: {
            Text(
                tr(
                    "Air saves local file links only. It skips hidden paths, temporary folders and common credential filenames."
                )
            )
        }

        ExcludedApps(history: history, report: report)

        Section {
            SettingsActionRow {
                Picker(
                    tr("Maximum items"),
                    selection: Binding(
                        get: { history.maxItems },
                        set: { count in
                            if count < history.count && count < history.maxItems
                                && confirmations[.reduceClipboard]
                            {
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
                .labelsHidden().fixedSize()
            } label: {
                Text(tr("Maximum items"))
            }
            SettingsActionRow {
                clearControl.disabled(history.count == 0)
            } label: {
                HStack {
                    Text(tr("Saved items"))
                    Spacer()
                    Text(history.count, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text(tr("Storage"))
        } footer: {
            Text(
                tr(
                    "Air removes the oldest unpinned items first. Pinned items never expire and count toward the limit."
                )
            )
        }
        .alert(
            tr("Reduce clipboard history?"),
            isPresented: Binding(
                get: { reduction != nil },
                set: { if !$0 { reduction = nil } }
            ), presenting: reduction
        ) { change in
            Button(tr("Reduce History"), role: .destructive) {
                switch change {
                case .age(let kind, let days): history.setRetentionDays(days, for: kind)
                case .count(let count): history.maxItems = count
                }
            }
            Button(tr("Cancel"), role: .cancel) {}
        } message: { change in
            switch change {
            case .age(let kind, let days):
                Text(kind.removalMessage(olderThan: duration(days)))
            case .count(let count):
                Text(
                    tr(
                        "Air will permanently remove the oldest unpinned items to keep up to %@ items.",
                        count.formatted(.number.locale(locale)))
                )
            }
        }
    }

    private func duration(_ days: Int) -> String {
        days == 1 ? tr("1 day") : tr("%@ days", String(days))
    }

    private func contentRow(_ kind: ClipboardEntry.Kind) -> some View {
        let capture = Binding(
            get: { history.captures(kind) },
            set: { history.setCapture($0, for: kind) })
        let current = history.retentionDays(for: kind)
        let retention = Binding(
            get: { history.retentionDays(for: kind) },
            set: { days in
                if days > 0 && (current == 0 || days < current) && history.count > 0
                    && confirmations[.reduceClipboard]
                {
                    reduction = .age(kind, days)
                } else {
                    history.setRetentionDays(days, for: kind)
                }
            })
        return HStack(spacing: 12) {
            SettingsIconLabel(kind.name, kind.symbol)
            Spacer()
            Picker(kind.retentionLabel, selection: retention) {
                let choices = Set([1, 7, 30, 90, 365, current]).filter { $0 > 0 }
                ForEach(choices.sorted(), id: \.self) { days in
                    Text(duration(days)).tag(days)
                }
                Text(tr("No time limit")).tag(0)
            }
            .labelsHidden()
            .fixedSize()
            Toggle(kind.captureLabel, isOn: capture)
                .controlSize(.mini)
                .labelsHidden()
                .accessibilityAction { capture.wrappedValue.toggle() }
        }
    }

    @ViewBuilder private var clearControl: some View {
        if confirmations[.clearClipboard] {
            Button(tr("Clear History…")) { confirmClear = true }
                .confirmationDialog(tr("Clear clipboard history?"), isPresented: $confirmClear) {
                    clearActions
                } message: {
                    Text(
                        tr(
                            "This permanently deletes saved items from Air. It keeps the current clipboard and the original files."
                        )
                    )
                }
        } else {
            Menu(tr("Clear History")) { clearActions }
        }
    }

    @ViewBuilder private var clearActions: some View {
        Button(tr("Clear Unpinned Items"), role: .destructive) { clear(includingPinned: false) }
        Button(tr("Clear All, Including Pinned Items"), role: .destructive) { clear(includingPinned: true) }
    }

    private func clear(includingPinned: Bool) {
        do { try history.clear(includingPinned: includingPinned) } catch {
            report(.other(error))
        }
    }
}

private struct ExcludedApps: View {
    let history: ClipboardHistory
    let report: (SettingsIssue) -> Void
    @State private var choosing = false

    var body: some View {
        Section {
            ForEach(history.excludedBundleIDs.sorted(), id: \.self) { id in
                ExcludedApp(id: id) { history.excludedBundleIDs.remove(id) }
            }
            Button(tr("Exclude Apps…"), systemImage: "plus") { choosing = true }
                .fileImporter(
                    isPresented: $choosing, allowedContentTypes: [.applicationBundle],
                    allowsMultipleSelection: true
                ) { result in
                    do {
                        var updated = history.excludedBundleIDs
                        for url in try result.get() {
                            guard let id = Bundle(url: url)?.bundleIdentifier else {
                                report(.unrecognized(url.lastPathComponent))
                                continue
                            }
                            updated.insert(id)
                        }
                        history.excludedBundleIDs = updated
                    } catch { report(.other(error)) }
                }
                .fileDialogDefaultDirectory(URL(fileURLWithPath: "/Applications", isDirectory: true))
        } header: {
            Text(tr("Excluded apps"))
        } footer: {
            Text(tr("Air ignores new copies from these apps and items marked as confidential."))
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
            Text(name).fixedSize(horizontal: false, vertical: true).help(id)
            Spacer()
            let removeTitle = tr("Remove %@ from exclusions", name)
            Button(removeTitle, systemImage: "minus.circle", action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help(removeTitle)
        }
        .onAppear { url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }
    }
}
