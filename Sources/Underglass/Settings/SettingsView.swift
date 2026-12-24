import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var shortcut: ShortcutListener
    @ObservedObject var loginItem: LoginItem

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: $loginItem.isEnabled)
                Picker("Appearance", selection: $preferences.appearance) {
                    ForEach(Preferences.Appearance.allCases) { Text($0.title).tag($0) }
                }
                LabeledContent("Keyboard shortcut") {
                    ShortcutField(shortcut: $preferences.shortcut, listener: shortcut).fixedSize()
                }
            } footer: {
                if shortcut.isTaken {
                    footnote("Another app already uses \(preferences.shortcut.title). Choose a different shortcut.")
                } else if loginItem.failed {
                    footnote("macOS did not allow this. Move Underglass to the Applications folder and try again.")
                }
            }

            Section("Show in menu bar") {
                ForEach(MenuBarItem.allCases) { item in
                    Toggle(item.title, isOn: isShown(item))
                }
            }

            Section {
                Picker("Update menu bar", selection: $preferences.refreshInterval) {
                    Text("Every 3 seconds").tag(3.0)
                    Text("Every 5 seconds").tag(5.0)
                    Text("Every 10 seconds").tag(10.0)
                }
            } footer: {
                footnote("Updating less often saves energy. In Low Power Mode, Underglass updates half as often.")
            }

            Section {
                // Opens in the browser: the app itself has no network access to look for updates with.
                LabeledContent("Version \(Self.version)") {
                    Link("Check for updates", destination: Self.releases)
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }

    private static let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
    private static let releases = URL(string: "https://github.com/ahmetb05/underglass/releases/latest")!

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func isShown(_ item: MenuBarItem) -> Binding<Bool> {
        Binding {
            preferences.menuBarItems.contains(item)
        } set: { shown in
            if shown { preferences.menuBarItems.insert(item) } else { preferences.menuBarItems.remove(item) }
        }
    }
}
