import Foundation

/// How long unpinned items are kept.
public struct Retention: Equatable, Sendable, RawRepresentable {
    /// Days to keep, or 0 for never delete.
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = min(max(rawValue, 0), 3_650)
    }

    public static let never = Retention(rawValue: 0)
    public static let standard = Retention(rawValue: 30)
    public static let presets = [1, 7, 30, 90, 0].map(Retention.init)
    public static let screenshotStandard = Retention(rawValue: 7)
    public static let screenshotPresets = [1, 7, 15, 30, 60, 0].map(Retention.init)

    public static func days(_ count: Int) -> Retention { Retention(rawValue: max(count, 1)) }

    public var label: String {
        switch rawValue {
        case 0: "Never"
        case 1: "After 1 day"
        case 30: "After 1 month"
        case 60: "After 2 months"
        case 90: "After 3 months"
        default: "After \(rawValue) days"
        }
    }

    /// Items last copied before this moment are too old. Nil means keep everything.
    public func cutoff(from now: Date) -> Date? {
        rawValue == 0 ? nil : now.addingTimeInterval(-Double(rawValue) * 86_400)
    }
}
