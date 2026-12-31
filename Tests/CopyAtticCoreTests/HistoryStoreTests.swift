import Foundation
import Testing
@testable import CopyAtticCore

func temporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "CopyAtticTests-\(UUID().uuidString)")
}

func text(_ string: String, from app: String? = nil) -> ClipDraft {
    ClipDraft(payload: ClipPayload(kind: .text, text: string), sourceName: app)
}

let start = Date(timeIntervalSince1970: 1_800_000_000)

@Suite struct HistoryStoreTests {
    let store: HistoryStore
    let directory: URL

    init() throws {
        directory = temporaryDirectory()
        store = try HistoryStore(directory: directory)
    }

    @Test func newestComesFirst() async throws {
        for (index, word) in ["one", "two", "three"].enumerated() {
            try await store.add(text(word), now: start + Double(index))
        }
        #expect(try await store.page().map(\.title) == ["three", "two", "one"])
    }

    @Test func sameInstantStillPutsTheLaterCopyFirst() async throws {
        try await store.add(text("first"), now: start)
        try await store.add(text("second"), now: start)
        #expect(try await store.page().map(\.title) == ["second", "first"])
    }

    @Test func copyingAgainMovesToTopWithoutDuplicate() async throws {
        try await store.add(text("one"), now: start)
        try await store.add(text("two"), now: start + 1)
        let again = try await store.add(text("one"), now: start + 2)
        #expect(again.copyCount == 2)
        #expect(try await store.page().map(\.title) == ["one", "two"])
    }

    @Test func touchMovesToTop() async throws {
        let first = try await store.add(text("one"), now: start)
        try await store.add(text("two"), now: start + 1)
        try await store.touch(first.id, now: start + 2)
        #expect(try await store.page().map(\.title) == ["one", "two"])
    }

    @Test(arguments: [1, 7, 30, 90, 45]) func pruneRemovesOnlyOldUnpinnedItems(days: Int) async throws {
        let now = start + 200 * 86_400
        let old = now - Double(days) * 86_400 - 60
        let pinned = try await store.add(text("old pinned"), now: old)
        try await store.setPinned(pinned.id, true)
        try await store.add(text("old"), now: old)
        try await store.add(text("still fresh"), now: now - Double(days) * 86_400 + 60)
        #expect(try await store.prune(.days(days), of: .copies, now: now) == 1)
        #expect(try await store.page().map(\.title) == ["still fresh", "old pinned"])
    }

    @Test func neverKeepsEverything() async throws {
        try await store.add(text("ancient"), now: Date(timeIntervalSince1970: 0))
        #expect(try await store.prune(.never, of: .copies, now: start) == 0)
        #expect(try await store.stats().itemCount == 1)
    }

    @Test func deleteAllCanKeepPinned() async throws {
        let keep = try await store.add(text("keep"))
        try await store.setPinned(keep.id, true)
        try await store.add(text("go"))
        try await store.deleteAll(keepPinned: true)
        #expect(try await store.page().map(\.title) == ["keep"])
        try await store.deleteAll(keepPinned: false)
        #expect(try await store.page().isEmpty)
    }

    @Test func deletedTextIsGoneFromDisk() async throws {
        let secret = "zebra-quartz-81723"
        let item = try await store.add(text(secret))
        try await store.add(text("something else"))
        #expect(try bytesOnDisk().contains(Data(secret.utf8)))
        _ = try await store.delete(item.id)
        #expect(try !bytesOnDisk().contains(Data(secret.utf8)))
        try await store.add(text(secret))
        try await store.deleteAll(keepPinned: false)
        #expect(try !bytesOnDisk().contains(Data(secret.utf8)))
    }

    private func bytesOnDisk() throws -> Data {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .reduce(into: Data()) { $0.append(try Data(contentsOf: $1)) }
    }

    @Test func undoBringsBackExactlyWhatWasDeleted() async throws {
        try await store.add(text("below"), now: start)
        let item = try await store.add(text("middle"), now: start + 1)
        try await store.setPinned(item.id, true)
        try await store.add(text("above"), now: start + 2)
        let before = try await store.page()
        let deleted = try #require(try await store.delete(item.id))
        #expect(try await store.page().count == 2)
        try await store.restore(deleted)
        #expect(try await store.page() == before)
        try await store.restore(deleted)
        #expect(try await store.page().count == 3)
    }

    @Test func searchIgnoresCaseAccentsAndWordOrder() async throws {
        try await store.add(text("Meet at Café Müller on Friday"))
        try await store.add(text("काठमाडौं मा भेटौं"))
        try await store.add(text("100% done_now", from: "Notes"))
        #expect(try await store.page(query: "muller CAFE").count == 1)
        #expect(try await store.page(query: "काठमाडौं").count == 1)
        #expect(try await store.page(query: "100%").count == 1)
        #expect(try await store.page(query: "notes").count == 1)
        #expect(try await store.page(query: "cafe monday").isEmpty)
        #expect(try await store.page(query: "'; DROP TABLE items; --").isEmpty)
        #expect(try await store.stats().itemCount == 3)
    }

    @Test func textInsideImagesIsSearchable() async throws {
        let image = try await store.add(ClipDraft(payload: ClipPayload(kind: .image, image: Data([1, 2, 3]))))
        #expect(try await store.page(query: "invoice").isEmpty)
        try await store.setImageText("INVOICE 2041", for: image.id)
        #expect(try await store.page(query: "invoice").map(\.id) == [image.id])
    }

