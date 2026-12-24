import AppKit
import Combine
import SwiftUI

@MainActor
final class SettingsWindowController {
    private let preferences: Preferences
    private let shortcut: ShortcutListener
    private var window: NSWindow?
    private var subscription: AnyCancellable?

    init(preferences: Preferences, shortcut: ShortcutListener) {
        self.preferences = preferences
        self.shortcut = shortcut
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let content = NSHostingController(
            rootView: SettingsView(preferences: preferences, shortcut: shortcut, loginItem: LoginItem())
        )
        content.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: content)
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.title = "Underglass Settings"
        window.isReleasedWhenClosed = false
        window.center()
        subscription = preferences.$appearance.sink { [weak window] in window?.appearance = $0.nsAppearance }
        return window
    }
}
