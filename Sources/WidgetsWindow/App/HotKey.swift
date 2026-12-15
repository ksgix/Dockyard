// The system-wide shortcut. Carbon's hot keys need no permission, and the key press
// doesn't reach the app you're in.
import AppKit
import Carbon.HIToolbox

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    /// `NSEvent.ModifierFlags` raw value: only ⌘ ⌥ ⌃ ⇧.
    var modifiers: UInt
    /// The key as typed on the keyboard it was recorded on, e.g. "W".
    var key: String

    static let standard = Shortcut(keyCode: UInt32(kVK_ANSI_W), modifiers: NSEvent.ModifierFlags.option.rawValue, key: "W")
    static let allowed: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    private var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    var label: String {
        (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "")
            + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "") + key
    }

    var carbonModifiers: UInt32 {
        var m = 0
        if flags.contains(.command) { m |= cmdKey }
        if flags.contains(.option) { m |= optionKey }
        if flags.contains(.control) { m |= controlKey }
        if flags.contains(.shift) { m |= shiftKey }
        return UInt32(m)
    }

    /// Nil unless the press includes ⌘, ⌥ or ⌃: a plain letter would make that key unusable.
    init?(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(Self.allowed)
        guard !flags.isDisjoint(with: [.command, .option, .control]) else { return nil }
        let typed = event.charactersIgnoringModifiers?.uppercased() ?? ""
        let named: [Int: String] = [kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_LeftArrow: "←", kVK_RightArrow: "→",
                                    kVK_UpArrow: "↑", kVK_DownArrow: "↓"]
        self.init(keyCode: UInt32(event.keyCode), modifiers: flags.rawValue, key: named[Int(event.keyCode)] ?? typed)
        if key.isEmpty { return nil }
    }

    init(keyCode: UInt32, modifiers: UInt, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }
}

@MainActor
final class HotKey: ObservableObject {
    static let shared = HotKey()

    /// Set when macOS refuses the shortcut, usually because another app has it.
    @Published private(set) var problem: String?
    var action: (() -> Void)?
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?

    func register(_ shortcut: Shortcut) {
        unregister()
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                MainActor.assumeIsolated { HotKey.shared.action?() }
                return noErr
            }, 1, &type, nil, &handler)
        }
        let id = EventHotKeyID(signature: OSType(0x444B_5944), id: 1)   // "DKYD"
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.carbonModifiers, id, GetApplicationEventTarget(), 0, &ref)
        problem = status == noErr ? nil : "\(shortcut.label) is taken by another app. Choose another shortcut."
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }
}
