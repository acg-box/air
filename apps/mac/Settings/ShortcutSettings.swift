import SwiftUI

struct ShortcutSettings: View {
    let preferences: Preferences
    @Binding var filter: ShortcutFilter
    @State private var confirmReset = false

    private var query: Binding<String> {
        Binding(
            get: { filter.key?.displayString ?? filter.text },
            set: {
                filter.key = nil
                filter.text = $0
            })
    }

    var body: some View {
        let matches = preferences.actions.filter {
            filter.matches($0, shortcut: preferences.shortcut($0), keywords: preferences.keywords[$0.id])
        }
        VStack(spacing: 0) {
            controls
            if matches.isEmpty {
                ContentUnavailableView {
                    Label("No matching shortcuts", systemImage: "keyboard")
                } description: {
                    if let key = filter.key, filter.scope == .all {
                        Text("No global shortcut in Air uses \(key.displayString).")
                    } else {
                        Text("Try a different action, key, or filter.")
                    }
                } actions: {
                    Button("Clear Search") { filter = ShortcutFilter() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Form {
                    if !preferences.conflicts.isEmpty {
                        SettingsActionRow {
                            Button("Try Again") { preferences.registerShortcuts() }
                        } label: {
                            Label("Some shortcuts are unavailable", systemImage: "exclamationmark.triangle")
                            Text("Release them in the other app or choose different keys.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    if matches.contains(where: { $0.id == ShortcutAction.openAir.id }) {
                        Section {
                            ShortcutRow(preferences: preferences, action: .openAir)
                        } footer: {
                            Text("Click a shortcut to change it. Esc cancels and Delete clears it.")
                        }
                    }
                    group("Tools", matches.filter(\.isTool))
                    group("System", matches.filter { SystemAction(rawValue: $0.id) != nil })
                    if filter == ShortcutFilter() {
                        Button("Restore Default Shortcuts…") { confirmReset = true }
                            .confirmationDialog("Restore default shortcuts?", isPresented: $confirmReset) {
                                Button("Restore Defaults", role: .destructive) {
                                    preferences.resetShortcuts()
                                }
                            } message: {
                                Text("Open Air will use ⌘Space. All other global shortcuts will be cleared.")
                            }
                    }
                }
            }
        }
    }

    @ViewBuilder private func group(_ name: String, _ actions: [ShortcutAction]) -> some View {
        if !actions.isEmpty {
            Section(name) {
                ForEach(actions) { action in
                    ShortcutRow(preferences: preferences, action: action)
                }
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            SettingsSearchField(placeholder: "Search actions or keys", text: query)
            CaptureButton(
                label: "Find", shortcut: nil, manager: preferences.keys, begin: {},
                commit: { key in
                    filter = ShortcutFilter(key: key)
                }, lookup: true
            )
            .frame(width: 118, height: 28)
            .help("Listen for one shortcut to find its action in Air. Esc cancels.")
            Picker("Show shortcuts", selection: $filter.scope) {
                ForEach(ShortcutScope.allCases, id: \.self) { scope in
                    Text(scope.rawValue).tag(scope)
                }
            }
            .labelsHidden()
            .frame(width: 116)
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
    }
}
