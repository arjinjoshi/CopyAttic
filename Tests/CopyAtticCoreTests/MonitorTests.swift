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

    /// Other apps copy from their own process. Inside this one, the clipboard may only be used on the monitor's queue.
    private func copy(_ string: String, _ monitor: ClipboardMonitor) async {
        try? await monitor.perform { board in
            board.clearContents()
            board.setString(string, forType: .string)
        }
    }

    private func settle() async { try? await Task.sleep(for: .milliseconds(180)) }

    /// Waits for the events themselves, because a busy test machine can need longer than any fixed pause.
    /// Then a little more, so an event that should not be there would still be seen.
    private func settle(until count: Int) async {
        for _ in 0..<100 where recorder.all.count < count { try? await Task.sleep(for: .milliseconds(50)) }
        await settle()
    }

    private func monitor() async -> ClipboardMonitor {
        let recorder = recorder
        let monitor = ClipboardMonitor(pasteboard: board, interval: 0.05, frontmost: { nil }, onEvent: { recorder.add($0) })
        monitor.setExcluded(["vault"])
        monitor.appBecameActive(notes)
        await copy("already there", monitor)
        monitor.start()
        await settle()
        return monitor
    }

    @Test func keepsCopiesInOrderAndIgnoresWhatWasThereBefore() async {
        let monitor = await monitor()
        for (index, word) in ["one", "two", "three"].enumerated() {
            await copy(word, monitor)
            await settle(until: index + 1)
        }
        #expect(recorder.all == ["one from Notes", "two from Notes", "three from Notes"])
        withExtendedLifetime(monitor) {}
    }

    /// Many apps empty the clipboard first and only add the copy once it is ready.
    @Test func slowCopiesAreNotLost() async {
        let monitor = await monitor()
        _ = try? await monitor.perform { $0.clearContents() }
        try? await Task.sleep(for: .milliseconds(400))
        _ = try? await monitor.perform { $0.setString("worth the wait", forType: .string) }
        await settle(until: 1)
        #expect(recorder.all == ["worth the wait from Notes"])
        withExtendedLifetime(monitor) {}
    }

    @Test func privateMarkAddedJustAfterTheTextStillCounts() async {
        let monitor = await monitor()
        for number in 1...12 {
            await copy("secret \(number)", monitor)
            try? await Task.sleep(for: .milliseconds(15))
            _ = try? await monitor.perform { $0.setString("", forType: .init("org.nspasteboard.ConcealedType")) }
            // Uneven on purpose, so the copies land at different points between two checks.
            try? await Task.sleep(for: .milliseconds(170 + number * 7))
        }
        await settle(until: 12)
        #expect(recorder.all == Array(repeating: "skipped markedPrivate", count: 12))
        withExtendedLifetime(monitor) {}
    }

    @Test func pausedCopiesAreNeverPickedUpLater() async {
        let monitor = await monitor()
        monitor.setPaused(true)
        await copy("private", monitor)
        await settle()
        monitor.setPaused(false)
        await settle()
        await copy("public", monitor)
        await settle(until: 1)
        #expect(recorder.all == ["public from Notes"])
    }

    @Test func excludedAppsStayExcludedHoweverFastTheUserSwitches() async {
        let monitor = await monitor()
        monitor.appBecameActive(vault)
        await copy("secret one", monitor)
        await settle()
        #expect(recorder.all.isEmpty)

        // Copy in the vault, then pass through three other apps before the next check.
        monitor.appBecameActive(notes)
        try? await Task.sleep(for: .milliseconds(500))
        monitor.appBecameActive(vault)
        await copy("secret two", monitor)
        for name in ["a", "b", "c"] { monitor.appBecameActive(SourceApp(id: name, name: name)) }
        await settle()
        #expect(recorder.all.isEmpty)

        // Long enough that the vault no longer counts as recent, even if a check comes late.
        try? await Task.sleep(for: .seconds(1))
        await copy("fine", monitor)
        await settle(until: 1)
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
        await copy("secret", monitor)
        await settle()
        #expect(recorder.all.isEmpty)
    }

    /// macOS can still name the previous app for a moment after a switch, so the front app is asked for again
    /// before anything is saved.
    @Test func excludedAppNoticedLateIsStillExcluded() async {
        let asked = OSAllocatedUnfairLock(initialState: 0)
        let monitor = ClipboardMonitor(pasteboard: board, interval: 0.05, frontmost: {
            let times = asked.withLock { $0 += 1; return $0 }
            return times == 1 ? SourceApp(id: "notes", name: "Notes") : SourceApp(id: "vault", name: "Vault")
        }, onEvent: { [recorder] in recorder.add($0) })
        monitor.setExcluded(["vault"])
        monitor.start()
        await settle()
        await copy("secret", monitor)
        await settle()
        #expect(recorder.all.isEmpty)
    }

    /// Using one clipboard from two threads crashes, so this would take the whole test run down with it.
    @Test func writingWhileWatchingIsSafe() async throws {
        let monitor = await monitor()
        await withTaskGroup(of: Void.self) { group in
            for number in 0..<400 {
                group.addTask {
                    try? await monitor.perform { try PasteboardWriter.write([ClipPayload(kind: .text, text: "item \(number)")], to: $0) }
                    _ = try? await monitor.perform { $0.string(forType: .string) }
                }
            }
        }
        await settle()
        // Everything written here is the app's own work, so none of it counts as a new copy.
        #expect(recorder.all.allSatisfy { $0 == "skipped ownCopy" })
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
