import AppKit
import ImageIO
import os
import SQLite3
import Testing
@testable import CopyAtticCore

/// A picture with the note macOS puts inside every screenshot.
func screenshotPicture(_ words: String = "", type: String = "public.png") -> Data {
    let source = CGImageSourceCreateWithData(PasteboardTests.picture(words) as CFData, nil)!
    let output = NSMutableData()
    let destination = CGImageDestinationCreateWithData(output, type as CFString, 1, nil)!
    CGImageDestinationAddImageFromSource(destination, source, 0,
                                         [kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "Screenshot"]] as CFDictionary)
    CGImageDestinationFinalize(destination)
    return output as Data
}

private func shot(_ byte: UInt8, from app: String? = nil) -> ClipDraft {
    ClipDraft(payload: ClipPayload(kind: .image, image: Data([byte])), sourceName: app, isScreenshot: true)
}

@Suite struct ScreenshotHistoryTests {
    let store: HistoryStore
    let directory: URL

    init() throws {
        directory = temporaryDirectory()
        store = try HistoryStore(directory: directory)
    }

    @Test func screenshotsHaveTheirOwnTab() async throws {
        try await store.add(text("words"), now: start)
        let picture = try await store.add(ClipDraft(payload: ClipPayload(kind: .image, image: Data([1]))), now: start + 1)
        let first = try await store.add(shot(2), now: start + 2)
        let second = try await store.add(shot(3), now: start + 3)
        #expect(first.isScreenshot && !picture.isScreenshot)
        #expect(try await store.page(filter: .screenshot).map(\.id) == [second.id, first.id])
        #expect(try await store.page().map(\.title) == ["Image", "words"])
        #expect(try await store.page(filter: .image).map(\.id) == [picture.id])
        #expect(try await store.stats().itemCount == 4)
        #expect(try await store.stats().screenshotCount == 2)
    }

    @Test func pinnedScreenshotsAreUnderPinnedToo() async throws {
        let item = try await store.add(shot(1))
        try await store.setPinned(item.id, true)
        #expect(try await store.page(filter: .pinned).map(\.id) == [item.id])
        #expect(try await store.page(filter: .screenshot).map(\.id) == [item.id])
    }

    @Test func searchingEverythingFindsScreenshots() async throws {
        let item = try await store.add(shot(1, from: "Safari"))
        try await store.setImageText("Boarding pass, gate 14", for: item.id)
        #expect(try await store.page(query: "boarding").map(\.id) == [item.id])
        #expect(try await store.page(query: "boarding", filter: .screenshot).map(\.id) == [item.id])
        #expect(try await store.page(query: "screenshot safari").map(\.id) == [item.id])
        #expect(try await store.page(query: "boarding", filter: .image).isEmpty)
    }

    @Test func theSamePictureTwiceStaysOneScreenshot() async throws {
        let picture = ClipDraft(payload: ClipPayload(kind: .image, image: Data([1])))
        try await store.add(picture, now: start)
        #expect(try await store.add(shot(1), now: start + 1).isScreenshot)
        // Copied again from somewhere that doesn't say it is a screenshot.
        #expect(try await store.add(picture, now: start + 2).isScreenshot)
        #expect(try await store.stats().itemCount == 1)
    }

    @Test func screenshotsAndCopiesHaveSeparateLimits() async throws {
        let now = start + 100 * 86_400
        try await store.add(text("copy, 10 days"), now: now - 10 * 86_400)
        try await store.add(text("copy, 40 days"), now: now - 40 * 86_400)
        let old = try await store.add(shot(1), now: now - 10 * 86_400)
        let pinned = try await store.add(shot(2), now: now - 50 * 86_400)
        try await store.setPinned(pinned.id, true)
        let fresh = try await store.add(shot(3), now: now - 6 * 86_400)

        #expect(try await store.countExpired(.days(7), of: .screenshots, now: now) == 1)
        #expect(try await store.countExpired(.days(30), of: .copies, now: now) == 1)
        #expect(try await store.prune(.days(7), of: .screenshots, now: now) == 1)
        #expect(try await store.item(old.id) == nil)
        #expect(try await store.page(filter: .screenshot).map(\.id) == [fresh.id, pinned.id])
        #expect(try await store.page().count == 2)
        #expect(try await store.prune(.days(30), of: .copies, now: now) == 1)
        #expect(try await store.page().map(\.title) == ["copy, 10 days"])
        #expect(try await store.prune(.never, of: .screenshots, now: now + 9_000 * 86_400) == 0)
    }

