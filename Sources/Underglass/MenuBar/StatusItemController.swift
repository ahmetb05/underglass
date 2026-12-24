import AppKit
import Combine

/// What can be shown in the menu bar.
enum MenuBarItem: String, CaseIterable, Identifiable {
    case cpu, memory, power

    var id: Self { self }
    var title: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "Memory"
        case .power: "Power"
        }
    }
    var label: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "MEM"
        case .power: "PWR"
        }
    }
    func value(in readings: Readings) -> String {
        switch self {
        case .cpu: Format.percent(readings.cpu.total)
        case .memory: Format.percent(readings.memory.usedShare)
        case .power: readings.watts.map { String(format: $0 >= 10 ? "%.0fW" : "%.1fW", $0) } ?? "—W"
        }
    }
}

/// The readings in the menu bar.
@MainActor
final class StatusItemController: NSObject {
    var onToggle: (() -> Void)?
    var onOpenSettings: (() -> Void)?

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let preferences: Preferences
    private var readings = Readings()
    /// The values on screen.
    private var drawn: [String]?
    private var subscription: AnyCancellable?

    init(preferences: Preferences) {
        self.preferences = preferences
        super.init()
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        subscription = preferences.$menuBarItems.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.redraw() }
    }

    var button: NSStatusBarButton? { item.button }

    /// macOS keeps a copy of the item for every desktop and redraws all of them together, which costs more than taking
    /// the readings. So it is only drawn again when it would say something else.
    func show(_ readings: Readings) {
        self.readings = readings
        if shownItems.map({ $0.value(in: readings) }) != drawn { redraw() }
    }

    private var shownItems: [MenuBarItem] { MenuBarItem.allCases.filter(preferences.menuBarItems.contains) }

    private func redraw() {
        let items = shownItems
        drawn = items.map { $0.value(in: readings) }
        let image = items.isEmpty ? Self.symbol : Self.image(of: items, in: readings)
        item.length = items.isEmpty ? NSStatusItem.squareLength : image?.size.width ?? NSStatusItem.variableLength
        item.button?.image = image
        item.button?.setAccessibilityLabel(
            (["Underglass"] + items.map { "\($0.label) \($0.value(in: readings))" }).joined(separator: ", ")
        )
    }

    /// Stands in when every reading is turned off, so there is always something to click.
    private static let symbol = NSImage(systemSymbolName: "chart.bar.fill", accessibilityDescription: "Underglass")

    /// CPU and memory as two lines, then a hairline and power as a column. A reading whose partner is turned off
    /// becomes a column as well. Everything has a fixed place, so nothing ever shifts.
    private static func image(of items: [MenuBarItem], in readings: Readings) -> NSImage {
        let stacked = items.contains(.cpu) && items.contains(.memory) ? [MenuBarItem.cpu, .memory] : []
        let columns = items.filter { !stacked.contains($0) }
        let stackWidth: CGFloat = stacked.isEmpty ? 0 : 60
        let columnWidth: CGFloat = 34
        let size = NSSize(width: stackWidth + columnWidth * CGFloat(columns.count), height: 22)

        let image = NSImage(size: size, flipped: false) { _ in
            let label: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 7.5, weight: .semibold),
                .foregroundColor: NSColor.black.withAlphaComponent(0.76),
                .kern: 0.2,
            ]
            let value: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium),
                .foregroundColor: NSColor.black,
            ]
            let lines: [CGFloat] = [15.2, 6.6]

            /// - Parameter anchor: which point of the text sits at `x`: 0 its left end, 0.5 its middle, 1 its right end.
            func draw(_ text: String, _ attributes: [NSAttributedString.Key: Any], x: CGFloat, anchor: CGFloat, middle: CGFloat) {
                let size = text.size(withAttributes: attributes)
                func onPixel(_ value: CGFloat) -> CGFloat { (value * 2).rounded() / 2 }
                text.draw(
                    at: NSPoint(x: onPixel(x - size.width * anchor), y: onPixel(middle - size.height / 2)),
                    withAttributes: attributes
                )
            }

            for (item, line) in zip(stacked, lines) {
                draw(item.label, label, x: 3, anchor: 0, middle: line)
                draw(item.value(in: readings), value, x: 55, anchor: 1, middle: line)
            }
            for (index, item) in columns.enumerated() {
                let left = stackWidth + columnWidth * CGFloat(index)
                if left > 0 {
                    NSColor.black.withAlphaComponent(0.28).setFill()
                    NSRect(x: left, y: 4.5, width: 0.5, height: 13).fill()
                }
                draw(item.label, label, x: left + 17.5, anchor: 0.5, middle: lines[0])
                draw(item.value(in: readings), value, x: left + 17.5, anchor: 0.5, middle: lines[1])
            }
            return true
        }
        // A template: macOS colors it to suit the menu bar.
        image.isTemplate = true
        return image
    }

    // MARK: - Clicks

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else {
            onToggle?()
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Underglass", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    @objc private func openSettings() { onOpenSettings?() }
}
