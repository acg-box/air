import SwiftUI

struct KeywordSettings: View {
    let preferences: Preferences
    @Environment(\.keywordColumnWidth) private var keywordWidth
    @State private var query = ""
    @State private var enabled: Bool?
    @State private var confirmReset = false

    var body: some View {
        let matches = preferences.keywordActions.filter { action in
            (enabled == nil || enabled == preferences.isCommandEnabled(action.id)) && matchesSearch(action)
        }
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                SettingsSearchField(placeholder: tr("Search actions or keywords"), text: $query)
                Picker(tr("Show commands"), selection: $enabled) {
                    Text(tr("All")).tag(Bool?.none)
                    Text(tr("Enabled")).tag(Bool?.some(true))
                    Text(tr("Disabled")).tag(Bool?.some(false))
                }
                .labelsHidden()
                .fixedSize()
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 10)
            if matches.isEmpty {
                ContentUnavailableView {
                    Label(tr("No matching keywords"), systemImage: "magnifyingglass")
                } description: {
                    Text(tr("Try a different action or keyword."))
                } actions: {
                    Button(tr("Clear Search")) {
                        query = ""
                        enabled = nil
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                SettingsPage {
                    group(tr("Tools"), matches.filter(\.isTool))
                    group(tr("System"), matches.filter { !$0.isTool })
                    if enabled == nil && query.isEmpty && preferences.keywords != CommandKeywords.defaults {
                        Button(tr("Restore Default Keywords…")) { confirmReset = true }
                            .confirmationDialog(tr("Restore default keywords?"), isPresented: $confirmReset) {
                                Button(tr("Restore Defaults"), role: .destructive) {
                                    preferences.resetKeywords()
                                }
                            } message: {
                                Text(tr("Air replaces custom keywords and keeps your shortcuts."))
                            }
                    }
                }
            }
        }
    }

    private func matchesSearch(_ action: ShortcutAction) -> Bool {
        ShortcutFilter(text: query).matches(action, shortcut: nil, keyword: preferences.keywords[action.id])
    }

    @ViewBuilder private func group(_ name: String, _ actions: [ShortcutAction]) -> some View {
        if !actions.isEmpty {
            Section {
                ForEach(actions) { action in
                    ShortcutRow(preferences: preferences, action: action, showKeyword: true) {
                        if !matchesSearch(action) { query = preferences.keywords[action.id] }
                    }
                }
            } header: {
                HStack(spacing: 10) {
                    Text(name).font(.settingsSection).foregroundStyle(.primary)
                    Spacer(minLength: 0)
                    Text(tr("Keyword")).frame(width: keywordWidth)
                    Text(tr("Shortcut")).frame(width: CommandColumns.shortcut)
                    Text(tr("On")).frame(width: CommandColumns.toggle)
                }
                .font(.settingsLabel)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            }
        }
    }
}

struct KeywordRow: View {
    let preferences: Preferences
    @Environment(\.keywordColumnWidth) private var keywordWidth
    let action: ShortcutAction
    var didSave: () -> Void = {}
    @State private var draft = ""
    @State private var selection: TextSelection?
    @State private var editing = false
    @State private var hovered = false
    @FocusState private var focused: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    private var word: String { preferences.keywords[action.id] }
    private var preset: String { CommandKeywords.defaults[action.id] }
    private var title: String { tr("Edit keyword for %@", action.title) }

    var body: some View {
        HStack(spacing: 0) {
            TextField(tr("Keyword"), text: $draft, selection: $selection, axis: .vertical)
                .lineLimit(1...4)
                .padding(.vertical, 3)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .padding(.leading, 7)
                .padding(.trailing, 2)
                .accessibilityLabel(title)
                .help(tr("%@ · %@", title, word))
                .focused($focused)
                .onAppear { draft = word }
                .onChange(of: focused) {
                    if focused {
                        editing = true
                        selection = TextSelection(range: draft.startIndex..<draft.endIndex)
                    } else if editing {
                        save(draft)
                    }
                }
                .onChange(of: draft) { if focused { clearProblem() } }
                .onSubmit { save(draft) }
                .onExitCommand {
                    editing = false
                    draft = word
                    focused = false
                    clearProblem()
                }
            if !focused {
                if word == preset {
                    Button {
                        focused = true
                    } label: {
                        Image(systemName: "pencil").font(.system(size: 10)).foregroundStyle(.secondary)
                            .opacity(hovered || contrast == .increased ? 1 : 0)
                            .frame(width: 22, height: 24)
                            .contentShape(.rect)
                    }
                    .accessibilityHidden(true)
                    .help(tr("%@ · %@", title, word))
                } else {
                    Button {
                        save(preset)
                    } label: {
                        Image(systemName: "arrow.counterclockwise").font(.system(size: 10)).foregroundStyle(
                            .secondary
                        )
                        .frame(width: 22, height: 24)
                        .contentShape(.rect)
                    }
                    .accessibilityLabel(tr("Use %@ for %@", preset, action.title))
                    .help(tr("%@ · %@", tr("Use Default"), preset))
                }
            }
        }
        .buttonStyle(.plain)
        .font(.settingsLabel.monospaced())
        .frame(width: keywordWidth)
        .frame(minHeight: 24)
        .background {
            let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
            let outline =
                editing ? Color.accentColor : Color.primary.opacity(contrast == .increased ? 0.5 : 0)
            shape.fill(
                editing ? Color.accentColor.opacity(0.12) : Color.primary.opacity(hovered ? 0.09 : 0.04)
            )
            .overlay(shape.strokeBorder(outline, lineWidth: editing ? 1.5 : 1))
            .padding(.vertical, 1)
        }
        .onHover { hovered = $0 }
        .onChange(of: word) { draft = word }
        .onDisappear { if editing { save(draft) } }
    }

    private func save(_ value: String) {
        do {
            if value != word {
                try preferences.setKeyword(value, for: action.id)
                didSave()
            }
            editing = false
            draft = word
            focused = false
            clearProblem()
        } catch {
            preferences.settingsIssue = .other(KeywordProblem(action: action, error: error))
            editing = focused
            if !focused { draft = word }
        }
    }

    private func clearProblem() {
        if case .other(let issue as KeywordProblem) = preferences.settingsIssue, issue.action.id == action.id
        {
            preferences.settingsIssue = nil
        }
    }

    private struct KeywordProblem: LocalizedError {
        let action: ShortcutAction
        let error: Error
        var errorDescription: String? { tr("%@ · %@", action.title, error.localizedDescription) }
    }
}
