import Foundation

public enum TextTools {
    static let searchLimit = 100_000
    static let titleLimit = 600

    /// Lowercase, without accents, so "cafe" finds "Café".
    public static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    public static func title(for payload: ClipPayload, isScreenshot: Bool = false) -> String {
        switch payload.kind {
        case .text, .link:
            let start = (payload.text ?? "").drop { $0.isWhitespace || $0.isNewline }
            return String(start.prefix(titleLimit))
        case .image:
            return isScreenshot ? "Screenshot" : "Image"
        case .file:
            guard let first = payload.files.first else { return "File" }
            return payload.files.count == 1 ? first.name : "\(first.name) and \(payload.files.count - 1) more"
        }
    }

    /// What to call a screenshot, from the words in it. They often start with a menu bar or a few buttons, so the first
    /// line that is long enough to say something is used.
    public static func heading(in words: String) -> String? {
        let lines = words.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return lines.first { $0.count >= 12 && $0.contains(" ") } ?? lines.first { $0.count >= 3 }
    }

    static func searchBody(for payload: ClipPayload, sourceName: String?, isScreenshot: Bool) -> String {
        let main = switch payload.kind {
        case .text, .link: String((payload.text ?? "").prefix(searchLimit))
        case .image: isScreenshot ? "screenshot image" : "image"
        case .file: payload.files.map(\.name).joined(separator: "\n")
        }
        return fold(main + "\n" + (sourceName ?? ""))
    }

    /// The web address, when the whole text is one web address and nothing else.
    public static func webLink(in text: String) -> URL? {
        guard text.utf8.count < 4_096 else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return nil }
        let candidate = trimmed.lowercased().hasPrefix("www.") ? "https://" + trimmed : trimmed
        guard let url = URL(string: candidate), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), let host = url.host(), host.contains(".") || host == "localhost"
        else { return nil }
        return url
    }

    /// Red, green, blue and opacity from 0 to 1 when the whole text is a hex colour such as #E8A33D.
    public static func hexColor(in text: String) -> (red: Double, green: Double, blue: Double, alpha: Double)? {
        guard text.utf8.count < 32 else { return nil }
        var digits = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard digits.hasPrefix("#") else { return nil }
        digits.removeFirst()
        guard digits.allSatisfy(\.isHexDigit) else { return nil }
        if digits.count == 3 { digits = digits.map { "\($0)\($0)" }.joined() }
        if digits.count == 6 { digits += "FF" }
        guard digits.count == 8, let value = UInt32(digits, radix: 16) else { return nil }
        func part(_ shift: UInt32) -> Double { Double((value >> shift) & 0xFF) / 255 }
        return (part(24), part(16), part(8), part(0))
    }
}
