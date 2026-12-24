import AppKit
import Carbon
import SwiftUI

/// Shows the shortcut; click it and type to change it. Escape keeps the old one.
struct ShortcutField: NSViewRepresentable {
    @Binding var shortcut: Shortcut
    let listener: ShortcutListener

    func makeNSView(context: Context) -> RecorderButton { RecorderButton() }

    func updateNSView(_ button: RecorderButton, context: Context) {
        button.shortcut = shortcut
        button.onStart = { listener.stop() }
        button.onFinish = { recorded in
            // Listening resumes either way: a change of shortcut triggers it, keeping the old one does not.
            if let recorded, recorded != shortcut { shortcut = recorded } else { listener.listen(for: shortcut) }
        }
    }

    final class RecorderButton: NSButton {
        var shortcut = Shortcut.standard { didSet { updateTitle() } }
        var onStart: (() -> Void)?
        var onFinish: ((Shortcut?) -> Void)?
        private var isRecording = false { didSet { updateTitle() } }

        init() {
            super.init(frame: .zero)
            bezelStyle = .push
            target = self
            action = #selector(toggleRecording)
            setAccessibilityLabel("Keyboard shortcut")
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Not used from a nib") }

        override var acceptsFirstResponder: Bool { true }

        private func updateTitle() { title = isRecording ? "Type a shortcut" : shortcut.title }

        @objc private func toggleRecording() {
            if isRecording {
                finish(nil)
            } else {
                window?.makeFirstResponder(self)
                isRecording = true
                onStart?()
            }
        }

        private func finish(_ recorded: Shortcut?) {
            guard isRecording else { return }
            isRecording = false
            onFinish?(recorded)
        }

        private func record(_ event: NSEvent) {
            if Int(event.keyCode) == kVK_Escape {
                finish(nil)
            } else if let recorded = Shortcut(event: event) {
                finish(recorded)
            } else {
                NSSound.beep()
            }
        }

        override func keyDown(with event: NSEvent) {
            if isRecording { record(event) } else { super.keyDown(with: event) }
        }

        /// Combinations with ⌘ arrive here instead of in `keyDown`.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard isRecording else { return super.performKeyEquivalent(with: event) }
            record(event)
            return true
        }

        override func resignFirstResponder() -> Bool {
            finish(nil)
            return super.resignFirstResponder()
        }
    }
}
