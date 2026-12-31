#if DEMO
import AppKit
import CopyAtticCore
import SwiftUI

/// Plays short scenes for screen recordings. The app reacts to ordinary click and key events, so what gets
/// recorded is the real interface. Only the backdrop, the pointer and the note beside it are drawn for the camera.
@MainActor @Observable
final class DemoStage {
    static let shared = DemoStage()

    enum Shape: String { case wide, tall, mac }
    private(set) var frame: NSRect?
    var showsBar = true
    var barIcon = Icons.menuBar()
    var note: Note?
    var chat: Chat?
    var desk: [DeskView.File] = []
    var page: ShotPage?
    /// Shows the clock and the other icons in the narrow stage too, so its bar reads as a menu bar.
    var showsStatus = false

    struct Note {
        var title: String
        var lines: [String]
        var selected: Int?
        var hasCaret = false
        /// How much of the selected line is marked, from 0 to 1.
        var marked = 1.0
        /// Under the lines. The note is taller when it leaves room for one.
        var picture: NSImage?
        var takesPicture = false
    }

    struct Chat {
        var name: String
        var question: String
        var draft = ""
        var hasCaret = false
        var sent: String?
        /// For a picture instead of words. The chat is taller then.
        var takesPicture = false
        var draftPicture: NSImage?
        var sentPicture: NSImage?
    }

    struct ShotPage {
        var area: CGRect?
        var showsPreview = false
    }

    @ObservationIgnored private var backdrop: NSWindow?
    @ObservationIgnored private var overlay: NSWindow?
    @ObservationIgnored let pointer = PointerView()

    static let barHeight = 30.0
    /// Where the icon sits in the drawn menu bar, measured from the left edge of the stage.
    var iconX: Double { guard let frame else { return 0 }; return frame.width > 1_000 ? frame.width - 400 : frame.width > 600 ? frame.width - 360 : frame.width / 2 }

    var isTall: Bool { (frame?.width ?? 0) < 1_000 }

    func open(_ shape: Shape) {
        close()
        guard let screen = NSScreen.screens.first?.frame else { return }
        let size = switch shape {
        case .wide: NSSize(width: 1_440, height: 810)
        case .tall: NSSize(width: 540, height: 960)
        case .mac: NSSize(width: 960, height: 620)
        }
        let frame = NSRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2, width: size.width, height: size.height).integral
        self.frame = frame
        // Behind every ordinary window. The recorder only sees this app, so nothing in front of it shows up.
        backdrop = window(frame, level: NSWindow.Level(Int(CGWindowLevelForKey(.desktopIconWindow)) + 1), content: NSHostingView(rootView: StageView(stage: self)))
        overlay = window(frame, level: NSWindow.Level(NSWindow.Level.popUpMenu.rawValue + 1), content: pointer)
        overlay?.ignoresMouseEvents = true
        pointer.place(at: NSPoint(x: size.width * 0.62, y: size.height * 0.2))
    }

    func close() {
        [backdrop, overlay].forEach { $0?.orderOut(nil) }
        (backdrop, overlay, frame, note, chat, page, desk) = (nil, nil, nil, nil, nil, nil, [])
        pointer.setCrosshair(false)
        showsStatus = false
    }

    private func window(_ frame: NSRect, level: NSWindow.Level, content: NSView) -> NSWindow {
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = level
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = content
        window.orderFrontRegardless()
        return window
    }
}

/// Draws a pointer that glides along gentle curves. The real one stays with whoever is using the Mac.
final class PointerView: NSView {
    private let arrow = CALayer()
    private let ring = CAShapeLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        setCrosshair(false)
        ring.path = CGPath(ellipseIn: CGRect(x: -17, y: -17, width: 34, height: 34), transform: nil)
        ring.fillColor = NSColor(white: 1, alpha: 0.3).cgColor
        ring.strokeColor = NSColor(white: 1, alpha: 0.75).cgColor
        ring.lineWidth = 1.5
        ring.opacity = 0
        layer?.addSublayer(ring)
        layer?.addSublayer(arrow)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    /// The pointer looks like this while an area is being chosen for a screenshot.
    func setCrosshair(_ on: Bool) {
        let cursor = on ? NSCursor.crosshair : .arrow
        let (image, scale) = (cursor.image, on ? 1.9 : 1.5)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arrow.contents = image.layerContents(forContentsScale: 4)
        arrow.bounds = CGRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
        arrow.anchorPoint = CGPoint(x: cursor.hotSpot.x / image.size.width, y: 1 - cursor.hotSpot.y / image.size.height)
        CATransaction.commit()
    }

