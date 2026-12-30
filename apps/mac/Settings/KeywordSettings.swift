import SwiftUI

struct KeywordSettings: View {
    let preferences: Preferences
    @State private var query = ""
    @State private var confirmReset = false

    var body: some View {
        let matches = preferences.keywordActions.filter(matchesSearch)
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                SettingsSearchField(placeholder: tr("Search actions or keywords"), text: $query)
                Text(tr("Type letters in order. By default, df matches define."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 10)
            if matches.isEmpty {
                ContentUnavailableView {
                    Label(tr("No matching keywords"), systemImage: "magnifyingglass")
                } description: {
                    Text(tr("Try a different action or keyword."))
                } actions: {
                    Button(tr("Clear Search")) { query = "" }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                SettingsPage {
                    group(tr("Tools"), matches.filter(\.isTool))
                    group(tr("System"), matches.filter { !$0.isTool })
                    if query.isEmpty && preferences.keywords != CommandKeywords.defaults {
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
            Section(name) {
                ForEach(actions) { action in
                    KeywordRow(preferences: preferences, action: action) {
                        if !matchesSearch(action) { query = preferences.keywords[action.id] }
                    }
                }
            }
        }
    }
}

struct KeywordRow: View {
    let preferences: Preferences
    let action: ShortcutAction
    var inline = false
    var didSave: () -> Void = {}
    @State private var editing = false

    var body: some View {
        let word = preferences.keywords[action.id]
        Button {
            editing = true
        } label: {
            HStack(spacing: 8) {
                if !inline {
                    SettingsIconLabel(action.title, action.symbol)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                }
                Text(verbatim: word)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Image(systemName: "pencil").font(.caption).foregroundStyle(.secondary)
            }
            .frame(minHeight: 24)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Edit keyword for %@", action.title))
        .accessibilityValue(word)
        .help(tr("Edit keyword for %@", action.title))
        .sheet(isPresented: $editing) {
            KeywordEditor(preferences: preferences, action: action, draft: word, didSave: didSave)
        }
    }
}

private struct KeywordEditor: View {
    let preferences: Preferences
    let action: ShortcutAction
    @State var draft: String
    let didSave: () -> Void
    @State private var problem: String?
    @FocusState private var editing: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(action.title, systemImage: action.symbol)
                .font(.headline)
            TextField(tr("Keyword"), text: $draft)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .focused($editing)
                .onChange(of: draft) { problem = nil }
                .onSubmit(save)
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(
                    action.id == "="
                        ? tr("Enter one English keyword. The = sign always works.")
                        : tr("Enter one English keyword without spaces.")
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button(tr("Use Default")) {
                    draft = CommandKeywords.defaults[action.id]
                    editing = true
                }
                .disabled(draft == CommandKeywords.defaults[action.id])
                Spacer()
                Button(tr("Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(tr("Save"), action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft == preferences.keywords[action.id])
            }
            .padding(.top, 4)
        }
        .frame(width: 340)
        .padding(20)
        .defaultFocus($editing, true)
    }

    private func save() {
        do {
            try preferences.setKeyword(draft, for: action.id)
            didSave()
            dismiss()
        } catch {
            problem = error.localizedDescription
            editing = true
        }
    }
}