    @Test func filtersShowOneKind() async throws {
        try await store.add(text("plain"))
        try await store.add(ClipDraft(payload: ClipPayload(kind: .link, text: "https://example.com")))
        let file = try await store.add(ClipDraft(payload: ClipPayload(kind: .file, files: [FileReference(path: "/tmp/a.pdf")])))
        try await store.setPinned(file.id, true)
        #expect(try await store.page(filter: .link).map(\.title) == ["https://example.com"])
        #expect(try await store.page(filter: .file).map(\.title) == ["a.pdf"])
        #expect(try await store.page(filter: .pinned).map(\.title) == ["a.pdf"])
        #expect(try await store.page(filter: .text).map(\.title) == ["plain"])
    }

    @Test func fileBookmarksAreAddedLaterAndKept() async throws {
        let copy = ClipDraft(payload: ClipPayload(kind: .file, files: [FileReference(path: "/tmp/a.pdf")]))
        let item = try await store.add(copy)
        let found = [FileReference(path: "/tmp/a.pdf", bookmark: Data([1, 2]))]
        try await store.setFiles(found, for: item.id)
        #expect(try await store.payload(for: item.id)?.files == found)
        // Copying the same file again, this time without access to it, must not lose the way to it.
        try await store.add(copy)
        #expect(try await store.payload(for: item.id)?.files == found)
        // An item deleted in the meantime stays deleted.
        _ = try await store.delete(item.id)
        try await store.setFiles(found, for: item.id)
        #expect(try await store.payload(for: item.id) == nil)
    }

    @Test func historySurvivesReopening() async throws {
        let payload = ClipPayload(kind: .text, text: "kept", rtf: Data("rtf".utf8), html: Data("<b>kept</b>".utf8))
        let item = try await store.add(ClipDraft(payload: payload))
        await store.close()
        let reopened = try HistoryStore(directory: directory)
        #expect(reopened.recoveredFrom == nil)
        #expect(try await reopened.payload(for: item.id) == payload)
    }

    @Test func damagedFileIsMovedAsideNotLost() async throws {
        let folder = temporaryDirectory()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let garbage = Data(repeating: 0x5A, count: 8_192)
        try garbage.write(to: folder.appending(path: "History.sqlite"))
        let fresh = try HistoryStore(directory: folder)
        let saved = try #require(fresh.recoveredFrom)
        #expect(try Data(contentsOf: saved) == garbage)
        try await fresh.add(text("works again"))
        #expect(try await fresh.page().count == 1)
    }

    @Test func damagedFilesAreCoveredByEveryDelete() async throws {
        func damaged() throws -> (HistoryStore, URL) {
            let folder = temporaryDirectory()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(repeating: 0x5A, count: 8_192).write(to: folder.appending(path: "History.sqlite"))
            let store = try HistoryStore(directory: folder)
            return (store, try #require(store.recoveredFrom))
        }
        let (first, firstFile) = try damaged()
        let mode = try FileManager.default.attributesOfItem(atPath: firstFile.path)[.posixPermissions] as? NSNumber
        #expect(mode?.intValue == 0o600)
        try await first.deleteAll(keepPinned: true)
        #expect(!FileManager.default.fileExists(atPath: firstFile.path))

        let (second, secondFile) = try damaged()
        #expect(try await second.stats().bytesOnDisk > 8_192)
        try await second.prune(.days(30), of: .copies, now: Date() + 29 * 86_400)
        #expect(FileManager.default.fileExists(atPath: secondFile.path))
        try await second.prune(.days(30), of: .copies, now: Date() + 31 * 86_400)
        #expect(!FileManager.default.fileExists(atPath: secondFile.path))
    }

    @Test func expiredCountMatchesWhatPruneRemoves() async throws {
        for day in 0..<10 { try await store.add(text("day \(day)"), now: start - Double(day) * 86_400 - 1) }
        let expected = try await store.countExpired(.days(7), of: .copies, now: start)
        #expect(expected == 3)
        #expect(try await store.prune(.days(7), of: .copies, now: start) == expected)
        #expect(try await store.countExpired(.never, of: .copies, now: start) == 0)
    }

    @Test func unreadImagesAreFoundAgain() async throws {
        let image = try await store.add(ClipDraft(payload: ClipPayload(kind: .image, image: Data([9]))))
        #expect(try await store.imagesWithoutText() == [image.id])
        try await store.setImageText("", for: image.id)
        #expect(try await store.imagesWithoutText().isEmpty)
    }

    @Test func onlyTheOwnerCanReadTheFiles() async throws {
        _ = try await store.add(text("private"))
        for name in ["History.sqlite", "History.sqlite-wal", "History.sqlite-shm"] {
            let attributes = try FileManager.default.attributesOfItem(atPath: directory.appending(path: name).path)
            #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600, "\(name)")
        }
    }

    @Test func backupsLeaveTheHistoryOut() throws {
        #expect(try URL(filePath: directory.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func tenThousandItemsStayFast() async throws {
        for index in 0..<10_000 {
            try await store.add(text("Note \(index) " + String(repeating: "lorem ipsum dolor ", count: 20)), now: start + Double(index))
        }
        func time(_ query: String) async throws -> (Duration, Int) {
            let begin = ContinuousClock.now
            let count = try await store.page(query: query).count
            return (ContinuousClock.now - begin, count)
        }
        let (firstPage, pageCount) = try await time("")
        let (rareWord, rareCount) = try await time("note 42 dolor")
        let (missing, missingCount) = try await time("notfoundanywhere")
        #expect(pageCount == 100)
        #expect(rareCount > 0)
        #expect(missingCount == 0)
        print("PERF 10k items: first page \(firstPage), search \(rareWord), search with no match \(missing)")
        #expect(firstPage < .milliseconds(100))
        #expect(rareWord < .milliseconds(100))
        #expect(missing < .milliseconds(100))
    }
}
