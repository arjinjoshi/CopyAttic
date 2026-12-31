import AppKit
import CopyAtticCore
import os

/// Which app was in front, so a copy can be credited to it or ignored.
struct SourceApp: Sendable, Equatable {
    var id: String?
    var name: String?
}

/// Watches the clipboard from its own queue. Reading can block while macOS asks the user for
/// permission, and that must never freeze the app.
final class ClipboardMonitor: @unchecked Sendable {
    enum Event: Sendable {
        case copied(ClipDraft)
        case skipped(SkipReason)
    }

    static let interval = 0.4

    private struct State {
        var current = SourceApp()
        var previous = SourceApp()
        var switchedAt = Date.distantPast
        var excluded: Set<String> = []
        var isPaused = false
        var ignoredCount = -1
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let queue = DispatchQueue(label: "clipboard", qos: .userInitiated)
    /// Only touched on `queue`, apart from the change counter.
    private let pasteboard: NSPasteboard
    private var lastCount = 0
    private var timer: DispatchSourceTimer?
    private let onEvent: @Sendable (Event) -> Void

    init(pasteboard: NSPasteboard, onEvent: @escaping @Sendable (Event) -> Void) {
        self.pasteboard = pasteboard
        self.onEvent = onEvent
    }

    func start() {
        queue.async { [self] in
            guard timer == nil else { return }
            lastCount = pasteboard.changeCount
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + Self.interval, repeating: Self.interval, leeway: .milliseconds(80))
            timer.setEventHandler { [weak self] in self?.check() }
            timer.resume()
            self.timer = timer
        }
    }

    func setPaused(_ paused: Bool) { state.withLock { $0.isPaused = paused } }
    func setExcluded(_ ids: Set<String>) { state.withLock { $0.excluded = ids } }

    func appBecameActive(_ app: SourceApp) {
        state.withLock {
            guard $0.current != app else { return }
            $0.previous = $0.current
            $0.current = app
            $0.switchedAt = Date()
        }
    }

    /// Reads once so macOS shows its permission question while the welcome screen explains it.
    func askForAccess(then finished: @escaping @Sendable () -> Void) {
        queue.async { [self] in
            _ = pasteboard.string(forType: .string)
            finished()
        }
    }

    private func check() {
        let count = pasteboard.changeCount
        guard count != lastCount else { return }
        lastCount = count
        let now = state.withLock { $0 }
        // While paused, copies are passed over for good, not saved up for later.
        guard !now.isPaused else { return }
        var recent = [now.current.id]
        // Someone can copy and switch apps between two checks, so the app they just left counts too.
        if Date().timeIntervalSince(now.switchedAt) < Self.interval * 2 { recent.append(now.previous.id) }
        guard !recent.contains(where: { $0.map(now.excluded.contains) ?? false }) else { return }

        autoreleasepool {
            switch PasteboardReader.read(pasteboard) {
            case .empty: break
            case .skipped(let reason): onEvent(.skipped(reason))
            case .draft(var draft):
                draft.sourceID = now.current.id
                draft.sourceName = now.current.name
                onEvent(.copied(draft))
            }
        }
    }
}
