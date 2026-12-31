import AppKit
import CopyAtticCore
import Observation

struct HistorySection: Identifiable, Equatable {
    let id: String
    var items: [ClipItem]
}

struct Toast: Equatable {
    var message: String
    var offersUndo = false
    let id = UUID()
}

struct Preview {
    enum Content {
        case text(String, shownOnly: Int?)
        case image(NSImage)
        case files([PreviewFile])
    }

    var itemID: Int64
    var content: Content
}

struct PreviewFile: Identifiable {
    let id: Int
    var name: String
    var folder: String
    var icon: NSImage
    var isMissing: Bool
}

extension SourceApp {
    init?(_ app: NSRunningApplication?) {
        guard let app else { return nil }
        self.init(id: app.bundleIdentifier, name: app.localizedName)
    }
}

/// Whether new screenshots are being picked up. The name is that of the folder they are saved in.
enum ScreenshotStatus: Equatable {
    case off, needsFolder(String), on(String)
}

enum ClipboardAccess { case notAsked, allowed, asksEveryTime, denied }

/// Everything the windows show, and every action they offer.
@MainActor @Observable
final class AppModel {
    static let pageSize = 100
    static let previewLimit = 12_000

    let preferences: Preferences
    @ObservationIgnored let store: HistoryStore
    @ObservationIgnored private let isRealClipboard: Bool
    @ObservationIgnored private var hasRead = false
    @ObservationIgnored private(set) var monitor: ClipboardMonitor!

    private(set) var items: [ClipItem] = []
    private(set) var sections: [HistorySection] = []
    private(set) var stats = HistoryStats()
    private(set) var preview: Preview?
    private(set) var toast: Toast?
    private(set) var hasMore = false
    private(set) var access = ClipboardAccess.allowed
    private(set) var screenshots = ScreenshotStatus.off
    private(set) var pausedUntil: Date?
    /// Items still waiting while pasting one by one.
    private(set) var oneByOne = PasteQueue()
    /// Goes up each time the panel opens, so the search field knows to take the cursor.
    private(set) var openCount = 0
    /// The row showing a tick because it was just copied.
    private(set) var copiedID: Int64?
    var picks = PasteQueue()
    var selection: Int64? { didSet { if selection != oldValue { loadPreview() } } }
    var query = "" { didSet { if query != oldValue { reload(after: .milliseconds(50), selectFirst: true) } } }
    var filter = ClipFilter.all { didSet { if filter != oldValue { reload(selectFirst: true) } } }

    /// The slim list under the menu bar icon, rather than the full window with a preview.
    private(set) var isCompact = false

    @ObservationIgnored var closePanel: (_ atOnce: Bool) -> Void = { _ in }
    @ObservationIgnored var showCopied: () -> Void = {}
    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored var openFull: () -> Void = {}
    @ObservationIgnored var confirmDeleteAll: () -> Void = {}
    @ObservationIgnored var confirmClearScreenshots: () -> Void = {}
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var restTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var resumeTask: Task<Void, Never>?
    @ObservationIgnored private var lastDeleted: DeletedClip?
    @ObservationIgnored private var pasteWatcher: Any?
    @ObservationIgnored private var imageQueue: AsyncStream<Int64>.Continuation?
    @ObservationIgnored private var watcher: ScreenshotWatcher?
    @ObservationIgnored private let newScreenshots: AsyncStream<(ClipDraft, ScreenshotMoment)>.Continuation
    /// Nothing is read or saved before the welcome window has explained why.
    @ObservationIgnored private var isSaving = false

    init(preferences: Preferences, store: HistoryStore, pasteboard: NSPasteboard) {
        self.preferences = preferences
        self.store = store
        isRealClipboard = pasteboard.name == .general
        let (events, eventSink) = AsyncStream.makeStream(of: ClipboardMonitor.Event.self)
        let (shots, shotSink) = AsyncStream.makeStream(of: (ClipDraft, ScreenshotMoment).self)
        newScreenshots = shotSink
        monitor = ClipboardMonitor(pasteboard: pasteboard, frontmost: {
            #if DEMO
            if let source = Demo.source { return source }
            #endif
            return SourceApp(NSWorkspace.shared.frontmostApplication)
        },
                                   onEvent: { eventSink.yield($0) })
        applyExclusions()
        Task { [weak self] in
            // One at a time, so quick copies are saved in the order they were made.
            for await event in events { await self?.handle(event) }
        }
        Task { [weak self] in
            for await (draft, moment) in shots { await self?.keepScreenshot(draft, taken: moment) }
        }
        if store.recoveredFrom != nil {
            show(Toast(message: "Your saved history was damaged. It was set aside and a new one started."))
        }
    }