    @Test func clearingScreenshotsLeavesCopiesAlone() async throws {
        let secret = Data("zebra-quartz-90417".utf8)
        try await store.add(text("copy"))
        try await store.add(ClipDraft(payload: ClipPayload(kind: .image, image: Data([1]))))
        try await store.add(ClipDraft(payload: ClipPayload(kind: .image, image: secret), isScreenshot: true))
        let pinned = try await store.add(shot(3))
        try await store.setPinned(pinned.id, true)
        #expect(try await store.stats().pinnedScreenshotCount == 1)

        try await store.deleteAll(.screenshots, keepPinned: true)
        #expect(try await store.page(filter: .screenshot).map(\.id) == [pinned.id])
        #expect(try await store.page().count == 2)
        let bytes = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .reduce(into: Data()) { $0.append(try Data(contentsOf: $1)) }
        #expect(!bytes.contains(secret))

        try await store.deleteAll(.screenshots, keepPinned: false)
        #expect(try await store.page(filter: .screenshot).isEmpty)
        #expect(try await store.stats().itemCount == 2)
    }

    @Test func undoBringsAScreenshotBackToItsTab() async throws {
        let item = try await store.add(shot(1))
        let deleted = try #require(try await store.delete(item.id))
        try await store.restore(deleted)
        #expect(try await store.page(filter: .screenshot) == [item])
    }

    /// A big history is not rewritten for every few items that expire, and what expired is still gone from the disk.
    @Test func expiredItemsAreGoneFromDiskWithoutRewritingEverything() async throws {
        let secret = "zebra-quartz-55120"
        try await store.add(text(secret + String(repeating: ".", count: 9_000)), now: start)
        for index in 0..<200 { try await store.add(text("\(index)" + String(repeating: "x", count: 9_000)), now: start + 86_400 * 20) }
        #expect(try await store.prune(.days(7), of: .copies, now: start + 86_400 * 20) == 1)
        let bytes = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .reduce(into: Data()) { $0.append(try Data(contentsOf: $1)) }
        #expect(!bytes.contains(Data(secret.utf8)))
    }

    /// The history of version 1.0.0 has no column for screenshots.
    @Test func historyFromTheFirstVersionOpensAndKeepsEverything() async throws {
        let folder = temporaryDirectory()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var handle: OpaquePointer?
        sqlite3_open(folder.appending(path: "History.sqlite").path, &handle)
        let made = sqlite3_exec(handle, """
            CREATE TABLE items (
                id INTEGER PRIMARY KEY AUTOINCREMENT, fingerprint TEXT NOT NULL UNIQUE, kind TEXT NOT NULL,
                title TEXT NOT NULL, image_text TEXT, source_id TEXT, source_name TEXT, created REAL NOT NULL,
                copied REAL NOT NULL, copies INTEGER NOT NULL, pinned INTEGER NOT NULL, bytes INTEGER NOT NULL,
                width INTEGER NOT NULL, height INTEGER NOT NULL, chars INTEGER NOT NULL, rich INTEGER NOT NULL,
                files INTEGER NOT NULL, thumb BLOB);
            CREATE TABLE payloads (item_id INTEGER PRIMARY KEY REFERENCES items (id) ON DELETE CASCADE,
                text TEXT, rtf BLOB, html BLOB, image BLOB, files BLOB);
            CREATE TABLE search (item_id INTEGER PRIMARY KEY REFERENCES items (id) ON DELETE CASCADE,
                body TEXT NOT NULL, image_text TEXT NOT NULL DEFAULT '');
            INSERT INTO items VALUES (7, 'abc', 'text', 'from 1.0.0', NULL, 'x', 'Notes', 1, 2, 3, 1, 10, 0, 0, 10, 0, 0, NULL);
            INSERT INTO payloads VALUES (7, 'from 1.0.0', NULL, NULL, NULL, NULL);
            INSERT INTO search VALUES (7, 'from 1.0.0', '');
            PRAGMA user_version = 1;
            """, nil, nil, nil)
        sqlite3_close(handle)
        #expect(made == SQLITE_OK)

        // Opened twice, because the second time the column is already there.
        for _ in 1...2 {
            let store = try HistoryStore(directory: folder)
            #expect(store.recoveredFrom == nil)
            let item = try #require(try await store.page().first)
            #expect(item.title == "from 1.0.0" && item.isPinned && item.copyCount == 3 && !item.isScreenshot)
            #expect(try await store.payload(for: 7)?.text == "from 1.0.0")
            try await store.add(shot(1))
            #expect(try await store.page(filter: .screenshot).count == 1)
            await store.close()
        }
    }
}

