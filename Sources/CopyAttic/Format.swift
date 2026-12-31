import CopyAtticCore
import Foundation

enum Format {
    static func day(_ date: Date, now: Date = Date()) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if (0..<7).contains(days) { return date.formatted(.dateTime.weekday(.wide)) }
        let sameYear = calendar.isDate(date, equalTo: now, toGranularity: .year)
        return date.formatted(sameYear ? .dateTime.day().month(.wide) : .dateTime.day().month(.wide).year())
    }

    static func time(_ date: Date, now: Date = Date()) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "Just now" }
        if seconds < 3_600 { return "\(Int(seconds / 60)) min ago" }
        return date.formatted(date: .omitted, time: .shortened)
    }

    static func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }

    static func expiry(of item: ClipItem, _ retention: Retention, now: Date = Date()) -> String {
        if item.isPinned { return "Never, because it\u{2019}s pinned" }
        guard let cutoff = retention.cutoff(from: now) else { return "Never" }
        let days = Int((item.copiedAt.timeIntervalSince(cutoff) / 86_400).rounded(.up))
        return days <= 1 ? "Within a day" : "In \(days) days"
    }

    static func count(_ number: Int, _ one: String, _ many: String) -> String {
        "\(number.formatted()) \(number == 1 ? one : many)"
    }
}
