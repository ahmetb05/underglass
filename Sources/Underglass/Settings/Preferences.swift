import AppKit
import Combine

/// The user's choices, kept in the app's own defaults.
@MainActor
final class Preferences: ObservableObject {
    enum Appearance: String, CaseIterable, Identifiable {
        case light, dark, system

        var id: Self { self }
        var title: String {
            switch self {
            case .light: "Light"
            case .dark: "Dark"
            case .system: "Match System"
            }
        }
        var nsAppearance: NSAppearance? {
            switch self {
            case .light: NSAppearance(named: .aqua)
            case .dark: NSAppearance(named: .darkAqua)
            case .system: nil
            }
        }
    }

    private enum Key {
        static let appearance = "Appearance"
        static let menuBarItems = "MenuBarItems"
        static let refreshInterval = "RefreshInterval"
        static let shortcut = "Shortcut"
    }

    @Published var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: Key.appearance) } }
    @Published var menuBarItems: Set<MenuBarItem> {
        didSet { defaults.set(menuBarItems.map(\.rawValue).sorted(), forKey: Key.menuBarItems) }
    }
    /// Seconds between readings while the panel is closed.
    @Published var refreshInterval: Double { didSet { defaults.set(refreshInterval, forKey: Key.refreshInterval) } }
    @Published var shortcut: Shortcut {
        didSet { defaults.set(try? JSONEncoder().encode(shortcut), forKey: Key.shortcut) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = defaults.string(forKey: Key.appearance).flatMap(Appearance.init) ?? .light
        menuBarItems = defaults.stringArray(forKey: Key.menuBarItems)
            .map { Set($0.compactMap(MenuBarItem.init)) } ?? Set(MenuBarItem.allCases)
        let interval = defaults.double(forKey: Key.refreshInterval)
        refreshInterval = interval > 0 ? interval : 5
        shortcut = defaults.data(forKey: Key.shortcut)
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard
    }
}
