import AppKit
import CopyAtticCore
import SwiftUI

/// Takes keys without making CopyAttic the active app, so the app being pasted into stays in front.
private final class HistoryPanel: NSPanel {
    #if DEMO
    override var canBecomeKey: Bool { !Demo.isHandsOff }
    #else
    override var canBecomeKey: Bool { true }
    #endif
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    private static let fullSize = NSSize(width: 780, height: 520)
    private static let compactSize = NSSize(width: 420, height: 540)
    private static let radius = 22.0

    private let model: AppModel
    private let panel: HistoryPanel
    #if DEMO
    var window: NSWindow { panel }
    #endif
    private var keyMonitor: Any?
    /// Clicking the menu bar icon first takes focus away, which closes the panel, then arrives as a click.
    private var closedAt = Date.distantPast

    init(model: AppModel) {
        self.model = model
        panel = HistoryPanel(contentRect: NSRect(origin: .zero, size: Self.fullSize),
                             styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        panel.level = .popUpMenu
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.title = "CopyAttic"
        panel.delegate = self

        let content = NSHostingView(rootView: HistoryView(model: model))
        content.sizingOptions = []
        panel.contentView = ShadowView(around: Self.glass(around: content), radius: Self.radius)
        model.closePanel = { [weak self] in self?.close(atOnce: $0) }
    }

    private(set) var isOpen = false
    /// Asked before opening. Lets setup be finished first.
    var canOpen: () -> Bool = { true }

    /// Opens the full window in the middle of the screen the pointer is on.
    func toggleFull() {
        if isOpen { return close() }
        guard canOpen() else { return }
        var screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        #if DEMO
        if Demo.staysOpen { screen = NSScreen.screens.first }
        #endif
        guard var area = screen?.visibleFrame else { return }
        #if DEMO
        if let stage = DemoStage.shared.frame { area = stage }
        #endif
        let size = Self.fullSize
        #if DEMO
        // A stage as small as this window: leave its menu bar free.
        if area.height < 700 { area.origin.y -= area.height * 0.06 + 15 }
        #endif
        open(compact: false, frame: NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2 + area.height * 0.06,
                                           width: size.width, height: size.height))
    }

    /// Opens the slim list right under the menu bar icon.
    func toggleCompact(under button: NSStatusBarButton) {
        if isOpen { return close() }
        guard canOpen() else { return }
        guard Date().timeIntervalSince(closedAt) > 0.25, let window = button.window else { return }
        var icon = window.convertToScreen(button.convert(button.bounds, to: nil))
        var area = (window.screen ?? NSScreen.main)?.visibleFrame ?? icon
        #if DEMO
        if let stage = DemoStage.shared.frame {
            area = stage
            icon = NSRect(x: stage.minX + DemoStage.shared.iconX, y: stage.maxY - DemoStage.barHeight, width: 0, height: 0)
        }
        #endif
        let size = Self.compactSize
        let x = min(max(icon.midX - size.width / 2, area.minX + 8), area.maxX - size.width - 8)
        open(compact: true, frame: NSRect(x: x, y: icon.minY - size.height - 6, width: size.width, height: size.height))
    }

    private func show() {
        #if DEMO
        if Demo.isHandsOff { return panel.orderFrontRegardless() }
        #endif
        panel.makeKeyAndOrderFront(nil)
    }