    private(set) var spot = NSPoint.zero

    func place(at point: NSPoint) {
        spot = point
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arrow.position = point
        CATransaction.commit()
    }

    static func time(for distance: Double) -> Double { min(0.95, 0.32 + distance / 1_100) }

    func glide(to point: NSPoint, straight: Bool = false) async {
        let start = spot
        let distance = hypot(point.x - start.x, point.y - start.y)
        guard distance > 1 else { return }
        let duration = Self.time(for: distance)
        let path = CGMutablePath()
        path.move(to: start)
        let bend = straight ? 0 : min(distance * 0.12, 46)
        path.addQuadCurve(to: point, control: CGPoint(x: (start.x + point.x) / 2 + (point.y - start.y) / distance * bend,
                                                      y: (start.y + point.y) / 2 - (point.x - start.x) / distance * bend))
        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = path
        move.calculationMode = .paced
        move.duration = duration
        move.timingFunction = CAMediaTimingFunction(controlPoints: 0.45, 0, 0.15, 1)
        place(at: point)
        arrow.add(move, forKey: "move")
        try? await Task.sleep(for: .seconds(duration))
    }

    func press() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.position = spot
        CATransaction.commit()
        let dip = CAKeyframeAnimation(keyPath: "transform.scale")
        dip.values = [1, 0.82, 1]
        dip.duration = 0.24
        arrow.add(dip, forKey: "dip")
        let grow = CABasicAnimation(keyPath: "transform.scale")
        (grow.fromValue, grow.toValue) = (0.35, 1.25)
        let fade = CABasicAnimation(keyPath: "opacity")
        (fade.fromValue, fade.toValue) = (0.9, 0)
        let both = CAAnimationGroup()
        both.animations = [grow, fade]
        both.duration = 0.42
        both.timingFunction = CAMediaTimingFunction(name: .easeOut)
        ring.add(both, forKey: "ring")
    }
}

private struct StageView: View {
    let stage: DemoStage

