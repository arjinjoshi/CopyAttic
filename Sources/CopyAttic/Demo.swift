#if DEMO
import AppKit
import CopyAtticCore
import SwiftUI

/// Only in the demo build, which is used for tests and screen recordings. It has its own bundle id, its own
/// history and its own private clipboard, so nobody's real copies are ever read or shown.
@MainActor
enum Demo {
    static let pasteboard: NSPasteboard = CommandLine.arguments.contains("--real-clipboard")
        ? .general : NSPasteboard(name: .init("CopyAttic-Demo"))

    /// Keeps the panel up while a test drives it from the background.
    static let staysOpen = CommandLine.arguments.contains("--stay-open")

    /// Lets a script open each window: scripts/demo-say.sh full
    static func listen(_ action: @escaping @MainActor (String) -> Void) {
        DistributedNotificationCenter.default().addObserver(forName: .init("CopyAttic.demo"), object: nil, queue: .main) { note in
            guard let command = note.object as? String else { return }
            MainActor.assumeIsolated { action(command) }
        }
    }

    private static var stage: NSWindow?

    /// A plain colourful window behind the panel, so glass can be checked and filmed without anyone's desktop in view.
    static func toggleStage() {
        if let stage {
            stage.orderOut(nil)
            return self.stage = nil
        }
        guard let screen = NSScreen.screens.first else { return }
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Stage())
        window.orderFrontRegardless()
        stage = window
    }

    static func prepare(_ model: AppModel, then begin: @escaping @MainActor () -> Void) {
        let arguments = CommandLine.arguments
        // Tools that drive an app in the background only see regular apps.
        if arguments.contains("--regular") { NSApp.setActivationPolicy(.regular) }
        if arguments.contains("--skip-welcome") { model.preferences.hasSeenWelcome = true }
        if arguments.contains("--show-welcome") { model.preferences.hasSeenWelcome = false }
        Task {
            if arguments.contains("--fresh") { try? await model.store.deleteAll(keepPinned: false) }
            if arguments.contains("--fresh") || arguments.contains("--fill") {
                let extra = arguments.firstIndex(of: "--fill").flatMap { Int(arguments[$0 + 1]) } ?? 0
                if !arguments.contains("--empty") { await fill(model.store, extra: extra) }
            }
            begin()
        }
    }

    private static func fill(_ store: HistoryStore, extra: Int) async {
        let day = 86_400.0
        for index in stride(from: extra, to: 0, by: -1) {
            let draft = ClipDraft(payload: ClipPayload(kind: .text, text: "Practice note \(index)\nLine two of note \(index), long enough to look like something real."),
                                  sourceID: "com.apple.Notes", sourceName: "Notes")
            _ = try? await store.add(draft, now: Date() - 8 * day - Double(index) * 60)
        }
        func add(_ text: String, _ app: (String, String), _ ago: Double, rich: Bool = false, pin: Bool = false) async {
            let kind: ClipKind = TextTools.webLink(in: text) == nil ? .text : .link
            let html = rich ? Data("<p><b>\(text)</b></p>".utf8) : nil
            let draft = ClipDraft(payload: ClipPayload(kind: kind, text: text, html: html), sourceID: app.0, sourceName: app.1)
            guard let item = try? await store.add(draft, now: Date() - ago) else { return }
            if pin { try? await store.setPinned(item.id, true) }
        }
        let safari = ("com.apple.Safari", "Safari"), notes = ("com.apple.Notes", "Notes"), mail = ("com.apple.mail", "Mail")
        let messages = ("com.apple.MobileSMS", "Messages"), calendar = ("com.apple.iCal", "Calendar"), edit = ("com.apple.TextEdit", "TextEdit")
        let maps = ("com.apple.Maps", "Maps"), terminal = ("com.apple.Terminal", "Terminal"), finder = ("com.apple.finder", "Finder")

        await add("Remember to water the plants on Sunday", notes, 9 * day)
        await add("https://developer.apple.com/design/human-interface-guidelines", safari, 6 * day, pin: true)
        await add("Kind regards,\nMaya Sample\nStudio Example", mail, 5 * day, rich: true, pin: true)
        await add("Table for four, Friday at 7:30 pm", messages, 3 * day)
        await add("#2B1F3A", edit, 1.2 * day)
        await add("git log --oneline --graph --decorate", terminal, 1.1 * day)
        await add("12 Sample Street, Exampleville", maps, day)
        if let image = poster() {
            let draft = ClipDraft(payload: ClipPayload(kind: .image, image: image), thumbnail: ImageTools.thumbnail(for: image),
                                  width: 1_600, height: 1_000, sourceID: "com.apple.Preview", sourceName: "Preview")
            _ = try? await store.add(draft, now: Date() - 4 * 3_600)
        }
        await add("Agenda\n1. What shipped last week\n2. What is stuck\n3. Who needs help", calendar, 3 * 3_600)
        let files = ["Trip budget.numbers", "Packing list.pdf"].map { FileReference(path: demoFile($0).path) }
        _ = try? await store.add(ClipDraft(payload: ClipPayload(kind: .file, files: files), sourceID: finder.0, sourceName: finder.1), now: Date() - 2 * 3_600)
        await add("#F4AA3E", edit, 3_000)
        await add("https://www.openstreetmap.org/#map=12/27.7172/85.3240", safari, 1_500)
        await add("The best time to plant a tree was twenty years ago. The second best time is now.", notes, 600, rich: true)
        await add("Your order number is EX-20418", mail, 200)
        await add("See you at the station at 6!", messages, 40)
    }

    private static func demoFile(_ name: String) -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: name)
        try? Data("Practice file".utf8).write(to: url)
        return url
    }

    /// A made-up picture with words in it, for trying search inside images.
    private static func poster() -> Data? {
        let size = NSSize(width: 1_600, height: 1_000)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1_600, pixelsHigh: 1_000, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGradient(colors: [NSColor(red: 0.17, green: 0.12, blue: 0.23, alpha: 1), NSColor(red: 0.55, green: 0.24, blue: 0.28, alpha: 1),
                            NSColor(red: 0.96, green: 0.67, blue: 0.24, alpha: 1)])?.draw(in: NSRect(origin: .zero, size: size), angle: -90)
        NSColor(red: 1, green: 0.93, blue: 0.78, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 1_120, y: 200, width: 250, height: 250)).fill()
        NSColor(red: 0.12, green: 0.08, blue: 0.17, alpha: 1).setFill()
        let hills = NSBezierPath()
        hills.move(to: .zero)
        for (x, y) in [(0, 230), (260, 400), (470, 260), (760, 480), (1_020, 250), (1_260, 340), (1_600, 180), (1_600, 0)] { hills.line(to: NSPoint(x: x, y: y)) }
        hills.close()
        hills.fill()
        let title: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 120, weight: .bold), .foregroundColor: NSColor.white]
        let detail: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 54, weight: .medium), .foregroundColor: NSColor.white]
        ("Rooftop Film Night" as NSString).draw(at: NSPoint(x: 110, y: 760), withAttributes: title)
        ("Saturday 14 June, doors open 8 pm" as NSString).draw(at: NSPoint(x: 116, y: 670), withAttributes: detail)
        return rep.representation(using: .png, properties: [:])
    }
}

private struct Stage: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.98, green: 0.72, blue: 0.42), Color(red: 0.80, green: 0.36, blue: 0.42), Color(red: 0.24, green: 0.16, blue: 0.36)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(Color(red: 1, green: 0.9, blue: 0.66)).frame(width: 340).offset(x: 260, y: -150)
            Circle().fill(Color(red: 0.36, green: 0.62, blue: 0.68)).frame(width: 460).offset(x: -330, y: 190)
            RoundedRectangle(cornerRadius: 60).fill(Color(red: 0.95, green: 0.55, blue: 0.30)).frame(width: 330, height: 330)
                .rotationEffect(.degrees(24)).offset(x: 190, y: 260)
        }
        .ignoresSafeArea()
    }
}
#endif
