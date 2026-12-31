import AppKit
import Carbon.HIToolbox
import CopyAtticCore

/// The one global shortcut. Uses the system hot key service, which needs no special permission.
@MainActor
final class HotKey {
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var nextID: UInt32 = 1
    private let action: @MainActor () -> Void

    init(action: @escaping @MainActor () -> Void) {
        self.action = action
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { hotKey.action() }
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    /// Switches to a new shortcut. If it is refused, the old one keeps working and the reason is returned.
    func use(_ shortcut: Shortcut) -> String? {
        if let problem = shortcut.problem { return problem }
        if Self.systemUses(shortcut) { return "macOS already uses \(shortcut.display)." }
        var new: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x43_41_54_43, id: nextID)
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers.rawValue, id, GetApplicationEventTarget(),
                                         OptionBits(kEventHotKeyExclusive), &new)
        guard status == noErr, let new else { return "Another app already uses \(shortcut.display)." }
        nextID += 1
        release()
        reference = new
        return nil
    }

    func release() {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
    }

    private static func systemUses(_ shortcut: Shortcut) -> Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let keys = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return keys.contains { key in
            key[kHISymbolicHotKeyEnabled] as? Bool == true
                && key[kHISymbolicHotKeyCode] as? UInt32 == shortcut.keyCode
                && key[kHISymbolicHotKeyModifiers] as? UInt32 == shortcut.modifiers.rawValue
        }
    }
}