    var body: some View {
        ZStack(alignment: .top) {
            Backdrop()
            if stage.showsBar { bar }
            if let note = stage.note {
                NoteView(note: note, isTall: stage.isTall).padding(.top, stage.isTall ? 62 : 86).padding(.leading, stage.isTall ? 40 : 90)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !stage.desk.isEmpty { DeskView(files: stage.desk) }
            if let page = stage.page { ShotPageView(page: page) }
            if let chat = stage.chat { ChatView(chat: chat).padding(.top, 62).padding(.leading, 40).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .environment(\.colorScheme, .dark)
        .clipped()
    }

    private var bar: some View {
        ZStack(alignment: .leading) {
            Rectangle().fill(.black.opacity(0.28))
            Image(nsImage: stage.barIcon).renderingMode(.template).position(x: stage.iconX, y: DemoStage.barHeight / 2)
            HStack(spacing: 15) {
                Image(systemName: "battery.75percent")
                Image(systemName: "wifi")
                Image(systemName: "switch.2")
                Text("Thu 9:41 AM")
            }
            .font(.system(size: 13, weight: .medium))
            .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 16)
            .opacity(stage.iconX > 600 || stage.showsStatus ? 1 : 0)
        }
        .foregroundStyle(.white)
        .frame(height: DemoStage.barHeight)
    }
}

/// Dusk seen from an attic window, moving slowly so the glass has something to show.
private struct Backdrop: View {
    var body: some View {
        TimelineView(.animation) { time in
            let t = time.date.timeIntervalSinceReferenceDate
            GeometryReader { space in
                let (w, h) = (space.size.width, space.size.height)
                let unit = max(w, h)
                ZStack {
                    LinearGradient(colors: [Color(red: 0.16, green: 0.10, blue: 0.25), Color(red: 0.43, green: 0.21, blue: 0.36), Color(red: 0.80, green: 0.40, blue: 0.33)],
                                   startPoint: .top, endPoint: .bottom)
                    Circle().fill(RadialGradient(colors: [Color(red: 1, green: 0.83, blue: 0.52), Color(red: 0.97, green: 0.62, blue: 0.30)], center: .center, startRadius: 0, endRadius: unit * 0.13))
                        .frame(width: unit * 0.24).position(x: w * 0.73 + sin(t * 0.22) * 26, y: h * 0.44 + cos(t * 0.18) * 20)
                    roof(w * 0.95, h * 0.52, Color(red: 0.36, green: 0.17, blue: 0.33)).position(x: w * 0.22 + sin(t * 0.15) * 18, y: h * 0.80)
                    roof(w * 0.85, h * 0.46, Color(red: 0.25, green: 0.13, blue: 0.29)).position(x: w * 0.82 - sin(t * 0.19) * 22, y: h * 0.88)
                    roof(w * 0.70, h * 0.34, Color(red: 0.14, green: 0.08, blue: 0.20)).position(x: w * 0.46 + cos(t * 0.17) * 14, y: h * 0.98)
                }
            }
        }
    }

    private func roof(_ width: Double, _ height: Double, _ color: Color) -> some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: height))
            path.addLine(to: CGPoint(x: width / 2, y: 0))
            path.addLine(to: CGPoint(x: width, y: height))
            path.closeSubpath()
        }
        .fill(color).frame(width: width, height: height)
    }
}

/// Stands in for whatever app someone is copying from or pasting into.
private struct NoteView: View {
    let note: DemoStage.Note
    var isTall = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                ForEach([Color(red: 1, green: 0.37, blue: 0.35), Color(red: 1, green: 0.74, blue: 0.2), Color(red: 0.2, green: 0.78, blue: 0.3)], id: \.self) { Circle().fill($0).frame(width: 12) }
                Spacer()
                Text(note.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.black.opacity(0.65))
                Spacer()
                Color.clear.frame(width: 52, height: 1)
            }
            .padding(.horizontal, 14).frame(height: 40).background(Color(white: 0.93))
            VStack(alignment: .leading, spacing: isTall ? 16 : 12) {
                ForEach(Array(note.lines.enumerated()), id: \.offset) { index, line in
                    HStack(alignment: .bottom, spacing: 1) {
                        Text(line.isEmpty ? " " : line).lineLimit(1)
                            .padding(.horizontal, 3).padding(.vertical, 1)
                            .background(alignment: .leading) {
                                GeometryReader { space in
                                    Color(red: 0.70, green: 0.84, blue: 1).frame(width: space.size.width * note.marked).opacity(note.selected == index ? 1 : 0)
                                }
                            }
                        if note.hasCaret, index == note.lines.count - 1 { Rectangle().fill(.black).frame(width: 1.5, height: 20) }
                    }
                }
            }
            .font(.system(size: isTall ? 23 : 17)).foregroundStyle(.black.opacity(0.85))
            .padding(20)
            .overlay(alignment: .topLeading) {
                if let picture = note.picture {
                    Image(nsImage: picture).resizable().aspectRatio(contentMode: .fit).frame(width: 330).clipShape(.rect(cornerRadius: 8))
                        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.black.opacity(0.12)) }.offset(x: 23, y: 122)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.white)
        }
        .frame(width: isTall ? 460 : 520, height: note.takesPicture ? 400 : isTall ? 236 : 330)
        .clipShape(.rect(cornerRadius: 12))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 14)
    }
}

