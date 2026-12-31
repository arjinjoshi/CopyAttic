import AppKit
import os
import Testing
@testable import CopyAtticCore

/// Runs the real monitor against a private clipboard.
@Suite struct MonitorTests {
    private final class Recorder: Sendable {
        private let seen = OSAllocatedUnfairLock(initialState: [String]())
        func add(_ event: ClipboardMonitor.Event) {
            let entry = switch event {
            case .copied(let draft): "\(draft.payload.text ?? "?") from \(draft.sourceName ?? "?")"
            case .skipped(let reason): "skipped \(reason)"
            }
            seen.withLock { $0.append(entry) }
        }
        var all: [String] { seen.withLock { $0 } }
    }

    private let board = NSPasteboard.withUniqueName()
    private let recorder = Recorder()
    private let notes = SourceApp(id: "notes", name: "Notes")
    private let vault = SourceApp(id: "vault", name: "Vault")

    private func copy(_ string: String) {
        board.clearContents()
        board.setString(string, forType: .string)
    }

    private func settle() async { try? await Task.sleep(for: .milliseconds(180)) }

    private func monitor() async -> ClipboardMonitor {
        let recorder = recorder
        let monitor = ClipboardMonitor(pasteboard: board, interval: 0.05, frontmost: { nil }, onEvent: { recorder.add($0) })
        monitor.setExcluded(["vault"])
        monitor.appBecameActive(notes)
        copy("already there")
        monitor.start()
        await settle()
        return monitor
    }

    @Test func keepsCopiesInOrderAndIgnoresWhatWasThereBefore() async {
        let monitor = await monitor()
        for word in ["one", "two", "three"] {
            copy(word)
            await settle()
        }
        #expect(recorder.all == ["one from Notes", "two from Notes", "three from Notes"])
        withExtendedLifetime(monitor) {}
    }

    /// Many apps empty the clipboard first and only add the copy once it is ready.
    @Test func slowCopiesAreNotLost() async {
        let monitor = await monitor()
        board.clearContents()
        try? await Task.sleep(for: .milliseconds(400))
        board.setString("worth the wait", forType: .string)
        await settle()
        await settle()
        #expect(recorder.all == ["worth the wait from Notes"])
        withExtendedLifetime(monitor) {}
    }

    @Test func privateMarkAddedJustAfterTheTextStillCounts() async {
        let monitor = await monitor()
        for number in 1...12 {
            copy("secret \(number)")
            try? await Task.sleep(for: .milliseconds(15))
            board.setString("", forType: .init("org.nspasteboard.ConcealedType"))
            // Uneven on purpose, so the copies land at different points between two checks.
            try? await Task.sleep(for: .milliseconds(170 + number * 7))
        }
        #expect(recorder.all == Array(repeating: "skipped markedPrivate", count: 12))
        withExtendedLifetime(monitor) {}
    }

    @Test func pausedCopiesAreNeverPickedUpLater() async {
        let monitor = await monitor()
        monitor.setPaused(true)
        copy("private")
        await settle()
        monitor.setPaused(false)
        await settle()
        copy("public")
        await settle()
        #expect(recorder.all == ["public from Notes"])
    }

    @Test func excludedAppsStayExcludedHoweverFastTheUserSwitches() async {
        let monitor = await monitor()
        monitor.appBecameActive(vault)
        copy("secret one")
        await settle()
        #expect(recorder.all.isEmpty)

        // Copy in the vault, then pass through three other apps before the next check.
        monitor.appBecameActive(notes)
        try? await Task.sleep(for: .milliseconds(500))
        monitor.appBecameActive(vault)
        copy("secret two")
        for name in ["a", "b", "c"] { monitor.appBecameActive(SourceApp(id: name, name: name)) }
        await settle()
        #expect(recorder.all.isEmpty)

        try? await Task.sleep(for: .milliseconds(500))
        copy("fine")
        await settle()
        #expect(recorder.all == ["fine from c"])
    }

    @Test func appFoundInFrontAtTheLastMomentCounts() async {
        let recorder = recorder, vault = vault
        // No switch was reported yet, but the app in front turns out to be the excluded one.
        let monitor = ClipboardMonitor(pasteboard: board, interval: 0.05, frontmost: { vault }, onEvent: { recorder.add($0) })
        monitor.setExcluded(["vault"])
        monitor.appBecameActive(notes)
        monitor.start()
        await settle()
        copy("secret")
        await settle()
        #expect(recorder.all.isEmpty)
    }

    @Test func historyKnowsEveryAppSinceTheLastCheck() {
        var history = SourceHistory()
        history.activate(notes, at: start)
        history.activate(vault, at: start + 10)
        history.activate(notes, at: start + 11)
        #expect(history.apps(inFrontSince: start + 10.5).map(\.id) == ["vault", "notes"])
        #expect(history.apps(inFrontSince: start + 12).map(\.id) == ["notes"])
        history.forget(before: start + 12)
        #expect(history.apps(inFrontSince: start).map(\.id) == ["notes"])
    }
}
