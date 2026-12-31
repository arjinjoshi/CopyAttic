import AppKit
import CopyAtticCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = Preferences()
    private var model: AppModel!
    private var panel: PanelController!
    private var statusItem: StatusItemController!
    private var hotKey: HotKey!
    private var settingsWindow: NSWindow?
    private var welcomeWindow: NSWindow?
    private var pruneTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !isAlreadyRunning() else { return NSApp.terminate(nil) }
        NSApp.mainMenu = makeMenu()
        do {
            let folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appending(path: "CopyAttic")
            let store = try HistoryStore(directory: folder)
            model = AppModel(preferences: preferences, store: store, pasteboard: Self.pasteboard)
        } catch {
            let alert = NSAlert()
            alert.messageText = "CopyAttic can\u{2019}t open its history"
            alert.informativeText = "Check that your disk isn\u{2019}t full, then open CopyAttic again.\n\n\(error)"
            alert.runModal()
            return NSApp.terminate(nil)
        }
        panel = PanelController(model: model)
        panel.canOpen = { [weak self] in
            guard let self, !self.preferences.hasSeenWelcome else { return true }
            self.showWelcome()
            return false
        }
        statusItem = StatusItemController(model: model, panel: panel)
        hotKey = HotKey { [weak self] in self?.panel.toggleFull() }
        if let problem = hotKey.use(preferences.shortcut) {
            model.show(Toast(message: "\(problem) Choose another shortcut in Settings."))
        }
        model.openSettings = { [weak self] in self?.showSettings() }
        model.openFull = { [weak self] in self?.panel.toggleFull() }
        model.confirmDeleteAll = { [weak self] in self?.confirmDeleteAll() }
        model.confirmClearScreenshots = { [weak self] in self?.confirmClearScreenshots() }
        watchApps()
        schedulePruning()
        #if DEMO
        Demo.prepare(model) { [weak self] in self?.begin() }
        Demo.listen { [weak self] in self?.follow($0) }
        #else
        begin()
        #endif
    }

    private func begin() {
        model.start()
        // Nothing is read or saved until the welcome screen has explained why.
        if preferences.hasSeenWelcome { model.startSaving() } else { showWelcome() }
    }

    #if DEMO
    private func follow(_ command: String) {
        let words = command.split(separator: " ").map(String.init)
        switch words.first {
        case "full": panel.toggleFull()
        case "compact": statusItem.openList()
        case "close": panel.close()
        case "welcome": showWelcome()
        case "stage": DemoStage.shared.open(.init(rawValue: words.last ?? "") ?? .wide)
        case "unstage": DemoStage.shared.close()
        case "play":
            let tour = DemoTour(model: model, panel: panel, window: panel.window, openList: { [weak self] in self?.statusItem.openList() },
                                showSettings: { [weak self] in self?.follow("settings \($0)"); return self?.settingsWindow },
                                askDeleteAll: { [weak self] in self?.confirmDeleteAll() },
                                showWelcome: { [weak self] in self?.showWelcome(); return self?.welcomeWindow },
                                closeWelcome: { [weak self] in self?.finishWelcome(opensAtLogin: LoginItem.isOn) })
            Task { await tour.play(words.last ?? "") }
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "delete-all": confirmDeleteAll()
        case "clear-screenshots": confirmClearScreenshots()
        case "settings":
            showSettings()
            (settingsWindow?.contentViewController as? NSTabViewController)?.selectedTabViewItemIndex = words.count > 1 ? Int(words[1]) ?? 0 : 0
        default: break
        }
    }
    #endif

    private static var pasteboard: NSPasteboard {
        #if DEMO
        Demo.pasteboard
        #else
        .general
        #endif
    }

    /// Opening the app again from Finder or Spotlight shows the history.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        #if DEMO
        if DemoStage.shared.frame != nil { return false }
        #endif
        if welcomeWindow == nil, !panel.isOpen { panel.toggleFull() }
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func isAlreadyRunning() -> Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).contains { $0 != .current && !$0.isTerminated }
    }

    private func watchApps() {
        if let app = SourceApp(NSWorkspace.shared.frontmostApplication) { model.monitor.appBecameActive(app) }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            guard let app = SourceApp(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication) else { return }
            MainActor.assumeIsolated { self.model.monitor.appBecameActive(app) }
        }
    }

    private func schedulePruning() {
        let prune: @Sendable (Any) -> Void = { _ in
            MainActor.assumeIsolated { _ = Task { await self.model.pruneNow() } }
        }
        pruneTimer = Timer.scheduledTimer(withTimeInterval: 3_600, repeats: true, block: prune)
        pruneTimer?.tolerance = 300
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: prune)
    }

    private func changeShortcut(_ shortcut: Shortcut) -> String? {
        if let problem = hotKey.use(shortcut) { return problem }
        preferences.shortcut = shortcut
        return nil
    }

    // MARK: Windows

    private func showSettings() {
        panel.close()
        if settingsWindow == nil {
            let tabs = NSTabViewController()
            tabs.tabStyle = .toolbar
            let change: (Shortcut) -> String? = { [weak self] in self?.changeShortcut($0) }
            tabs.addTabViewItem(tab("General", "gearshape", GeneralSettings(model: model, preferences: preferences, changeShortcut: change)))
            tabs.addTabViewItem(tab("History", "clock.arrow.circlepath", HistorySettings(model: model, preferences: preferences)))
            tabs.addTabViewItem(tab("Screenshots", "camera.viewfinder", ScreenshotSettings(model: model, preferences: preferences)))
            tabs.addTabViewItem(tab("Privacy", "hand.raised", PrivacySettings(model: model, preferences: preferences)))
            tabs.addTabViewItem(tab("About", "info.circle", AboutSettings()))
            let window = Self.window(tabs, [.titled, .closable, .miniaturizable])
            window.toolbarStyle = .preference
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        bringForward(settingsWindow)
    }

    private func tab(_ title: String, _ symbol: String, _ view: some View) -> NSTabViewItem {
        let controller = NSHostingController(rootView: view.tint(Theme.accent))
        controller.title = title
        controller.sizingOptions = .preferredContentSize
        let item = NSTabViewItem(viewController: controller)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        return item
    }

    private func showWelcome() {
        if let welcomeWindow { return bringForward(welcomeWindow) }
        let view = WelcomeView(model: model, preferences: preferences, changeShortcut: { [weak self] in self?.changeShortcut($0) },
                               finish: { [weak self] in self?.finishWelcome(opensAtLogin: $0) })
        let window = Self.window(NSHostingController(rootView: view), [.titled, .closable, .fullSizeContentView])
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = "Welcome to CopyAttic"
        window.isReleasedWhenClosed = false
        window.center()
        welcomeWindow = window
        bringForward(window)
    }

    private func finishWelcome(opensAtLogin: Bool) {
        preferences.hasSeenWelcome = true
        welcomeWindow?.close()
        welcomeWindow = nil
        if opensAtLogin != LoginItem.isOn, let problem = LoginItem.set(opensAtLogin) { model.show(Toast(message: problem)) }
        model.startSaving()
        model.refreshAccess()
    }

    private static func window(_ content: NSViewController, _ style: NSWindow.StyleMask) -> NSWindow {
        #if DEMO
        // Can be filmed while someone keeps working in another app.
        let window = NSPanel(contentViewController: content)
        window.hidesOnDeactivate = false
        window.styleMask = style.union(.nonactivatingPanel)
        #else
        let window = NSWindow(contentViewController: content)
        window.styleMask = style
        #endif
        return window
    }

    private func bringForward(_ window: NSWindow?) {
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    private func confirmDeleteAll() {
        let stats = model.stats
        confirm("Delete everything you\u{2019}ve copied?",
                "This removes \(Format.count(stats.itemCount, "item", "items")) from this Mac. You can\u{2019}t undo it."
                    + (stats.screenshotCount > 0 ? " Your screenshot files stay where they are." : ""),
                button: "Delete Everything", count: stats.itemCount, pinned: stats.pinnedCount) { self.model.deleteAll(keepPinned: $0) }
    }

    private func confirmClearScreenshots() {
        let stats = model.stats
        confirm("Clear all screenshots?",
                "This removes \(Format.count(stats.screenshotCount, "screenshot", "screenshots")) from CopyAttic. You can\u{2019}t undo it. "
                    + "The files in your screenshots folder stay, and so does everything else you\u{2019}ve copied.",
                button: "Clear Screenshots", count: stats.screenshotCount, pinned: stats.pinnedScreenshotCount) { self.model.clearScreenshots(keepPinned: $0) }
    }

    /// Asks before deleting many items at once, and offers to keep the pinned ones when only some are pinned.
    private func confirm(_ title: String, _ detail: String, button: String, count: Int, pinned: Int, delete: (_ keepPinned: Bool) -> Void) {
        panel.close()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = detail
        let deleteAll = alert.addButton(withTitle: button)
        deleteAll.hasDestructiveAction = true
        // Return must not delete everything by accident.
        deleteAll.keyEquivalent = ""
        let offersKeep = pinned > 0 && pinned < count
        if offersKeep { alert.addButton(withTitle: "Keep \(Format.count(pinned, "Pinned Item", "Pinned Items"))") }
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn: delete(false)
        case .alertSecondButtonReturn where offersKeep: delete(true)
        default: break
        }
    }

    // The usual text commands would use the clipboard at the same moment as the monitor, which macOS doesn't allow.
    private var editor: NSTextView? { NSApp.keyWindow?.firstResponder as? NSTextView }

    @objc private func cutText() {
        copyText()
        if let editor, editor.selectedRange().length > 0 { editor.insertText("", replacementRange: editor.selectedRange()) }
    }

    @objc private func copyText() {
        guard let editor, editor.selectedRange().length > 0 else { return }
        model.copyText((editor.string as NSString).substring(with: editor.selectedRange()))
    }

    @objc private func pasteText() {
        guard let editor else { return }
        Task {
            guard let text = await model.clipboardText() else { return }
            // Every field in the app holds a single line.
            editor.insertText(text.components(separatedBy: .newlines).joined(separator: " "), replacementRange: editor.selectedRange())
        }
    }

    /// Without a main menu, ⌘C, ⌘V and ⌘A would not work in the search field.
    private func makeMenu() -> NSMenu {
        let main = NSMenu()
        let app = NSMenu()
        app.addItem(withTitle: "Quit CopyAttic", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        for (title, action, key) in [("Cut", #selector(cutText), "x"), ("Copy", #selector(copyText), "c"), ("Paste", #selector(pasteText), "v")] {
            edit.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
        }
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        for menu in [app, edit, window] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        return main
    }
}
