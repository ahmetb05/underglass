import AppKit
import Carbon

/// A key combination that works in every app.
struct Shortcut: Codable, Equatable, Sendable {
    var keyCode: UInt32
    /// Carbon modifier flags.
    var modifiers: UInt32

    static let standard = Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey))

    private static let modifierKeys: [(flag: NSEvent.ModifierFlags, carbon: Int, symbol: String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘"),
    ]

    private static let namedKeys: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// - Returns: nil without ⌃, ⌥ or ⌘: such a shortcut would swallow ordinary typing.
    init?(event: NSEvent) {
        guard !event.modifierFlags.isDisjoint(with: [.control, .option, .command]) else { return nil }
        keyCode = UInt32(event.keyCode)
        modifiers = Self.modifierKeys.reduce(0) { event.modifierFlags.contains($1.flag) ? $0 | UInt32($1.carbon) : $0 }
    }

    var title: String {
        let symbols = Self.modifierKeys.filter { modifiers & UInt32($0.carbon) != 0 }.map(\.symbol).joined()
        return symbols + (Self.namedKeys[Int(keyCode)] ?? Self.character(for: keyCode) ?? "Key \(keyCode)")
    }

    /// What the key types on the current keyboard layout, so a Turkish keyboard shows its own letters.
    private static func character(for keyCode: UInt32) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { bytes in
            UCKeyTranslate(
                bytes.baseAddress!.assumingMemoryBound(to: UCKeyboardLayout.self), UInt16(keyCode),
                UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask),
                &deadKeys, characters.count, &length, &characters
            )
        }
        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: characters, count: length).uppercased()
    }
}

/// Registers one system-wide shortcut. macOS only reports that combination, so this needs no permission and never
/// sees any other key.
@MainActor
final class ShortcutListener: ObservableObject {
    /// Set when another app already owns the combination.
    @Published private(set) var isTaken = false

    private let action: () -> Void
    private var registration: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private static let signature: OSType = 0x55474C53 // "UGLS"

    init(action: @escaping () -> Void) {
        self.action = action
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            // Carbon delivers hot keys on the main thread.
            MainActor.assumeIsolated {
                Unmanaged<ShortcutListener>.fromOpaque(context).takeUnretainedValue().action()
            }
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    isolated deinit {
        stop()
        if let handler { RemoveEventHandler(handler) }
    }

    func listen(for shortcut: Shortcut) {
        stop()
        let id = EventHotKeyID(signature: Self.signature, id: 1)
        let status = RegisterEventHotKey(
            shortcut.keyCode, shortcut.modifiers, id, GetApplicationEventTarget(), 0, &registration
        )
        isTaken = status != noErr
    }

    /// Also used while a new shortcut is being typed, so the old one does not fire.
    func stop() {
        if let registration { UnregisterEventHotKey(registration) }
        registration = nil
    }
}