/// Stands in for a chat, to show where a copy ends up.
private struct ChatView: View {
    let chat: DemoStage.Chat

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach([Color(red: 1, green: 0.37, blue: 0.35), Color(red: 1, green: 0.74, blue: 0.2), Color(red: 0.2, green: 0.78, blue: 0.3)], id: \.self) { Circle().fill($0).frame(width: 12) }
                Spacer()
                Text(chat.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(.black.opacity(0.7))
                Spacer()
                Color.clear.frame(width: 52, height: 1)
            }
            .padding(.horizontal, 14).frame(height: 40).background(Color(white: 0.93))
            VStack(spacing: 14) {
                bubble(chat.question, Color(white: 0.90), .black.opacity(0.85)).frame(maxWidth: .infinity, alignment: .leading)
                if let sent = chat.sent {
                    bubble(sent, Color(red: 0.36, green: 0.20, blue: 0.48), .white).frame(maxWidth: .infinity, alignment: .trailing)
                        .transition(.scale(scale: 0.7, anchor: .bottomTrailing).combined(with: .opacity).combined(with: .offset(y: 46)))
                }
                if let picture = chat.sentPicture {
                    Image(nsImage: picture).resizable().aspectRatio(contentMode: .fit).frame(width: 316).clipShape(.rect(cornerRadius: 18))
                        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.black.opacity(0.12)) }.frame(maxWidth: .infinity, alignment: .trailing)
                        .transition(.scale(scale: 0.6, anchor: .bottomTrailing).combined(with: .opacity).combined(with: .offset(y: 60)))
                }
                Spacer(minLength: 0)
            }
            .padding(18)
            HStack(spacing: 1) {
                Text(chat.draft).lineLimit(1)
                if let picture = chat.draftPicture {
                    Image(nsImage: picture).resizable().aspectRatio(contentMode: .fit).frame(height: 74).clipShape(.rect(cornerRadius: 8)).padding(.trailing, 6)
                }
                if chat.hasCaret { Rectangle().fill(.black).frame(width: 2, height: 25) }
                Spacer(minLength: 0)
            }
            .font(.system(size: 22)).foregroundStyle(.black.opacity(0.88))
            .padding(.horizontal, 18).frame(height: chat.draftPicture == nil ? 50 : 96)
            .overlay { RoundedRectangle(cornerRadius: 25).strokeBorder(.black.opacity(chat.hasCaret ? 0.42 : 0.2), lineWidth: 1.5) }
            .padding([.horizontal, .bottom], 16)
        }
        .frame(width: 460, height: chat.takesPicture ? 400 : 300)
        .background(.white)
        .clipShape(.rect(cornerRadius: 12))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 14)
    }

    private func bubble(_ text: String, _ fill: Color, _ ink: Color) -> some View {
        Text(text).font(.system(size: 22)).foregroundStyle(ink).lineLimit(1)
            .padding(.horizontal, 18).padding(.vertical, 11).background(fill, in: .rect(cornerRadius: 22))
    }
}

/// The scenes. Positions are measured from the top left of the panel's window, whose layout never changes.
@MainActor
struct DemoTour {
    let model: AppModel
    let panel: PanelController
    let window: NSWindow
    let openList: () -> Void
    let showSettings: (Int) -> NSWindow?
    let askDeleteAll: () -> Void
    let showWelcome: () -> NSWindow?
    let closeWelcome: () -> Void
    private var stage: DemoStage { .shared }

    func play(_ scene: String) async {
        HoverGuard.isOff = true
        model.preferences.retention = .standard
        model.preferences.screenshotRetention = .screenshotStandard
        defer { HoverGuard.isOff = false }
        await rest(0.9)
        switch scene {
        case "menu": await menu()
        case "copy": await copy()
        case "paste": await paste()
        case "search": await search()
        case "filters": await filters()
        case "pin": await pin()
        case "several": await several()
        case "settings": await settings()
        case "delete": await deleteAll()
        case "glass": await glass()
        case "welcome": await welcome()
        case "permission", "mac-permission": await permission()
        case "mac-flow": await tallFlow(withShortcut: true)
        case "mac-shot": await screenshot()
        case "mac-limit": await screenshotLimit()
        case "shelf": await shelf()
        case "tall-menu": await menu()
        case "tall-search": await tallSearch()
        case "tall-pin": await tallPin()
        case "tall-flow": await tallFlow()
        default: break
        }
        await rest(1)
    }

