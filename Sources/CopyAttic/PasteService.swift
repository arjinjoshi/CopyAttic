import AppKit
import Carbon.HIToolbox

/// Presses ⌘V for the user, and notices when the user presses it. macOS treats these as two permissions:
/// pressing keys is under Accessibility, noticing them is under Input Monitoring.
@MainActor
enum PasteService {
    static var isAllowed: Bool { CGPreflightPostEventAccess() || AXIsProcessTrusted() }
    static var canNoticePaste: Bool { CGPreflightListenEventAccess() || AXIsProcessTrusted() }

    // Sandboxed apps get no question from the older AXIsProcessTrustedWithOptions, so these newer calls are used.
    static func askToPaste() { _ = CGRequestPostEventAccess() }
    static func askToNoticePaste() { _ = CGRequestListenEventAccess() }

    static func pressPaste() {
        let key = keyCode(for: "v") ?? CGKeyCode(kVK_ANSI_V)
        let source = CGEventSource(stateID: .combinedSessionState)
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: isDown)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }

    static func onPaste(_ action: @escaping @MainActor () -> Void) -> Any? {
        NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
            guard event.modifierFlags.contains(.command), !event.isARepeat,
                  event.charactersIgnoringModifiers?.lowercased() == "v" else { return }
            MainActor.assumeIsolated { action() }
        }
    }

    /// V is not in the same place on every keyboard layout.
    private static func keyCode(for character: String) -> CGKeyCode? {
        guard let layout = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(layout, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        return data.withUnsafeBytes { bytes in
            guard let keyboard = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            return (0..<128).first { code in
                var dead: UInt32 = 0
                var length = 0
                var output = [UniChar](repeating: 0, count: 4)
                UCKeyTranslate(keyboard, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                               OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &output)
                return String(utf16CodeUnits: output, count: length).lowercased() == character
            }.map { CGKeyCode($0) }
        }
    }
}
