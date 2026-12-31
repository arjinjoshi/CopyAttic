import AppKit
import Observation

/// The icon in the menu bar. A click opens the list, a right click opens the menu.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let model: AppModel
    private let panel: PanelController
    private var tickTask: Task<Void, Never>?

    init(model: AppModel, panel: PanelController) {
        self.model = model
        self.panel = panel
        super.init()
        item.autosaveName = "CopyAttic"
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        item.button?.imagePosition = .imageLeading
        model.showCopied = { [weak self] in self?.tick() }
        keepUpToDate()
    }

    private func keepUpToDate() {
        withObservationTracking {
            draw(isPaused: model.isPaused, waiting: model.oneByOne.ids.count)
        } onChange: { [weak self] in
            Task { @MainActor in self?.keepUpToDate() }
        }
    }

    private func draw(tick: Double? = nil, isPaused: Bool, waiting: Int) {
        item.button?.image = Icons.menuBar(isPaused: isPaused, tick: tick)
        #if DEMO
        DemoStage.shared.barIcon = Icons.menuBar(isPaused: isPaused, tick: tick)
        #endif
        item.button?.title = waiting > 0 ? " \(waiting)" : ""
        item.button?.toolTip = isPaused ? "CopyAttic is paused" : "CopyAttic"
        item.button?.setAccessibilityLabel(isPaused ? "CopyAttic, paused" : "CopyAttic")
    }

    /// Draws a tick for a moment, so the user can see that a copy was kept.
    private func tick() {
        tickTask?.cancel()
        tickTask = Task {
            let frames = Motion.isReduced ? 1 : 8
            for frame in 1...frames {
                draw(tick: Double(frame) / Double(frames), isPaused: false, waiting: model.oneByOne.ids.count)
                try? await Task.sleep(for: .milliseconds(24))
                if Task.isCancelled { return }
            }
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            draw(isPaused: model.isPaused, waiting: model.oneByOne.ids.count)
        }
    }

    func openList() {
        if let button = item.button { panel.toggleCompact(under: button) }
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            panel.close()
            showMenu()
        } else {
            openList()
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.delegate = self
        let shortcut = model.preferences.shortcut.display
        menu.addItem(Action("Open CopyAttic (\(shortcut))") { [panel] in panel.toggleFull() })
        if !model.oneByOne.isEmpty {
            menu.addItem(Action("Stop Pasting One by One") { [model] in model.stopOneByOne(message: nil) })
        }
        menu.addItem(.separator())
        if model.isPaused {
            menu.addItem(Action("Resume Saving Copies") { [model] in model.resume() })
        } else {
            let pause = NSMenuItem(title: "Pause Saving Copies", action: nil, keyEquivalent: "")
            pause.submenu = NSMenu()
            pause.submenu?.addItem(Action("For 15 Minutes") { [model] in model.pause(for: 15 * 60) })
            pause.submenu?.addItem(Action("For 1 Hour") { [model] in model.pause(for: 60 * 60) })
            pause.submenu?.addItem(Action("Until I Resume") { [model] in model.pause(for: nil) })
            menu.addItem(pause)
        }
        if model.stats.screenshotCount > 0 {
            menu.addItem(Action("Clear Screenshots\u{2026}") { [model] in model.confirmClearScreenshots() })
        }
        menu.addItem(Action("Delete Everything\u{2026}") { [model] in model.confirmDeleteAll() })
        menu.addItem(.separator())
        menu.addItem(Action("Settings\u{2026}") { [model] in model.openSettings() })
        menu.addItem(Action("Quit CopyAttic") { NSApp.terminate(nil) })
        item.menu = menu
        item.button?.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) { item.menu = nil }
}

/// A menu item that runs a closure.
private final class Action: NSMenuItem {
    private let work: () -> Void

    init(_ title: String, _ work: @escaping () -> Void) {
        self.work = work
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError("not used") }

    @objc private func run() { work() }
}