    // MARK: Scenes

    private func menu() async {
        await clickIcon()
        await rest(0.7)
        for row in [0, 1, 2] { await hover(row: row); await rest(0.25) }
        await click(row: 2)
    }

    private func copy() async {
        stage.note = .init(title: "Picnic plan", lines: ["Meet at the north gate at 11", "https://example.com/picnic-map", "Bring the blue blanket and a frisbee"])
        await rest(0.6)
        for (index, line) in stage.note!.lines.enumerated() {
            await glide(toStage: NSPoint(x: 116 + Double(line.count) * 7.6, y: 158 + Double(index) * 34))
            stage.pointer.press()
            stage.note?.selected = index
            await rest(0.35)
            copyFromNote(line)
            await rest(0.75)
        }
        stage.note?.selected = nil
        await clickIcon()
        await rest(0.8)
        for row in [0, 1, 2] { await hover(row: row); await rest(0.3) }
    }

    private func paste() async {
        stage.note = .init(title: "Reply to Maya", lines: ["Hi Maya,", ""], hasCaret: true)
        await rest(0.5)
        panel.toggleFull()
        await rest(0.8)
        for _ in 0..<2 { key(125); await rest(0.4) }
        key(36, "\r")
        await rest(0.9)
        stage.note?.lines[1] = await model.clipboardText() ?? ""
        await rest(0.8)
    }

    private func search() async {
        panel.toggleFull()
        await rest(0.7)
        await type("order")
        await rest(1)
        key(53, "\u{1b}")
        await rest(0.5)
        await type("rooftop")
        await rest(1.4)
    }

    private func filters() async {
        panel.toggleFull()
        await rest(0.6)
        for x in [127.0, 182, 245, 306, 367, 79] { await click(x, 110); await rest(0.7) }
    }

    private func pin() async {
        panel.toggleFull()
        await rest(0.6)
        await hover(row: 1)
        await click(746, 497)
        await rest(0.8)
        await click(367, 110)
        await rest(1)
        await click(79, 110)
        await rest(0.4)
        await hover(row: 3)
        await click(788, 497)
        await rest(0.9)
        await click(246, 497)
        await rest(0.8)
    }

    private func several() async {
        stage.note = .init(title: "Reply to Maya", lines: ["Hi Maya,", ""], hasCaret: true)
        await rest(0.4)
        panel.toggleFull()
        await rest(0.7)
        for _ in 0..<3 { key(36, "\r", .shift); await rest(0.45) }
        await rest(0.3)
        await click(757, 545)
        await rest(0.8)
        let joined = (await model.clipboardText() ?? "").split(separator: "\n").map(String.init)
        stage.note?.lines = ["Hi Maya,"] + joined
        await rest(1.4)
    }

    private func settings() async {
        guard let settings = showSettings(1), let frame = stage.frame else { return }
        settings.setFrameOrigin(NSPoint(x: frame.midX - settings.frame.width / 2, y: frame.midY - settings.frame.height / 2 + 30))
        await rest(0.9)
        let height = settings.frame.height
        await glide(toStage: NSPoint(x: settings.frame.maxX - frame.minX - 60, y: frame.maxY - settings.frame.maxY + 114))
        stage.pointer.press()
        press(NSPoint(x: settings.frame.width - 60, y: height - 114), in: settings)
        await rest(0.9)
        for _ in 0..<2 { key(125, in: settings); await rest(0.45) }
        key(36, "\r", in: settings)
        await rest(1)
        settings.close()
    }