    /// - Parameter frame: Where the glass goes. The window itself is larger, to leave room for the shadow.
    private func open(compact: Bool, frame: NSRect) {
        isOpen = true
        HoverGuard.usedKeyboard()
        model.panelWillOpen(compact: compact)
        let final = frame.insetBy(dx: -ShadowView.margin, dy: -ShadowView.margin)
        if Motion.isReduced {
            panel.alphaValue = 1
            panel.setFrame(final, display: true)
            show()
        } else {
            // The list drops out of the menu bar. The full window rises into place.
            panel.alphaValue = 0
            panel.setFrame(final.offsetBy(dx: 0, dy: compact ? 12 : -14), display: true)
            show()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
                panel.animator().alphaValue = 1
                panel.animator().setFrame(final, display: true)
            }
        }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            return self.handle(event) ? nil : event
        }
    }

    /// - Parameter atOnce: Skips the fade. Needed before pasting, because an open panel would catch the ⌘V itself.
    func close(atOnce: Bool = false) {
        guard isOpen else { return }
        isOpen = false
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        closedAt = Date()
        model.panelDidClose()
        if atOnce || Motion.isReduced { return panel.orderOut(nil) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.1
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                // It may have been opened again during the fade.
                if let self, !self.isOpen { self.panel.orderOut(nil) }
            }
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        #if DEMO
        if Demo.staysOpen { return }
        #endif
        close()
    }

    // MARK: Keys

    /// True when the key was used here instead of going to the search field.
    private func handle(_ event: NSEvent) -> Bool {
        // Leaves half-typed characters in Chinese, Japanese and similar keyboards alone.
        if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
        let characters = event.charactersIgnoringModifiers?.lowercased() ?? ""
        HoverGuard.usedKeyboard()

        switch (event.keyCode, modifiers) {
        case (53, []):
            if !model.picks.isEmpty { model.picks.clear() } else if !model.query.isEmpty { model.query = "" } else { close() }
        case (125, []): model.moveSelection(by: 1)
        case (126, []): model.moveSelection(by: -1)
        case (125, .command): model.moveSelection(by: model.items.count)
        case (126, .command): model.moveSelection(by: -model.items.count)
        case (121, _): model.moveSelection(by: 8)
        case (116, _): model.moveSelection(by: -8)
        case (48, []): Motion.run(Motion.quick) { model.cycleFilter(by: 1) }
        case (48, .shift): Motion.run(Motion.quick) { model.cycleFilter(by: -1) }
        case (36, []), (76, []):
            if !model.picks.isEmpty { model.usePicksTogether() } else if let id = model.selection { model.use(id) }
        case (36, .option): if let id = model.selection { model.use(id, plainText: true) }
        case (36, .shift):
            if let id = model.selection {
                Motion.run(Motion.quick) { model.picks.toggle(id) }
                model.moveSelection(by: 1)
            }
        case (51, .command): if let id = model.selection { model.delete(id) }
        default: return handleCommand(characters, modifiers)
        }
        return true
    }

    private func handleCommand(_ character: String, _ modifiers: NSEvent.ModifierFlags) -> Bool {
        guard modifiers == .command else { return false }
        switch character {
        case "p": if let id = model.selection { model.togglePin(id) }
        case ",": model.openSettings()
        case "w": close()
        case "z" where model.toast?.offersUndo == true: model.undoDelete()
        case "c":
            // Copies the item, unless some of the search text is selected.
            if let editor = panel.firstResponder as? NSTextView, editor.selectedRange().length > 0 { return false }
            if let id = model.selection { model.use(id) }
        case "1", "2", "3", "4", "5", "6", "7", "8", "9":
            let index = Int(character)! - 1
            if model.items.indices.contains(index) { model.use(model.items[index].id) }
        default: return false
        }
        return true
    }

    /// Real glass on macOS 26 and later, frosted blur before that. Both show what is behind the window, and
    /// macOS makes both solid for people who have Reduce Transparency switched on.
    private static func glass(around content: NSView) -> NSView {
        if #available(macOS 26.0, *) {
            content.wantsLayer = true
            content.layer?.cornerRadius = radius
            content.layer?.cornerCurve = .continuous
            content.layer?.masksToBounds = true
            let glass = NSGlassEffectView()
            glass.cornerRadius = radius
            glass.contentView = content
            return glass
        }
        let blur = NSVisualEffectView()
        blur.material = .hudWindow
        blur.state = .active
        blur.maskImage = roundedMask(radius: radius)
        content.frame = blur.bounds
        content.autoresizingMask = [.width, .height]
        blur.addSubview(content)
        return blur
    }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
