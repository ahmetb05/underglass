import AppKit
import Combine

/// Creates the parts of the app and connects them.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = Preferences()
    private lazy var metrics = MetricsStore(preferences: preferences)
    private lazy var statusItem = StatusItemController(preferences: preferences)
    private lazy var panel = PanelController(metrics: metrics, preferences: preferences)
    private lazy var shortcut = ShortcutListener { [weak self] in self?.togglePanel() }
    private lazy var settings = SettingsWindowController(preferences: preferences, shortcut: shortcut)
    private var subscription: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        metrics.onReading = { [weak self] in self?.statusItem.show($0) }
        statusItem.onToggle = { [weak self] in self?.togglePanel() }
        statusItem.onOpenSettings = { [weak self] in self?.settings.show() }
        panel.onOpenSettings = { [weak self] in self?.settings.show() }
        subscription = preferences.$shortcut.removeDuplicates().sink { [weak self] in self?.shortcut.listen(for: $0) }

        // Opened by hand, from Spotlight or Finder, the app should show something. At login it should not.
        if !Self.wasOpenedAtLogin {
            // The status item gets its place in the menu bar on the next turn of the run loop.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.openPanel() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openPanel()
        return false
    }

    private func togglePanel() { panel.toggle(below: statusItem.button) }
    private func openPanel() { panel.open(below: statusItem.button) }

    private static var wasOpenedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.eventID == kAEOpenApplication
            && event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }
}

@main
enum UnderglassApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
