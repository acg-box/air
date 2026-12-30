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
            filter.matches($0, shortcut: preferences.shortcut($0), keyword: preferences.keywords[$0.id])
        }
        VStack(spacing: 0) {
            controls
            if matches.isEmpty {
                ContentUnavailableView {
                    Label(tr("No matching shortcuts"), systemImage: "keyboard")
                } description: {
                    if let key = filter.key, filter.scope == .all {
                        Text(tr("No global shortcut in Air uses %@.", key.displayString))
                    } else {
                        Text(tr("Try a different action, key, or filter."))
                    }
                } actions: {
                    Button(tr("Clear Search")) { filter = ShortcutFilter() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Form {
                    if !preferences.conflicts.isEmpty {
                        SettingsActionRow {
                            Button(tr("Try Again")) { preferences.registerShortcuts() }
                        } label: {
                            Label(
                                tr("Some shortcuts are unavailable"), systemImage: "exclamationmark.triangle")
                            Text(tr("Release them in the other app or choose different keys."))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    if matches.contains(where: { $0.id == ShortcutAction.openAir.id }) {
                        Section {
                            ShortcutRow(preferences: preferences, action: .openAir)
                        } footer: {
                            Text(tr("Click a shortcut to change it. Esc cancels and Delete clears it."))
                        }
                    }
                    group(tr("Tools"), matches.filter(\.isTool))
                    group(tr("System"), matches.filter { SystemAction(rawValue: $0.id) != nil })
                    if filter == ShortcutFilter() {
                        Button(tr("Restore Default Shortcuts…")) { confirmReset = true }
                            .confirmationDialog(tr("Restore default shortcuts?"), isPresented: $confirmReset)
                        {
                            Button(tr("Restore Defaults"), role: .destructive) {
                                preferences.resetShortcuts()
                            }
                        } message: {
                            Text(tr("Open Air will use ⌘Space. All other global shortcuts will be cleared."))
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
            SettingsSearchField(placeholder: tr("Search actions or keys"), text: query)
            CaptureButton(
                label: tr("Find"), shortcut: nil, manager: preferences.keys, begin: {},
                commit: { key in
                    filter = ShortcutFilter(key: key)
                }, lookup: true
            )
            .frame(width: 118, height: 28)
            .help(tr("Listen for one shortcut to find its action in Air. Esc cancels."))
            Picker(tr("Show shortcuts"), selection: $filter.scope) {
                ForEach(ShortcutScope.allCases, id: \.self) { scope in
                    Text(scope.title).tag(scope)
                }
            }
            .labelsHidden()
            .frame(width: 116)
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
    }
}
