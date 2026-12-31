import AppKit
import os

/// Which app was in front, so a copy can be credited to it or ignored.
public struct SourceApp: Sendable, Equatable {
    public var id: String?
    public var name: String?

    public init(id: String? = nil, name: String? = nil) {
        self.id = id
        self.name = name
    }
}

/// Remembers which apps were in front and when. The clipboard is only checked every so often, so a copy could
/// have come from any app that was in front since the check before, not just the one in front now.
struct SourceHistory: Sendable {
    private(set) var current = SourceApp()
    private var left: [(app: SourceApp, at: Date)] = []

    mutating func activate(_ app: SourceApp, at date: Date) {
        guard app != current else { return }
        left.append((current, date))
        current = app
    }

    func apps(inFrontSince date: Date) -> [SourceApp] {
        left.filter { $0.at >= date }.map(\.app) + [current]
    }

    /// Every app that was in front at some point between two moments, in order.
    func apps(inFrontFrom start: Date, to end: Date) -> [SourceApp] {
        var cameForward = Date.distantPast
        var found: [SourceApp] = []
        for (app, at) in left + [(current, .distantFuture)] {
            if at >= start, cameForward <= end { found.append(app) }
            cameForward = at
        }
        return found
    }

    mutating func forget(before date: Date) { left.removeAll { $0.at < date } }
}

/// Watches the clipboard from its own queue. Reading can block while macOS asks the user for
/// permission, and that must never freeze the app.
public final class ClipboardMonitor: @unchecked Sendable {
    public enum Event: Sendable {
        case copied(ClipDraft)
        case skipped(SkipReason)
    }

    private struct State {
        var sources = SourceHistory()
        var excluded: Set<String> = []
        var isPaused = false
        /// When the last pause ended.
        var resumed = Date.distantPast
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let queue = DispatchQueue(label: "clipboard", qos: .userInitiated)
    // These are only touched on `queue`.
    private let pasteboard: NSPasteboard
    private var lastCount = 0
    private var lastCheck = Date()
    private var timer: DispatchSourceTimer?

    private let interval: Double
    /// macOS can report an app switch slightly late.
    private let margin = 0.3
    /// Apps can add the parts of one copy one after another: the text, then its styles, then a "private" mark.
    /// Waiting this long before reading gives them time to finish.
    private let settling = 0.05
    /// Some apps empty the clipboard first and add the copy only when it is ready. After this long it counts as empty.
    private let emptyLimit = 5.0
    /// The copy being waited for, and when it was first seen.
    private var noticed: (count: Int, date: Date)?
    private let frontmost: @MainActor @Sendable () -> SourceApp?
    private let onEvent: @Sendable (Event) -> Void

    /// - Parameter frontmost: The app in front right now, asked for only when something was copied.
    public init(pasteboard: NSPasteboard, interval: Double = 0.2, frontmost: @escaping @MainActor @Sendable () -> SourceApp?,
                onEvent: @escaping @Sendable (Event) -> Void) {
        self.pasteboard = pasteboard
        self.interval = interval
        self.frontmost = frontmost
        self.onEvent = onEvent
    }

    public func start() {
        queue.async { [self] in
            guard timer == nil else { return }
            lastCount = pasteboard.changeCount
            lastCheck = Date()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(10))
            timer.setEventHandler { [weak self] in self?.check() }
            timer.resume()
            self.timer = timer
        }
    }

    public func setPaused(_ paused: Bool) {
        state.withLock { state in
            if state.isPaused, !paused { state.resumed = Date() }
            state.isPaused = paused
        }
    }
    public func setExcluded(_ ids: Set<String>) { state.withLock { $0.excluded = ids } }
    public func appBecameActive(_ app: SourceApp) { appBecameActive(app, at: Date()) }
    func appBecameActive(_ app: SourceApp, at date: Date) { state.withLock { $0.sources.activate(app, at: date) } }

