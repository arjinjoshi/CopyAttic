import AppKit
import CopyAtticCore
import SwiftUI

/// Takes keys without making CopyAttic the active app, so the app being pasted into stays in front.
private final class HistoryPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    private static let fullSize = NSSize(width: 780, height: 520)
    private static let compactSize = NSSize(width: 400, height: 540)

    private let model: AppModel
    private let panel: HistoryPanel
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
        panel.hasShadow = true
        panel.animationBehavior = .utilityWindow
        panel.title = "CopyAttic"
        panel.delegate = self

        let background = NSVisualEffectView()
        background.material = .popover
        background.state = .active
        background.maskImage = Self.roundedMask(radius: 18)
        let content = NSHostingView(rootView: HistoryView(model: model))
        content.sizingOptions = []
        content.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: background.topAnchor),
            content.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: background.trailingAnchor),
        ])
        panel.contentView = background
        model.closePanel = { [weak self] in self?.close() }
    }

    var isOpen: Bool { panel.isVisible }

    /// Opens the full window in the middle of the screen the pointer is on.
    func toggleFull() {
        if isOpen { return close() }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        let size = Self.fullSize
        open(compact: false, frame: NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2 + area.height * 0.06,
                                           width: size.width, height: size.height))
    }

    /// Opens the slim list right under the menu bar icon.
    func toggleCompact(under button: NSStatusBarButton) {
        if isOpen { return close() }
        guard Date().timeIntervalSince(closedAt) > 0.25, let window = button.window else { return }
        let icon = window.convertToScreen(button.convert(button.bounds, to: nil))
        let area = (window.screen ?? NSScreen.main)?.visibleFrame ?? icon
        let size = Self.compactSize
        let x = min(max(icon.midX - size.width / 2, area.minX + 8), area.maxX - size.width - 8)
        open(compact: true, frame: NSRect(x: x, y: icon.minY - size.height - 6, width: size.width, height: size.height))
    }

    private func open(compact: Bool, frame: NSRect) {
        HoverGuard.usedKeyboard()
        model.panelWillOpen(compact: compact)
        panel.setFrame(frame, display: true)
        panel.makeKeyAndOrderFront(nil)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            return self.handle(event) ? nil : event
        }
    }

    func close() {
        guard isOpen else { return }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        closedAt = Date()
        panel.orderOut(nil)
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
        case (48, []): model.cycleFilter(by: 1)
        case (48, .shift): model.cycleFilter(by: -1)
        case (36, []), (76, []):
            if !model.picks.isEmpty { model.usePicksTogether() } else if let id = model.selection { model.use(id) }
        case (36, .option): if let id = model.selection { model.use(id, plainText: true) }
        case (36, .shift):
            if let id = model.selection {
                model.picks.toggle(id)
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