@Suite struct ScreenshotClipboardTests {
    let board = NSPasteboard.withUniqueName()

    private func draft(_ data: Data, _ type: NSPasteboard.PasteboardType) throws -> ClipDraft {
        board.clearContents()
        board.setData(data, forType: type)
        guard case .draft(let draft) = PasteboardReader.read(board, expecting: board.changeCount) else { throw CancellationError() }
        return draft
    }

    @Test func screenshotsTakenToTheClipboardAreRecognised() throws {
        let copied = try draft(screenshotPicture("gate 14"), .png)
        #expect(copied.isScreenshot && copied.payload.kind == .image && copied.width == 640 && copied.thumbnail != nil)
        // Turning a TIFF into a PNG drops the note, so it has to be read first.
        #expect(try draft(screenshotPicture(type: "public.tiff"), .tiff).isScreenshot)
    }

    @Test func otherPicturesAreNotScreenshots() throws {
        #expect(try !draft(PasteboardTests.picture("holiday"), .png).isScreenshot)
    }
}

/// Runs the real watcher on a temporary folder.
@Suite struct ScreenshotWatcherTests {
    private struct Seen: Sendable { var draft: ClipDraft; var moment: ScreenshotMoment }
    private final class Recorder: Sendable {
        private let seen = OSAllocatedUnfairLock(initialState: [Seen]())
        private let lost = OSAllocatedUnfairLock(initialState: 0)
        func add(_ draft: ClipDraft, _ moment: ScreenshotMoment) { seen.withLock { $0.append(Seen(draft: draft, moment: moment)) } }
        func lose() { lost.withLock { $0 += 1 } }
        var all: [Seen] { seen.withLock { $0 } }
        var losses: Int { lost.withLock { $0 } }
    }

    private let folder: URL
    private let recorder = Recorder()