    /// Runs `work` between two checks. macOS crashes an app that uses one clipboard from two threads at once, so
    /// everything in the app that touches the clipboard goes through here.
    public func perform<Value: Sendable>(_ work: @escaping @Sendable (NSPasteboard) throws -> Value) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in continuation.resume(with: Result { try work(pasteboard) }) }
        }
    }

    private func check() {
        let started = Date()
        let since = lastCheck.addingTimeInterval(-margin)
        let count = pasteboard.changeCount
        guard count != lastCount else {
            lastCheck = started
            // Kept well past the last check, because a copy may still be waiting for its final answer below, and
            // a screenshot can reach its folder long after it was taken.
            state.withLock { $0.sources.forget(before: since.addingTimeInterval(-ScreenshotMoment.longestWait - 60)) }
            return
        }
        // Only the first look at a copy waits for the main thread. Waiting twice could miss the next copy.
        if noticed?.count != count, let app = DispatchQueue.main.sync(execute: { MainActor.assumeIsolated(frontmost) }) {
            appBecameActive(app)
        }

        // Ruled out before reading, so an excluded app's copy never even enters memory.
        guard let source = allowedSource(since: since) else { return finish(count, started) }
        // Returning without finishing means a later check looks at the same copy again.
        let age = waitingTime(for: count, now: started)
        guard age >= settling else { return }
        let outcome = autoreleasepool { PasteboardReader.read(pasteboard, expecting: count) }
        if case .empty = outcome, age < emptyLimit { return }
        // Replaced during the read. Leaving `lastCount` alone makes the next check judge the new copy afresh.
        if case .changed = outcome { return }
        finish(count, started)
        guard allowedSource(since: since) != nil else { return }
        // Asked again before anything is saved: macOS can still name the previous app for a moment after a switch, and
        // reading may have waited on a permission question. Nothing waits for the answer, so no later copy is missed.
        DispatchQueue.main.async { [self] in
            if let app = MainActor.assumeIsolated(frontmost) { appBecameActive(app) }
            guard allowedSource(since: since) != nil else { return }
            switch outcome {
            case .empty, .changed: break
            case .skipped(let reason): onEvent(.skipped(reason))
            case .draft(var draft):
                draft.sourceID = source.id
                draft.sourceName = source.name
                onEvent(.copied(draft))
            }
        }
    }

    /// The app to credit for a screenshot taken at this moment, or nil if it must not be kept. One that could have been
    /// taken during a pause, or while an excluded app was in front, counts as if it was.
    public func source(of moment: ScreenshotMoment) -> SourceApp? {
        state.withLock { state in
            guard !state.isPaused, moment.window.lowerBound >= state.resumed else { return nil }
            let around = state.sources.apps(inFrontFrom: moment.window.lowerBound.addingTimeInterval(-margin),
                                            to: moment.window.upperBound.addingTimeInterval(margin))
            guard !around.contains(where: { $0.id.map(state.excluded.contains) ?? false }) else { return nil }
            return state.sources.apps(inFrontFrom: moment.date, to: moment.date).last
        }
    }

    /// How long ago this copy was first seen. The first time, an extra check is planned for when it should be complete.
    private func waitingTime(for count: Int, now: Date) -> Double {
        if let noticed, noticed.count == count { return now.timeIntervalSince(noticed.date) }
        noticed = (count, now)
        // Counted from when the check began, so a wait for the main thread is not added on top.
        let age = Date().timeIntervalSince(now)
        queue.asyncAfter(deadline: .now() + max(0, settling - age) + 0.002) { [weak self] in self?.check() }
        return 0
    }

    private func finish(_ count: Int, _ date: Date) {
        lastCount = count
        lastCheck = date
        noticed = nil
    }

    /// The app to credit, or nil if copies must not be kept right now. Copies made while paused are passed over for good.
    private func allowedSource(since date: Date) -> SourceApp? {
        state.withLock { state in
            guard !state.isPaused else { return nil }
            let excluded = state.excluded
            let recent = state.sources.apps(inFrontSince: date)
            guard !recent.contains(where: { $0.id.map(excluded.contains) ?? false }) else { return nil }
            return state.sources.current
        }
    }
}