    func start() {
        startReadingImages()
        refreshAccess()
        refreshScreenshots()
        reload(selectFirst: true)
        Task { await pruneNow() }
    }

    // MARK: Capturing

    func startSaving() {
        isSaving = true
        monitor.start()
        refreshScreenshots()
    }

    private func handle(_ event: ClipboardMonitor.Event) async {
        switch event {
        case .skipped(.unreadable): refreshAccess(readFailed: true)
        case .skipped: break
        case .copied(let draft):
            // A screenshot taken with ⌃⇧⌘4 goes to the clipboard instead of the folder.
            if draft.isScreenshot ? !preferences.savesScreenshots : draft.payload.kind == .image && !preferences.savesImages { return }
            if !oneByOne.isEmpty { stopOneByOne(message: "Stopped pasting one by one because you copied something new.") }
            do {
                let item = try await store.add(draft)
                if item.kind == .image, item.imageText == nil { imageQueue?.yield(item.id) }
                if item.kind == .file { rememberFiles(draft.payload.files, for: item.id) }
                refreshAccess()
                showCopied()
                reload(animated: true)
            } catch {
                report(error)
            }
        }
    }

    /// Saves a screenshot from the folder, unless it shows an app that nothing should be saved from.
    private func keepScreenshot(_ draft: ClipDraft, taken moment: ScreenshotMoment) async {
        guard preferences.savesScreenshots, let source = monitor.source(of: moment) else { return }
        var draft = draft
        draft.sourceID = source.id
        draft.sourceName = source.name
        await addScreenshot(draft, taken: moment.date)
    }

    func addScreenshot(_ draft: ClipDraft, taken date: Date) async {
        do {
            let item = try await store.add(draft, now: date)
            if item.imageText == nil { imageQueue?.yield(item.id) }
            showCopied()
            reload(animated: true)
        } catch {
            report(error)
        }
    }

    /// Starts, stops or moves the watching to match the settings, and where macOS saves screenshots right now.
    func refreshScreenshots() {
        guard preferences.savesScreenshots else {
            stopWatching()
            return screenshots = .off
        }
        #if DEMO
        if Demo.pretendsFolder { return screenshots = .on("Desktop") }
        #endif
        let expected = ScreenshotFolder.expected
        let name = ScreenshotFolder.name(of: expected)
        if let watcher, ScreenshotFolder.isSame(watcher.folder, expected) { return screenshots = .on(name) }
        stopWatching()
        screenshots = .needsFolder(name)
        guard let bookmark = preferences.screenshotFolder, let (folder, renewed) = ScreenshotFolder.open(bookmark) else { return }
        guard ScreenshotFolder.isSame(folder, expected) else { return folder.stopAccessingSecurityScopedResource() }
        if let renewed { preferences.screenshotFolder = renewed }
        guard isSaving else {
            folder.stopAccessingSecurityScopedResource()
            return screenshots = .on(name)
        }
        let watcher = ScreenshotWatcher(folder: folder, onScreenshot: { [newScreenshots] in newScreenshots.yield(($0, $1)) }, onLost: { [weak self] in
            Task { @MainActor in
                self?.stopWatching()
                self?.refreshScreenshots()
            }
        })
        guard watcher.start() else { return folder.stopAccessingSecurityScopedResource() }
        watcher.setPaused(isPaused)
        self.watcher = watcher
        screenshots = .on(name)
    }

    private func stopWatching() {
        watcher?.stop()
        watcher?.folder.stopAccessingSecurityScopedResource()
        watcher = nil
    }

    func setSavesScreenshots(_ saves: Bool) {
        preferences.savesScreenshots = saves
        refreshScreenshots()
    }

    /// - Parameter thenShow: Opens the screenshots tab again afterwards, because asking closes the window.
    func chooseScreenshotFolder(thenShow: Bool = false) {
        closePanel(true)
        if let bookmark = ScreenshotFolder.ask() {
            preferences.screenshotFolder = bookmark
            setSavesScreenshots(true)
        }
        guard thenShow else { return }
        openFull()
        filter = .screenshot
    }

