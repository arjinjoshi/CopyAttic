import AppKit
import CopyAtticCore
import SwiftUI
import UniformTypeIdentifiers

/// Lamp light in a dark attic: one warm accent over the system's own materials.
enum Theme {
    static let lamp = Color(red: 0.957, green: 0.667, blue: 0.243)
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.973, green: 0.722, blue: 0.341, alpha: 1)
            : NSColor(red: 0.627, green: 0.333, blue: 0.0, alpha: 1)
    })
    static let ink = Color(red: 0.169, green: 0.122, blue: 0.227)
    /// Less important text. The system's own greys take on the colours behind glass and can become unreadable.
    static let quiet = Color.primary.opacity(0.74)
    static let faint = Color.primary.opacity(0.55)
    /// A thin wash over the glass, so text stays readable whatever is behind the window.
    static let wash = Color(nsColor: .windowBackgroundColor).opacity(0.5)
}

@MainActor
enum Icons {
    private static var apps: [String: NSImage] = [:]
    private static var types: [String: NSImage] = [:]

    static func app(_ id: String?) -> NSImage? {
        guard let id else { return nil }
        if let ready = apps[id] { return ready }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        apps[id] = icon
        return icon
    }

    /// The icon for a row. Several files are shown by the first one.
    static func file(for item: ClipItem) -> NSImage {
        let extra = " and \(item.fileCount - 1) more"
        return file(named: item.title.hasSuffix(extra) ? String(item.title.dropLast(extra.count)) : item.title)
    }

    static func file(named name: String, at url: URL? = nil) -> NSImage {
        if let url { return NSWorkspace.shared.icon(forFile: url.path) }
        let kind = (name as NSString).pathExtension.lowercased()
        if let ready = types[kind] { return ready }
        let icon = NSWorkspace.shared.icon(for: kind.isEmpty ? .folder : UTType(filenameExtension: kind) ?? .data)
        types[kind] = icon
        return icon
    }

    /// The menu bar icon: a gabled attic with two shelves of copies inside.
    static func menuBar(isPaused: Bool = false, tick: Double? = nil) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let house = NSBezierPath()
            house.move(to: NSPoint(x: 1.6, y: 9.2))
            house.line(to: NSPoint(x: 9, y: 16))
            house.line(to: NSPoint(x: 16.4, y: 9.2))
            house.move(to: NSPoint(x: 3.6, y: 8.6))
            house.line(to: NSPoint(x: 3.6, y: 2))
            house.line(to: NSPoint(x: 14.4, y: 2))
            house.line(to: NSPoint(x: 14.4, y: 8.6))
            house.lineWidth = 1.5
            house.lineCapStyle = .round
            house.lineJoinStyle = .round
            house.stroke()
            let inside = NSBezierPath()
            if let tick {
                // Draws itself from left to right as `tick` goes from 0 to 1.
                let (a, b, c) = (NSPoint(x: 6.4, y: 7), NSPoint(x: 8.3, y: 5), NSPoint(x: 11.8, y: 9.4))
                func between(_ from: NSPoint, _ to: NSPoint, _ part: Double) -> NSPoint {
                    NSPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part)
                }
                inside.move(to: a)
                inside.line(to: between(a, b, min(tick / 0.35, 1)))
                if tick > 0.35 { inside.line(to: between(b, c, (tick - 0.35) / 0.65)) }
            } else if isPaused {
                inside.move(to: NSPoint(x: 7.4, y: 9))
                inside.line(to: NSPoint(x: 7.4, y: 5))
                inside.move(to: NSPoint(x: 10.6, y: 9))
                inside.line(to: NSPoint(x: 10.6, y: 5))
            } else {
                inside.move(to: NSPoint(x: 6.6, y: 8.8))
                inside.line(to: NSPoint(x: 11.4, y: 8.8))
                inside.move(to: NSPoint(x: 6.6, y: 5.4))
                inside.line(to: NSPoint(x: 11.4, y: 5.4))
            }
            inside.lineWidth = 1.5
            inside.lineCapStyle = .round
            inside.lineJoinStyle = .round
            inside.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// A keyboard key.
struct KeyCap: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(Color.primary.opacity(0.11), in: .rect(cornerRadius: 5))
    }
}

/// The one main action on a screen. The system's own prominent button ignores a dark label on a light tint.
struct LampButtonStyle: ButtonStyle {
    var height: CGFloat = 28
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: height > 24 ? 13 : 11.5, weight: .semibold))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, height > 24 ? 14 : 10)
            .frame(height: height)
            .background(Theme.lamp.opacity(configuration.isPressed ? 0.75 : 1), in: .rect(cornerRadius: height / 4))
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(.rect)
    }
}

/// Every other button on the glass.
struct GlassButtonStyle: ButtonStyle {
    var height: CGFloat = 28

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: height > 24 ? 13 : 11.5))
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .frame(height: height)
            .background(Color.primary.opacity(configuration.isPressed ? 0.24 : 0.13), in: .rect(cornerRadius: height / 4))
            .contentShape(.rect)
    }
}