    private func deleteAll() async {
        // From the run loop, as a real click would. A task here would hold up everything until the question closes.
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { askDeleteAll() } }
        await rest(1.8)
        NSApp.modalWindow.map { key(53, "\u{1b}", in: $0) }
    }

    private func glass() async {
        panel.toggleFull()
        await rest(2.2)
        NSApp.appearance = NSAppearance(named: .aqua)
        await rest(2.2)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        await rest(1.4)
    }

    /// Run the demo with --access new, so the first step still has to be allowed.
    private func welcome() async {
        guard let welcome = showWelcome(), let frame = stage.frame else { return }
        welcome.setFrameOrigin(NSPoint(x: frame.midX - welcome.frame.width / 2, y: frame.midY - welcome.frame.height / 2 - 12))
        await rest(1.6)
        let button = NSPoint(x: welcome.frame.width / 2, y: 45)
        await glide(to: button, in: welcome)
        await rest(0.2)
        stage.pointer.press()
        press(button, in: welcome)
        await rest(1.3)
        for y in [284.0, 335, 386] {
            await glide(to: NSPoint(x: welcome.frame.width - 86, y: welcome.frame.height - y - 8), in: welcome)
            await rest(0.45)
        }
        await glide(to: button, in: welcome)
        await rest(0.3)
        stage.pointer.press()
        await rest(0.15)
        // The real button would also change the login items of whoever is filming.
        closeWelcome()
        await rest(0.6)
    }

    /// The setup screen up to the moment macOS asks its own question. That pop-up belongs to macOS, so it isn't in the film.
    private func permission() async {
        guard let welcome = showWelcome(), let frame = stage.frame else { return }
        welcome.setFrameOrigin(NSPoint(x: frame.midX - welcome.frame.width / 2, y: frame.midY - welcome.frame.height / 2 - 12))
        await rest(1)
        for button in [NSPoint(x: welcome.frame.width / 2, y: 45), NSPoint(x: welcome.frame.width - 64, y: welcome.frame.height - 334)] {
            await glide(to: button, in: welcome)
            await rest(0.25)
            stage.pointer.press()
            press(button, in: welcome)
            await rest(1.3)
        }
        await rest(3)
        closeWelcome()
    }

    private func tallSearch() async {
        await clickIcon()
        await rest(0.6)
        await type("rooftop")
        await rest(1.2)
        await click(row: 0)
    }

    private func tallPin() async {
        await clickIcon()
        await rest(0.6)
        await hover(row: 1)
        key(35, "p", .command)
        await rest(0.9)
        await click(367, 110)
        await rest(1)
    }

    /// The whole idea in one go: copy as always, open the list from the menu bar, click a copy, paste it.
    private func tallFlow(withShortcut: Bool = false) async {
        stage.showsStatus = true
        stage.note = .init(title: "Pokhara trip", lines: ["Sample Hotel, Lakeside, Pokhara", "Booking code: EX-7421", "https://example.com/pokhara"], marked: 0)
        await rest(1)
        for (index, line) in stage.note!.lines.enumerated() {
            let y = 137.0 + Double(index) * 46
            await glide(toStage: NSPoint(x: 62, y: y))
            await rest(0.12)
            stage.pointer.press()
            stage.note?.marked = 0
            stage.note?.selected = index
            await drag(toStage: NSPoint(x: 66 + (line as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 23)]).width, y: y))
            await rest(0.45)
            Demo.source = SourceApp(id: "com.apple.Notes", name: "Notes")
            model.copyText(line)
            await rest(0.8)
        }
        stage.note?.selected = nil
        await rest(1.6)
        await clickIcon()
        await rest(1.3)
        for row in [0, 1, 2] { await hover(row: row); await rest(0.4) }
        if withShortcut {      // the same copies again, this time in the big window
            await rest(1)
            panel.close()
            await rest(2)
            panel.toggleFull()
            await rest(1.8)
            for row in [0, 1] { await hover(row: row); await rest(0.4) }
        }
        await click(row: 2)
        await rest(2.4)
        (stage.note, stage.chat) = (nil, .init(name: "Maya", question: "होटल कहाँ हो?"))
        await glide(toStage: NSPoint(x: 400, y: 460))
        await rest(1.6)
        await glide(toStage: NSPoint(x: 150, y: 324))
        stage.pointer.press()
        stage.chat?.hasCaret = true
        await rest(1)
        // Fetched first: waiting inside the assignment would redraw the chat before the text is in it.
        let pasted = await model.clipboardText() ?? ""
        stage.chat?.draft = pasted
        await rest(1.5)
        let sent = stage.chat?.draft
        withAnimation(.spring(duration: 0.4, bounce: 0.25)) {
            stage.chat?.draft = ""
            stage.chat?.sent = sent
        }
        await rest(2.5)
    }

    /// From a desktop full of screenshots to one that is taken as always, found in its own tab and pasted into a chat.
    private func screenshot() async {
        stage.showsStatus = true
        for file in DeskView.mess {
            withAnimation(.spring(duration: 0.35, bounce: 0.35)) { stage.desk.append(file) }
            await rest(0.085)
        }
        for spot in [NSPoint(x: 300, y: 250), NSPoint(x: 660, y: 390), NSPoint(x: 420, y: 480)] { await glide(toStage: spot); await rest(0.25) }
        await rest(0.8)
        withAnimation(.easeOut(duration: 0.35)) { stage.desk = [] }
        stage.page = .init()
        await rest(1.4)
        stage.pointer.setCrosshair(true)
        let area = ShotPageView.area
        await glide(toStage: area.origin)
        await rest(0.3)
        stage.page?.area = CGRect(origin: area.origin, size: .zero)
        let end = NSPoint(x: area.maxX, y: (stage.frame?.height ?? 0) - area.maxY)
        withAnimation(.timingCurve(0.45, 0, 0.15, 1, duration: PointerView.time(for: hypot(area.width, area.height)))) { stage.page?.area = area }
        await stage.pointer.glide(to: end, straight: true)
        await rest(0.35)
        stage.pointer.press()
        stage.page?.area = nil
        stage.pointer.setCrosshair(false)
        await rest(0.25)
        withAnimation(.spring(duration: 0.4, bounce: 0.25)) { stage.page?.showsPreview = true }
        await rest(2.2)
        withAnimation(.easeIn(duration: 0.35)) { stage.page?.showsPreview = false }
        await rest(0.3)
        await model.addScreenshot(DemoShots.draft(DemoShots.ticket), taken: Date())
        await rest(1.6)
        panel.toggleFull()
        await rest(1.4)
        await click(150, 110)
        await rest(1.8)
        for row in [1, 0] { await hover(row: row); await rest(0.6) }
        await click(row: 0)
        await rest(2.2)
        (stage.page, stage.chat) = (nil, .init(name: "Maya", question: "टिकट पठाऊ न!", takesPicture: true))
        await glide(toStage: NSPoint(x: 420, y: 520))
        await rest(1.4)
        await glide(toStage: NSPoint(x: 150, y: 424))
        stage.pointer.press()
        stage.chat?.hasCaret = true
        await rest(1)
        let pasted = (try? await model.monitor.perform { $0.data(forType: .png) }).flatMap { $0 }.flatMap(NSImage.init(data:))
        stage.chat?.draftPicture = pasted
        await rest(1.5)
        withAnimation(.spring(duration: 0.4, bounce: 0.25)) {
            stage.chat?.draftPicture = nil
            stage.chat?.sentPicture = pasted
        }
        await rest(2.2)
        // And once more somewhere else, because a copy can go anywhere.
        (stage.chat, stage.note) = (nil, .init(title: "Trip plan", lines: ["Bus to Pokhara, Friday morning", ""], hasCaret: true, takesPicture: true))
        await glide(toStage: NSPoint(x: 540, y: 400))
        await rest(1.2)
        stage.note?.hasCaret = false
        stage.note?.picture = pasted
        await rest(2.5)
    }

    /// Goes through the choices for how long screenshots are kept.
    private func screenshotLimit() async {
        stage.showsStatus = true
        guard let settings = showSettings(2), let frame = stage.frame else { return }
        settings.setFrameOrigin(NSPoint(x: frame.midX - settings.frame.width / 2, y: frame.midY - settings.frame.height / 2 - 12))
        await rest(1.4)
        let spot = NSPoint(x: settings.frame.width - 66, y: settings.frame.height - 218)
        await glide(to: spot, in: settings)
        stage.pointer.press()
        press(spot, in: settings)
        await rest(0.9)
        for _ in 0..<4 { key(125, in: settings); await rest(0.42) }
        for _ in 0..<2 { key(126, in: settings); await rest(0.42) }
        key(36, "\r", in: settings)
        await rest(2.4)
        settings.close()
    }

    /// The screenshots tab by itself, for pictures.
    private func shelf() async {
        await model.addScreenshot(DemoShots.draft(DemoShots.ticket), taken: Date())
        panel.toggleFull()
        await rest(0.8)
        await click(150, 110)
        await rest(0.6)
        await glide(toPanel: 620, 580)
        await rest(1.6)
    }

    // MARK: Moves

    private func rest(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    private func copyFromNote(_ line: String) {
        Demo.source = TextTools.webLink(in: line) == nil ? SourceApp(id: "com.apple.TextEdit", name: "TextEdit") : SourceApp(id: "com.apple.Safari", name: "Safari")
        model.copyText(line)
    }

    private func clickIcon() async {
        await glide(toStage: NSPoint(x: stage.iconX, y: 17))
        await rest(0.15)
        stage.pointer.press()
        openList()
    }

    private func glide(toStage point: NSPoint) async {
        guard let frame = stage.frame else { return }
        await stage.pointer.glide(to: NSPoint(x: point.x, y: frame.height - point.y))
    }

    /// Marks the selected line while the pointer runs along it.
    private func drag(toStage point: NSPoint) async {
        guard let frame = stage.frame else { return }
        let end = NSPoint(x: point.x, y: frame.height - point.y)
        let time = PointerView.time(for: hypot(end.x - stage.pointer.spot.x, end.y - stage.pointer.spot.y))
        withAnimation(.timingCurve(0.45, 0, 0.15, 1, duration: time)) { stage.note?.marked = 1 }
        await stage.pointer.glide(to: end, straight: true)
    }

    private func glide(toPanel x: Double, _ y: Double) async {
        guard let frame = stage.frame else { return }
        await stage.pointer.glide(to: NSPoint(x: window.frame.minX + x - frame.minX, y: window.frame.maxY - y - frame.minY))
    }

    private func glide(to point: NSPoint, in window: NSWindow) async {
        guard let frame = stage.frame else { return }
        await stage.pointer.glide(to: NSPoint(x: window.frame.minX + point.x - frame.minX, y: window.frame.minY + point.y - frame.minY))
    }

    private func hover(row: Int) async {
        await glide(toPanel: 210, 190 + Double(row) * 52)
        if model.items.indices.contains(row) { model.selection = model.items[row].id }
    }

    private func click(row: Int) async {
        await hover(row: row)
        await rest(0.3)
        await click(210, 190 + Double(row) * 52)
    }

    private func click(_ x: Double, _ y: Double) async {
        await glide(toPanel: x, y)
        await rest(0.1)
        stage.pointer.press()
        press(NSPoint(x: x, y: window.frame.height - y), in: window)
    }

    private func press(_ point: NSPoint, in window: NSWindow) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) else { continue }
            NSApp.postEvent(event, atStart: false)
        }
    }

    private func type(_ word: String) async {
        for letter in word {
            key(0, String(letter))
            await rest(Double.random(in: 0.08...0.15))
        }
    }

    private func key(_ code: UInt16, _ characters: String = "", _ modifiers: NSEvent.ModifierFlags = [], in target: NSWindow? = nil) {
        let arrows: [UInt16: String] = [125: "\u{F701}", 126: "\u{F700}"]
        let text = arrows[code] ?? characters
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: arrows[code] == nil ? modifiers : modifiers.union([.function, .numericPad]),
                                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: (target ?? window).windowNumber, context: nil,
                                               characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) else { continue }
            NSApp.postEvent(event, atStart: false)
        }
    }
}
#endif
