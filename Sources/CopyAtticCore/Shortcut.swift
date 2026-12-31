import Foundation

/// A global keyboard shortcut.
public struct Shortcut: Codable, Equatable, Sendable {
    /// Raw values match the ones the system hot key service uses.
    public struct Modifiers: OptionSet, Codable, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }
        public static let command = Modifiers(rawValue: 1 << 8)
        public static let shift = Modifiers(rawValue: 1 << 9)
        public static let option = Modifiers(rawValue: 1 << 11)
        public static let control = Modifiers(rawValue: 1 << 12)
    }

    public var keyCode: UInt32
    public var modifiers: Modifiers
    /// The key as printed on the user's keyboard.
    public var keyLabel: String

    public init(keyCode: UInt32, modifiers: Modifiers, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    public static let standard = Shortcut(keyCode: 9, modifiers: [.control, .command], keyLabel: "V")

    public var display: String { symbols.joined() }

    public var symbols: [String] {
        let all: [(Modifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return all.filter { modifiers.contains($0.0) }.map(\.1) + [keyLabel]
    }

    /// Why this shortcut would get in the way of normal typing, or nil if it is fine.
    public var problem: String? {
        if modifiers.isDisjoint(with: [.command, .control]) { return "Include \u{2318} or \u{2303} so normal typing still works." }
        let everyday: Set<String> = ["C", "V", "X", "Z", "A", "S", "Q", "W", "N", "T", "P", "F", "H", "M", "O", "Space", "⇥"]
        if modifiers == .command, everyday.contains(keyLabel) { return "\u{2318}\(keyLabel) is already used by almost every app." }
        return nil
    }

    public static func label(forKeyCode keyCode: UInt32, characters: String?) -> String? {
        if let special = specialKeys[keyCode] { return special }
        guard let character = characters?.trimmingCharacters(in: .whitespacesAndNewlines), !character.isEmpty else { return nil }
        return character.uppercased()
    }

    private static let specialKeys: [UInt32: String] = [
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 76: "⌤", 115: "↖", 116: "⇞", 117: "⌦", 119: "↘", 121: "⇟",
        123: "←", 124: "→", 125: "↓", 126: "↑", 122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7",
        100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16",
        64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]
}