    init() throws {
        folder = temporaryDirectory()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func mark(_ url: URL) throws {
        let value = try PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0)
        let result = value.withUnsafeBytes { setxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", $0.baseAddress, $0.count, 0, 0) }
        #expect(result == 0)
    }

    /// Written elsewhere first and then moved in, the way macOS does it.
    @discardableResult
    private func save(_ name: String, _ data: Data = screenshotPicture(), marked: Bool = true) throws -> URL {
        let draft = folder.appending(path: ".\(name)"), final = folder.appending(path: name)
        try data.write(to: draft)
        if marked { try mark(draft) }
        try FileManager.default.moveItem(at: draft, to: final)
        return final
    }

    private func watcher() async throws -> ScreenshotWatcher {
        let recorder = recorder
        let watcher = ScreenshotWatcher(folder: folder, onScreenshot: { recorder.add($0, $1) }, onLost: { recorder.lose() })
        #expect(watcher.start())
        try await Task.sleep(for: .milliseconds(100))
        return watcher
    }

    private func settle(until count: Int = 0) async {
        for _ in 0..<100 where recorder.all.count < count { try? await Task.sleep(for: .milliseconds(50)) }
        try? await Task.sleep(for: .milliseconds(400))
    }

    @Test func newScreenshotsAreKeptInOrderAndOldOnesAreNot() async throws {
        try save("Screenshot old.png", screenshotPicture("old"))
        let watcher = try await watcher()
        let first = screenshotPicture("first"), second = screenshotPicture("second")
        try save("Screenshot 1.png", first)
        await settle(until: 1)
        try save("Screenshot 2.png", second)
        await settle(until: 2)
        #expect(recorder.all.map(\.draft.payload.image) == [first, second])
        #expect(recorder.all.allSatisfy { $0.draft.isScreenshot && $0.draft.width == 640 && $0.draft.thumbnail != nil })
        #expect(recorder.all.allSatisfy { abs($0.moment.date.timeIntervalSinceNow) < 10 })
        withExtendedLifetime(watcher) {}
    }

    @Test func twoScreensAtOnceGiveTwoScreenshots() async throws {
        let watcher = try await watcher()
        try save("Screenshot.png", screenshotPicture("left"))
        try save("Screenshot (2).png", screenshotPicture("right"))
        await settle(until: 2)
        #expect(recorder.all.count == 2)
        withExtendedLifetime(watcher) {}
    }

    @Test func onlyScreenshotsAreRead() async throws {
        let watcher = try await watcher()
        try save("holiday.png", PasteboardTests.picture("holiday"), marked: false)
        try save("notes.txt", Data("hello".utf8), marked: false)
        // Screen recordings carry the same mark.
        try save("Screen Recording.mov", Data(repeating: 1, count: 5_000))
        try save("Broken.png", Data("not a picture".utf8))
        try FileManager.default.createDirectory(at: folder.appending(path: "Folder.png"), withIntermediateDirectories: true)
        await settle()
        #expect(recorder.all.isEmpty)
        withExtendedLifetime(watcher) {}
    }

    /// The mark is added after the file, so the first look can come too early.
    @Test func aMarkThatComesLateStillCounts() async throws {
        let watcher = try await watcher()
        let file = try save("Screenshot.png", marked: false)
        try await Task.sleep(for: .milliseconds(700))
        #expect(recorder.all.isEmpty)
        try mark(file)
        await settle(until: 1)
        #expect(recorder.all.count == 1)
        withExtendedLifetime(watcher) {}
    }

    @Test func renamingEditingAndDeletingAddNothing() async throws {
        let watcher = try await watcher()
        let file = try save("Screenshot.png")
        await settle(until: 1)
        let renamed = folder.appending(path: "Receipt.png")
        try FileManager.default.moveItem(at: file, to: renamed)
        await settle()
        // Saving an edit replaces the file, and keeps the mark and the date.
        let edited = folder.appending(path: ".edit.png")
        try screenshotPicture("edited").write(to: edited)
        try mark(edited)
        _ = try FileManager.default.replaceItemAt(renamed, withItemAt: edited)
        await settle()
        try FileManager.default.removeItem(at: renamed)
        await settle()
        #expect(recorder.all.count == 1)
        withExtendedLifetime(watcher) {}
    }

    @Test func screenshotsTakenWhilePausedAreNeverPickedUpLater() async throws {
        let watcher = try await watcher()
        watcher.setPaused(true)
        try save("private.png", screenshotPicture("private"))
        // Taken while paused, but macOS only moves it into the folder afterwards.
        let late = folder.appending(path: ".late.png")
        try screenshotPicture("late").write(to: late)
        try mark(late)
        await settle()
        watcher.setPaused(false)
        try await Task.sleep(for: .milliseconds(100))
        try FileManager.default.moveItem(at: late, to: folder.appending(path: "late.png"))
        await settle()
        #expect(recorder.all.isEmpty)
        try save("public.png", screenshotPicture("public"))
        await settle(until: 1)
        #expect(recorder.all.count == 1)
    }

    /// macOS writes the file only when the small preview goes away, which can be after a pause has ended.
    @Test func theTimeInTheNameDecidesWhenItWasTaken() async throws {
        let watcher = try await watcher()
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd 'at' h.mm.ss a"
        try save("Screenshot \(format.string(from: Date() - 6)).png", screenshotPicture("taken before"))
        await settle()
        #expect(recorder.all.isEmpty)
        try await Task.sleep(for: .milliseconds(1_100))
        let now = Date()
        try save("Screenshot \(format.string(from: now)).png", screenshotPicture("taken after"))
        await settle(until: 1)
        #expect(recorder.all.map { Int($0.moment.date.timeIntervalSince1970) } == [Int(now.timeIntervalSince1970)])
        withExtendedLifetime(watcher) {}
    }

    @Test func aFolderThatGoesAwayIsReported() async throws {
        let watcher = try await watcher()
        try FileManager.default.removeItem(at: folder)
        await settle()
        #expect(recorder.losses == 1)
        withExtendedLifetime(watcher) {}
        let missing = ScreenshotWatcher(folder: folder, onScreenshot: { _, _ in }, onLost: {})
        #expect(!missing.start())
    }

    @Test func stoppingStops() async throws {
        let watcher = try await watcher()
        watcher.stop()
        try save("Screenshot.png")
        await settle()
        #expect(recorder.all.isEmpty && recorder.losses == 0)
    }
}

@Suite struct ScreenshotLogicTests {
    @Test func screenshotsAreKeptForAWeekUnlessChanged() {
        #expect(Retention.screenshotStandard.rawValue == 7)
        #expect(Retention.screenshotPresets.map(\.rawValue) == [1, 7, 15, 30, 60, 0])
        #expect(Retention.screenshotPresets.map(\.label)
            == ["After 1 day", "After 7 days", "After 15 days", "After 1 month", "After 2 months", "Never"])
    }