    func retention(for item: ClipItem) -> Retention { item.isScreenshot ? preferences.screenshotRetention : preferences.retention }

    /// Done after saving, because a file on a slow or sleeping disk can take a while to answer.
    private func rememberFiles(_ files: [FileReference], for id: Int64) {
        let store = store
        Task.detached(priority: .utility) {
            let found = files.map { $0.bookmarked() }
            if found.contains(where: { $0.bookmark != nil }) { try? await store.setFiles(found, for: id) }
        }
    }

    /// Reads the words in images in the background, one image at a time.
    private func startReadingImages() {
        let (ids, sink) = AsyncStream.makeStream(of: Int64.self)
        imageQueue = sink
        let store = store
        Task.detached(priority: .utility) { [weak self] in
            for id in (try? await store.imagesWithoutText()) ?? [] { sink.yield(id) }
            for await id in ids {
                guard let image = try? await store.payload(for: id)?.image else { continue }
                let words = autoreleasepool { ImageTools.recognizeText(in: image) }
                try? await store.setImageText(words, for: id)
                await self?.reload()
            }
        }
    }

    func applyExclusions() { monitor.setExcluded(Set(preferences.excludedApps.map(\.id))) }

    var isPaused: Bool { pausedUntil != nil }

    /// Pauses for a while, or until resumed when no time is given.
    func pause(for duration: TimeInterval?) {
        pausedUntil = duration.map { Date().addingTimeInterval($0) } ?? .distantFuture
        monitor.setPaused(true)
        watcher?.setPaused(true)
        resumeTask?.cancel()
        guard let duration else { return }
        resumeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            if !Task.isCancelled { self?.resume() }
        }
    }

    func resume() {
        resumeTask?.cancel()
        pausedUntil = nil
        monitor.setPaused(false)
        watcher?.setPaused(false)
    }

    func refreshAccess(readFailed: Bool = false) {
        #if DEMO
        if let pretend = Demo.pretendAccess { return access = pretend == .notAsked && hasRead ? .allowed : pretend }
        #endif
        guard isRealClipboard, #available(macOS 15.4, *) else { return access = .allowed }
        Task {
            guard let behavior = try? await monitor.perform({ $0.accessBehavior }) else { return }
            access = switch behavior {
            case .alwaysAllow: .allowed
            case .alwaysDeny: .denied
            case .ask: .asksEveryTime
            // Never asked, or a macOS that doesn't ask. Only a read shows which of the two it is.
            default: readFailed ? .denied : hasRead || preferences.hasSeenWelcome ? .allowed : .notAsked
            }
        }
    }

    /// Reads the clipboard once, which is what makes macOS ask. The text is thrown away.
    func askForAccess() async {
        _ = await clipboardText()
        hasRead = true
        refreshAccess()
    }

    /// For text the user copies or pastes inside CopyAttic's own fields.
    func copyText(_ text: String) {
        Task {
            try? await monitor.perform { pasteboard in
                pasteboard.clearContents()
                pasteboard.setString(text, forType: .string)
            }
        }
    }

    func clipboardText() async -> String? { try? await monitor.perform { $0.string(forType: .string) } }

    private func write(_ payloads: [ClipPayload], plainTextOnly: Bool) async throws {
        try await monitor.perform { try PasteboardWriter.write(payloads, plainTextOnly: plainTextOnly, to: $0) }
    }

    // MARK: Showing

    /// Large previews are let go once the panel has been closed for a moment.
    func panelDidClose() {
        restTask?.cancel()
        restTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            previewTask?.cancel()
            preview = nil
        }
    }

    func panelWillOpen(compact: Bool) {
        restTask?.cancel()
        isCompact = compact
        openCount += 1
        query = ""
        filter = .all
        picks.clear()
        refreshAccess()
        refreshScreenshots()
        reload(selectFirst: true)
    }

    func reload(after delay: Duration = .zero, selectFirst: Bool = false, animated: Bool = false) {
        reloadTask?.cancel()
        reloadTask = Task {
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            do {
                let limit = selectFirst ? Self.pageSize : max(items.count, Self.pageSize)
                let page = try await store.page(query: query, filter: filter, limit: limit + 1)
                let stats = try await store.stats()
                guard !Task.isCancelled else { return }
                hasMore = page.count > limit
                let new = Array(page.prefix(limit))
                if animated { Motion.run { setItems(new) } } else { setItems(new) }
                self.stats = stats
                if selectFirst || !items.contains(where: { $0.id == selection }) { selection = items.first?.id }
            } catch {
                report(error)
            }
        }
    }

    func loadMore() {
        guard hasMore else { return }
        hasMore = false
        let (query, filter, offset) = (query, filter, items.count)
        Task {
            guard let page = try? await store.page(query: query, filter: filter, limit: Self.pageSize + 1, offset: offset),
                  query == self.query, filter == self.filter, offset == items.count else { return }
            hasMore = page.count > Self.pageSize
            setItems(items + page.prefix(Self.pageSize))
        }
    }

    private func setItems(_ new: [ClipItem]) {
        guard new != items || sections.isEmpty else { return }
        items = new
        var grouped: [HistorySection] = []
        for item in new {
            let label = Format.day(item.copiedAt)
            if grouped.last?.id == label { grouped[grouped.count - 1].items.append(item) } else {
                grouped.append(HistorySection(id: label, items: [item]))
            }
        }
        sections = grouped
    }

    var selectedItem: ClipItem? { items.first { $0.id == selection } }

    func moveSelection(by step: Int) {
        guard !items.isEmpty else { return }
        let current = items.firstIndex { $0.id == selection } ?? 0
        let target = min(max(current + step, 0), items.count - 1)
        selection = items[target].id
        if target > items.count - 10 { loadMore() }
    }

    func cycleFilter(by step: Int) {
        let all = ClipFilter.allCases
        let index = all.firstIndex(of: filter)!
        filter = all[(index + step + all.count) % all.count]
    }

    private func loadPreview() {
        previewTask?.cancel()
        guard let id = selection else { return preview = nil }
        previewTask = Task {
            // Holding an arrow key moves quickly, so wait until it settles.
            try? await Task.sleep(for: .milliseconds(preview == nil ? 0 : 40))
            guard !Task.isCancelled, let payload = try? await store.payload(for: id) else { return }
            let content: Preview.Content?
            switch payload.kind {
            case .text, .link:
                let text = payload.text ?? ""
                let start = String(text.prefix(Self.previewLimit))
                content = .text(start, shownOnly: start.utf8.count < text.utf8.count ? Self.previewLimit : nil)
            case .image:
                let image = await Task.detached { payload.image.flatMap { ImageTools.downsample($0, maxPixels: 1_200) } }.value
                content = image.map { .image(NSImage(cgImage: $0, size: .zero)) }
            case .file:
                content = .files(payload.files.enumerated().map { index, file in
                    PasteboardWriter.withFile(file) { url in
                        let folder = (url ?? URL(filePath: file.path)).deletingLastPathComponent().path
                        return PreviewFile(id: index, name: url?.lastPathComponent ?? file.name,
                                           folder: (folder as NSString).abbreviatingWithTildeInPath,
                                           icon: Icons.file(named: file.name, at: url), isMissing: url == nil)
                    }
                })
            }
            guard !Task.isCancelled, let content else { return }
            preview = Preview(itemID: id, content: content)
        }
    }

    // MARK: Using

    /// Puts an item on the clipboard, and pastes it too when the user has switched that on.
    func use(_ id: Int64, plainText: Bool = false) {
        Task {
            do {
                guard var payload = try await store.payload(for: id) else { return }
                if plainText, payload.kind == .image {
                    let words = try await store.item(id)?.imageText ?? ""
                    guard !words.isEmpty else { return show(Toast(message: "No words were found in this image.")) }
                    payload = ClipPayload(kind: .text, text: words)
                }
                let isText = payload.kind == .text || payload.kind == .link
                try await write([payload], plainTextOnly: plainText || (isText && preferences.alwaysPlainText))
                try await store.touch(id)
                finishCopy(of: id)
            } catch {
                report(error)
            }
        }
    }

    /// Copies every picked item as one, in the order they were picked.
    func usePicksTogether() {
        let ids = picks.ids
        Task {
            do {
                var payloads: [ClipPayload] = []
                for id in ids { if let payload = try await store.payload(for: id) { payloads.append(payload) } }
                try await write(payloads, plainTextOnly: preferences.alwaysPlainText)
                finishCopy(of: nil)
            } catch {
                report(error)
            }
        }
    }

    private func finishCopy(of id: Int64?) {
        picks.clear()
        showCopied()
        if preferences.pastesOnClick, PasteService.isAllowed {
            closePanel(true)
            Task {
                // Gives the user's app a moment to become the one receiving keys again.
                try? await Task.sleep(for: .milliseconds(120))
                PasteService.pressPaste()
            }
            return
        }
        // The copy is already done. The tick only stays long enough to be seen.
        Motion.run(Motion.quick) { copiedID = id }
        Task {
            if id != nil, !Motion.isReduced { try? await Task.sleep(for: .milliseconds(260)) }
            closePanel(false)
            try? await Task.sleep(for: .milliseconds(120))
            copiedID = nil
        }
    }

    // MARK: Pasting one by one

    func startOneByOne() {
        guard PasteService.canNoticePaste else {
            PasteService.askToNoticePaste()
            return show(Toast(message: "Allow CopyAttic under Input Monitoring first, so it can tell when you press \u{2318}V."))
        }
        let queue = picks
        guard let first = queue.next else { return }
        Task { [self] in
            do {
                try await load(first)
                oneByOne = queue
                picks.clear()
                closePanel(true)
                if let pasteWatcher { NSEvent.removeMonitor(pasteWatcher) }
                pasteWatcher = PasteService.onPaste { [weak self = self] in self?.didPasteOne() }
            } catch {
                report(error)
            }
        }
    }

    private func didPasteOne() {
        Task {
            // The app being pasted into needs time to read the current item before it is replaced.
            try? await Task.sleep(for: .milliseconds(300))
            guard !oneByOne.isEmpty else { return }
            guard let next = oneByOne.advance() else { return stopOneByOne(message: nil) }
            do { try await load(next) } catch {
                stopOneByOne(message: nil)
                report(error)
            }
        }
    }

    func stopOneByOne(message: String?) {
        oneByOne.clear()
        if let pasteWatcher { NSEvent.removeMonitor(pasteWatcher) }
        pasteWatcher = nil
        reload()
        if let message { show(Toast(message: message)) }
    }

    private func load(_ id: Int64) async throws {
        guard let payload = try await store.payload(for: id) else { return }
        try await write([payload], plainTextOnly: preferences.alwaysPlainText && payload.kind != .image && payload.kind != .file)
    }

    // MARK: Managing

    func togglePin(_ id: Int64) {
        guard let item = items.first(where: { $0.id == id }) else { return }
        change { try await $0.setPinned(id, !item.isPinned) }
    }

    func delete(_ id: Int64) {
        let index = items.firstIndex { $0.id == id }
        Task {
            do {
                guard let deleted = try await store.delete(id) else { return }
                lastDeleted = deleted
                picks.remove(id)
                if selection == id, let index {
                    selection = items.indices.contains(index + 1) ? items[index + 1].id : items.dropLast().last?.id
                }
                reload(animated: true)
                show(Toast(message: "Deleted", offersUndo: true))
            } catch {
                report(error)
            }
        }
    }

    func undoDelete() {
        guard let deleted = lastDeleted else { return }
        lastDeleted = nil
        toast = nil
        change { try await $0.restore(deleted) }
    }

    func deleteAll(keepPinned: Bool) {
        lastDeleted = nil
        preview = nil
        change { try await $0.deleteAll(keepPinned: keepPinned) }
    }

    func clearScreenshots(keepPinned: Bool) {
        lastDeleted = nil
        preview = nil
        change { try await $0.deleteAll(.screenshots, keepPinned: keepPinned) }
    }

    func pruneNow() async {
        do {
            let copies = try await store.prune(preferences.retention, of: .copies)
            let screenshots = try await store.prune(preferences.screenshotRetention, of: .screenshots)
            if copies + screenshots > 0 { reload() }
        } catch {
            report(error)
        }
    }

    private func change(_ work: @escaping @Sendable (HistoryStore) async throws -> Void) {
        let store = store
        Task {
            do { try await work(store) } catch { report(error) }
            reload(animated: true)
        }
    }

    // MARK: Messages

    func show(_ toast: Toast) {
        self.toast = toast
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(toast.offersUndo ? 6 : 4))
            guard !Task.isCancelled else { return }
            self.toast = nil
            // The deleted item is only held in memory while Undo is on screen.
            if toast.offersUndo { lastDeleted = nil }
        }
    }

    private func report(_ error: Error) {
        let message = (error as? LocalizedError)?.errorDescription ?? "Something went wrong. \(error)"
        show(Toast(message: message))
    }
}
