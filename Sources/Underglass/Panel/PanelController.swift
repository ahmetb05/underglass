import AppKit
import Carbon
import Combine
import SwiftUI

/// Which metric is open and what is highlighted.
@MainActor
final class PanelSelection: ObservableObject {
    @Published var opened: Metric?
    @Published var highlighted: PanelRow?
}

/// Everything that can be highlighted.
enum PanelRow: Hashable {
    case metric(Metric)
    case app(String)
    case settings
}

/// Shows and hides the glass panel under the menu bar item.
@MainActor
final class PanelController {
    var onOpenSettings: (() -> Void)?

    private let metrics: MetricsStore
    private let preferences: Preferences
    private let selection = PanelSelection()
    private lazy var panel = makePanel()
    private var clickMonitor: Any?
    private weak var anchor: NSStatusBarButton?
    private var isOpen = false
    private var subscriptions: Set<AnyCancellable> = []

    init(metrics: MetricsStore, preferences: Preferences) {
        self.metrics = metrics
        self.preferences = preferences
        selection.$opened.removeDuplicates()
            .sink { [weak metrics] in metrics?.setNeedsApps($0?.listsApps ?? false) }
            .store(in: &subscriptions)
    }

    func toggle(below button: NSStatusBarButton?) {
        if isOpen { close() } else { open(below: button) }
    }

    func open(below button: NSStatusBarButton?) {
        guard !isOpen else { return }
        isOpen = true
        anchor = button
        selection.highlighted = nil
        selection.opened = nil
        metrics.panelDidOpen()

        position(below: button)
        button?.highlight(true)
        panel.alphaValue = 0
        // The panel takes the keyboard without activating Underglass, so the app in front stays in front.
        panel.makeKeyAndOrderFront(nil)
        fade(to: 1, duration: 0.12)
        // Reports only that a click happened elsewhere. Unlike watching the keyboard, this needs no permission.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close(unlessOverAnchor: true) }
        }
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        clickMonitor.map(NSEvent.removeMonitor)
        clickMonitor = nil
        anchor?.highlight(false)
        metrics.panelDidClose()
        fade(to: 0, duration: 0.16) { [weak self] in
            guard let self, !isOpen else { return }
            panel.orderOut(nil)
        }
    }

    /// A click on the menu bar item closes the panel by itself; closing here too would open it again.
    private func close(unlessOverAnchor: Bool) {
        if unlessOverAnchor, let anchor, let window = anchor.window,
           window.convertToScreen(anchor.convert(anchor.bounds, to: nil)).contains(NSEvent.mouseLocation) { return }
        close()
    }

    private func fade(to alpha: CGFloat, duration: TimeInterval, completion: (@MainActor () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : duration
            panel.animator().alphaValue = alpha
        } completionHandler: {
            MainActor.assumeIsolated { completion?() }
        }
    }

    // MARK: - Window

    private func makePanel() -> GlassPanel {
        let content = PanelView(
            metrics: metrics,
            selection: selection,
            onOpenApp: { [weak self] in self?.bringForward($0) },
            onOpenSettings: { [weak self] in self?.openSettings() }
        )
        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []
        let panel = GlassPanel(content: hosting)
        panel.onKey = { [weak self] in self?.handle($0) ?? false }
        panel.onResignKey = { [weak self] in self?.close(unlessOverAnchor: true) }
        preferences.$appearance.sink { [weak panel] in panel?.appearance = $0.nsAppearance }.store(in: &subscriptions)
        return panel
    }

    /// The window is a clear canvas as tall as the panel can get. Only the glass on it changes size, so opening a
    /// metric animates in one place instead of in a window and its content separately.
    private func position(below button: NSStatusBarButton?) {
        let window = button?.window
        guard let screen = window?.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let size = NSSize(
            width: PanelView.width + 2 * PanelView.margin,
            height: min(PanelView.maximumHeight + 2 * PanelView.margin, visible.height)
        )
        let anchorX = window.map { $0.frame.midX } ?? visible.maxX
        let x = min(max(anchorX - size.width / 2, visible.minX - PanelView.margin + 8), visible.maxX - size.width + PanelView.margin - 8)
        let top = visible.maxY - 6 + PanelView.margin
        panel.setFrame(NSRect(x: x.rounded(), y: top - size.height, width: size.width, height: size.height), display: true)
    }

    // MARK: - Actions

    private func openSettings() {
        close()
        onOpenSettings?()
    }

    private func bringForward(_ pid: pid_t) {
        close()
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        // Opening an app that is already open brings it forward, and works from an app that is not in front itself.
        if let url = app.bundleURL {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        } else {
            app.activate()
        }
    }

    // MARK: - Keyboard

    private func handle(_ event: NSEvent) -> Bool {
        let hasCommand = event.modifierFlags.contains(.command)
        switch Int(event.keyCode) {
        case kVK_Escape:
            if let opened = selection.opened { selection.toggle(opened) } else { close() }
        case kVK_DownArrow: moveHighlight(down: 1)
        case kVK_UpArrow: moveHighlight(down: -1)
        case kVK_RightArrow: moveHighlight(right: 1)
        case kVK_LeftArrow: moveHighlight(right: -1)
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space: activateHighlighted()
        default:
            switch event.charactersIgnoringModifiers {
            case "," where hasCommand: openSettings()
            case "q" where hasCommand: NSApp.terminate(nil)
            default: return false
            }
        }
        return true
    }

    /// What the arrow keys walk through, as it is laid out on screen.
    private var rows: [[PanelRow]] {
        guard let opened = selection.opened else {
            return metrics.overviewRows.map { $0.map(PanelRow.metric) } + [[.settings]]
        }
        let apps = opened.listsApps ? metrics.topApps(for: opened).filter { $0.pid != nil } : []
        return [[.metric(opened)]] + apps.map { [.app($0.id)] }
    }

    private func moveHighlight(down: Int = 0, right: Int = 0) {
        let rows = rows
        guard let current = selection.highlighted, let row = rows.firstIndex(where: { $0.contains(current) }) else {
            selection.highlighted = (down < 0 ? rows.last : rows.first)?.first
            return
        }
        let next = rows[(row + down + rows.count) % rows.count]
        let column = (rows[row].firstIndex(of: current) ?? 0) + right
        selection.highlighted = next[min(max(0, column), next.count - 1)]
    }

    private func activateHighlighted() {
        switch selection.highlighted {
        case .metric(let metric): selection.toggle(metric)
        case .app(let id): pid_t(id).map(bringForward)
        case .settings: openSettings()
        case nil: break
        }
    }
}

extension PanelSelection {
    func toggle(_ metric: Metric) {
        withAnimation(PanelMotion.resize) { opened = opened == metric ? nil : metric }
    }
}

/// A borderless window that can take the keyboard.
private final class GlassPanel: NSPanel {
    var onKey: ((NSEvent) -> Bool)?
    var onResignKey: (() -> Void)?

    init(content: NSView) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        contentView = content
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKey?(event) == true { return }
        super.sendEvent(event)
    }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }
}