    @Test func aScreenshotIsNamedAfterItsFirstRealLine() {
        #expect(TextTools.heading(in: "Safari\nFile\nEdit\nBoarding pass, gate 14\nSeat 12A") == "Boarding pass, gate 14")
        #expect(TextTools.heading(in: "42%\nOK") == "42%")
        #expect(TextTools.heading(in: "काठमाडौं\nआजको मौसम कस्तो छ") == "आजको मौसम कस्तो छ")
        #expect(TextTools.heading(in: "\n \n") == nil)
        #expect(TextTools.heading(in: "R") == nil)
    }

    @Test func appInFrontIsKnownForAMomentInThePast() {
        let notes = SourceApp(id: "notes", name: "Notes"), vault = SourceApp(id: "vault", name: "Vault")
        var history = SourceHistory()
        history.activate(notes, at: start)
        history.activate(vault, at: start + 10)
        history.activate(notes, at: start + 20)
        #expect(history.apps(inFrontFrom: start + 5, to: start + 6).map(\.id) == ["notes"])
        #expect(history.apps(inFrontFrom: start + 12, to: start + 13).map(\.id) == ["vault"])
        #expect(history.apps(inFrontFrom: start + 9.8, to: start + 10.2).map(\.id) == ["notes", "vault"])
        #expect(history.apps(inFrontFrom: start + 30, to: start + 31).map(\.id) == ["notes"])
    }

