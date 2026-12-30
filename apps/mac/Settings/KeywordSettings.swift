import SwiftUI

struct KeywordSettings: View {
    let preferences: Preferences
    @State private var query = ""
    @State private var confirmReset = false

    var body: some View {
        let matches = preferences.keywordActions.filter(matchesSearch)
        VStack(spacing: 0) {
            SettingsSearchField(placeholder: "Search actions or keywords", text: $query)
                .padding(.horizontal, 20)
                .padding(.top, 10)
            if matches.isEmpty {
                ContentUnavailableView {
                    Label("No matching keywords", systemImage: "magnifyingglass")
                } description: {
                    Text("Try a different action or keyword.")
                } actions: {
                    Button("Clear Search") { query = "" }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Form {
                    group("Tools", matches.filter(\.isTool))
                    group("System", matches.filter { !$0.isTool })
                    if query.isEmpty && preferences.keywords != CommandKeywords.defaults {
                        Button("Restore Default Keywords…") { confirmReset = true }
                            .confirmationDialog("Restore default keywords?", isPresented: $confirmReset) {
                                Button("Restore Defaults", role: .destructive) { preferences.resetKeywords() }
                            } message: {
                                Text("This replaces all your custom keywords. Your shortcuts stay the same.")
                            }
                    }
                }
            }
        }
    }

    private func matchesSearch(_ action: ShortcutAction) -> Bool {
        let terms = query.split(whereSeparator: \.isWhitespace)
        if terms.isEmpty { return true }
        let names =
            [action.title, action.launcherTitle] + action.synonyms + preferences.keywords[action.id]
        return terms.allSatisfy { term in names.contains { $0.localizedStandardContains(term) } }
    }

    @ViewBuilder private func group(_ name: String, _ actions: [ShortcutAction]) -> some View {
        if !actions.isEmpty {
            Section(name) {
                ForEach(actions) { action in
                    KeywordRow(preferences: preferences, action: action) {
                        if !matchesSearch(action) {
                            query = preferences.keywords[action.id].first ?? action.title
                        }
                    }
                }
            }
        }
    }
}

struct KeywordRow: View {
    let preferences: Preferences
    let action: ShortcutAction
    var title: String?
    var didSave: () -> Void = {}
    @State private var editing = false

    var body: some View {
        let words = preferences.keywords[action.id].joined(separator: ", ")
        let value = words.isEmpty ? "None" : words
        Button {
            editing = true
        } label: {
            HStack(spacing: 8) {
                Label(title ?? action.title, systemImage: title == nil ? action.symbol : "textformat")
                    .layoutPriority(1)
                Spacer(minLength: 4)
                Text(value).foregroundStyle(.secondary).lineLimit(1)
                Image(systemName: "pencil").foregroundStyle(.secondary)
            }
            .frame(minHeight: 24)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Edit keywords for \(action.title)")
        .accessibilityValue(value)
        .help("Edit keywords for \(action.title)\n\(value)")
        .sheet(isPresented: $editing) {
            KeywordEditor(preferences: preferences, action: action, draft: words, didSave: didSave)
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

    private var words: [String] {
        draft.split { $0.isWhitespace || ",，、".contains($0) }.map(String.init)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(action.title, systemImage: action.symbol)
                .font(.headline)
            TextField("Keywords", text: $draft)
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
                Text(hint)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Use Defaults") {
                    draft = CommandKeywords.defaults[action.id].joined(separator: ", ")
                    editing = true
                }
                .disabled(words == CommandKeywords.defaults[action.id])
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(words == preferences.keywords[action.id])
            }
            .padding(.top, 4)
        }
        .frame(width: 380)
        .padding(20)
        .defaultFocus($editing, true)
    }

    private var hint: String {
        if action.id == "=" { return "Separate keywords with commas or spaces. = always works." }
        if !action.isTool {
            return "Separate keywords with commas or spaces. Clear the field to remove them."
        }
        return "Separate keywords with commas or spaces. Air uses the first one when you open this tool."
    }

    private func save() {
        do {
            try preferences.setKeywords(words, for: action.id)
            didSave()
            dismiss()
        } catch {
            problem = error.localizedDescription
            editing = true
        }
    }
}