    @Test func momentComesFromTheNameWhateverTheLanguage() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Kathmandu"))
        func date(_ hour: Int, _ minute: Int, _ second: Int, day: Int = 13) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
        }
        func moment(_ name: String, _ written: Date) -> ScreenshotMoment { ScreenshotMoment(name: name, written: written, calendar: calendar) }
        let taken = date(14, 56, 32)
        for name in ["Screenshot 2026-12-13 at 2.56.32\u{202F}PM.png", "Screenshot 2026-12-13 at 2.56.32 PM (2).png",
                     "Bildschirmfoto 2026-12-13 um 14.56.32.png", "Capture d\u{2019}\u{E9}cran 2026-12-13 \u{E0} 14.56.32.png",
                     "\u{938}\u{94D}\u{915}\u{94D}\u{930}\u{93F}\u{928}\u{938}\u{91F} \u{968}\u{966}\u{968}\u{96C}-\u{967}\u{968}-\u{967}\u{969} \u{967}\u{96A}.\u{96B}\u{96C}.\u{969}\u{968}.png"] {
            let found = moment(name, taken + 6.4)
            #expect(found.date == taken, "\(name)")
            #expect(found.window == taken...taken + 1, "\(name)")
        }
        // Midnight and noon are both written as 12.
        #expect(moment("Screenshot 2026-12-13 at 12.00.05 AM.png", date(0, 0, 12)).date == date(0, 0, 5))
        #expect(moment("Screenshot 2026-12-13 at 12.00.05 PM.png", date(12, 0, 12)).date == date(12, 0, 5))
        // The preview went away just after midnight.
        #expect(moment("Screenshot 2026-12-13 at 11.59.58 PM.png", date(0, 0, 4, day: 14)).date == date(23, 59, 58))
        // Without a believable time in the name, it could have been any moment since a preview may have opened.
        for name in ["Receipt.png", "Screenshot 2026-12-12 at 2.56.32 PM.png", "Shot 2026-99-99 at 99.99.99.png"] {
            #expect(moment(name, taken).date == taken, "\(name)")
            #expect(moment(name, taken).window == taken - 3_600...taken, "\(name)")
        }
    }

    @Test func screenshotsOfExcludedAppsAreNotAllowed() {
        func moment(_ date: Date) -> ScreenshotMoment { ScreenshotMoment(date: date, window: date...date) }
        let monitor = ClipboardMonitor(pasteboard: .withUniqueName(), frontmost: { nil }, onEvent: { _ in })
        monitor.setExcluded(["vault"])
        monitor.appBecameActive(SourceApp(id: "notes", name: "Notes"))
        #expect(monitor.source(of: moment(Date()))?.id == "notes")
        monitor.appBecameActive(SourceApp(id: "vault", name: "Vault"))
        #expect(monitor.source(of: moment(Date())) == nil)
        // The question is what was in front at that moment, not what is in front now.
        #expect(monitor.source(of: moment(Date() - 5)) != nil)
        monitor.appBecameActive(SourceApp(id: "notes", name: "Notes"))
        #expect(monitor.source(of: moment(Date() + 5))?.id == "notes")
        // It could have been taken while the vault was still in front.
        #expect(monitor.source(of: ScreenshotMoment(date: Date() + 5, window: Date() - 10...Date() + 5)) == nil)
        monitor.setPaused(true)
        #expect(monitor.source(of: moment(Date() + 5)) == nil)
    }

    @Test func aScreenshotThatCouldBeFromAPauseIsNotAllowed() {
        let monitor = ClipboardMonitor(pasteboard: .withUniqueName(), frontmost: { nil }, onEvent: { _ in })
        monitor.appBecameActive(SourceApp(id: "notes", name: "Notes"))
        let undated = { ScreenshotMoment(name: "Receipt.png", written: Date()) }
        #expect(monitor.source(of: undated()) != nil)
        monitor.setPaused(false)
        #expect(monitor.source(of: undated()) != nil, "Resuming without a pause changes nothing")
        monitor.setPaused(true)
        monitor.setPaused(false)
        #expect(monitor.source(of: undated()) == nil)
        #expect(monitor.source(of: ScreenshotMoment(date: Date() + 1, window: Date() + 1...Date() + 2)) != nil)
    }

    /// The preview can stay open for a long time before the file is written.
    @Test func excludedAppsAreRememberedAsLongAsAPreviewCanStayOpen() async throws {
        let monitor = ClipboardMonitor(pasteboard: .withUniqueName(), interval: 0.02, frontmost: { nil }, onEvent: { _ in })
        monitor.setExcluded(["vault"])
        let taken = Date() - 3_500
        monitor.appBecameActive(SourceApp(id: "vault", name: "Vault"), at: taken - 60)
        monitor.appBecameActive(SourceApp(id: "notes", name: "Notes"), at: taken + 60)
        monitor.start()
        // Long enough for several checks, which is when old entries are forgotten.
        try await Task.sleep(for: .milliseconds(300))
        #expect(monitor.source(of: ScreenshotMoment(date: taken, window: taken...taken + 1)) == nil)
        #expect(monitor.source(of: ScreenshotMoment(date: taken + 120, window: taken + 120...taken + 121))?.id == "notes")
    }
}
