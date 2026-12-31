import AppKit
import Testing
@testable import CopyAtticCore

/// Uses a private clipboard, never the real one.
@Suite struct PasteboardTests {
    let board = NSPasteboard.withUniqueName()

    private func read() -> ReadOutcome { PasteboardReader.read(board, expecting: board.changeCount) }

    private func draft() throws -> ClipDraft {
        guard case .draft(let draft) = read() else {
            Issue.record("expected something readable, got \(read())")
            throw CancellationError()
        }
        return draft
    }

    private func skipped() -> SkipReason? {
        if case .skipped(let reason) = read() { reason } else { nil }
    }

    private func set(_ string: String, extra: [String: Data] = [:]) {
        board.clearContents()
        board.setString(string, forType: .string)
        for (type, data) in extra { board.setData(data, forType: .init(type)) }
    }

    static func picture(_ words: String = "", width: Int = 640, height: Int = 200, type: NSBitmapImageRep.FileType = .png) -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        (words as NSString).draw(at: NSPoint(x: 30, y: 70), withAttributes: [.font: NSFont.systemFont(ofSize: 48), .foregroundColor: NSColor.black])
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: type, properties: [:])!
    }

    @Test func readsPlainText() throws {
        set("hello there")
        #expect(try draft().payload == ClipPayload(kind: .text, text: "hello there"))
    }

    @Test(arguments: ["https://example.com/a?b=c#d", "http://localhost:3000/x", "www.apple.com", "  https://apple.com\n"])
    func recognisesLinks(address: String) throws {
        set(address)
        #expect(try draft().payload.kind == .link)
        #expect(try draft().payload.text == address)
    }

    @Test(arguments: ["see https://example.com now", "example", "file:///etc/hosts", "javascript:alert(1)", "http://"])
    func leavesOtherTextAlone(string: String) throws {
        set(string)
        #expect(try draft().payload.kind == .text)
    }

    @Test func keepsStyles() throws {
        set("bold", extra: ["public.rtf": Data("{\\rtf1 bold}".utf8), "public.html": Data("<b>bold</b>".utf8)])
        let payload = try draft().payload
        #expect(payload.rtf != nil && payload.html != nil)
        let target = NSPasteboard.withUniqueName()
        try PasteboardWriter.write([payload], to: target)
        #expect(target.data(forType: .rtf) == payload.rtf && target.data(forType: .html) == payload.html)
        try PasteboardWriter.write([payload], plainTextOnly: true, to: target)
        #expect(target.string(forType: .string) == "bold")
        #expect(target.data(forType: .rtf) == nil && target.data(forType: .html) == nil)
    }

    @Test(arguments: Array(PasteboardReader.privateTypes)) func skipsAnythingMarkedPrivate(type: String) {
        set("hunter2", extra: [type: Data()])
        #expect(skipped() == .markedPrivate)
    }

    @Test func skipsItsOwnCopies() throws {
        for payload in [ClipPayload(kind: .text, text: "mine"), ClipPayload(kind: .image, image: Self.picture())] {
            try PasteboardWriter.write([payload], to: board)
            #expect(skipped() == .ownCopy)
        }
    }

    @Test func skipsBlankAndEmpty() {
        set("  \n\t ")
        #expect(skipped() == .blank)
        board.clearContents()
        if case .empty = read() {} else { Issue.record("expected empty") }
    }

    @Test func skipsAnythingOverTheLimit() {
        set(String(repeating: "x", count: PasteboardReader.sizeLimit + 1))
        #expect(skipped() == .tooLarge)
    }

    /// A real black-and-white PNG of 20,000 by 10,000 pixels that takes up only a few kilobytes.
    static func pixelBomb() throws -> Data {
        func bytes(_ value: UInt32) -> Data { withUnsafeBytes(of: value.bigEndian) { Data($0) } }
        func chunk(_ name: String, _ body: Data) -> Data {
            let content = Data(name.utf8) + body
            var crc: UInt32 = 0xFFFF_FFFF
            for byte in content {
                crc ^= UInt32(byte)
                for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1 }
            }
            return bytes(UInt32(body.count)) + content + bytes(~crc)
        }
        let rawCount = 10_000 * (1 + 20_000 / 8)
        let packed = try (Data(count: rawCount) as NSData).compressed(using: .zlib) as Data
        // The checksum of nothing but zeros.
        let checksum = UInt32(rawCount % 65_521) << 16 | 1
        return Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
            + chunk("IHDR", bytes(20_000) + bytes(10_000) + Data([1, 0, 0, 0, 0]))
            + chunk("IDAT", Data([0x78, 0x9C]) + packed + bytes(checksum)) + chunk("IEND", Data())
    }

    @Test func refusesImagesThatUnpackIntoTooManyPixels() throws {
        let bomb = try Self.pixelBomb()
        #expect(bomb.count < 100_000)
        let size = try #require(ImageTools.size(of: bomb))
        #expect(size.width == 20_000 && size.height == 10_000)
        board.clearContents()
        board.setData(bomb, forType: .png)
        #expect(skipped() == .tooLarge)
        #expect(ImageTools.png(from: bomb) == nil)
        #expect(ImageTools.downsample(bomb, maxPixels: 100) == nil)
    }

    @Test func aCopyReplacedMidReadIsNeverKept() {
        set("harmless")
        let count = board.changeCount
        let outcome = PasteboardReader.read(board, expecting: count) {
            set("hunter2", extra: ["org.nspasteboard.ConcealedType": Data()])
        }
        if case .changed = outcome {} else { Issue.record("kept something: \(outcome)") }
        if case .changed = PasteboardReader.read(board, expecting: count) {} else { Issue.record("read a newer copy") }
        #expect(skipped() == .markedPrivate)
    }

    @Test func readsLargeTextQuickly() async throws {
        let big = String(repeating: "All work and no play. ", count: 480_000)
        set(big)
        let begin = ContinuousClock.now
        let store = try HistoryStore(directory: temporaryDirectory())
        let item = try await store.add(try draft())
        print("PERF 10 MB text read and saved in \(ContinuousClock.now - begin)")
        #expect(item.title.count <= 600)
        #expect(try await store.payload(for: item.id)?.text == big)
        #expect(ContinuousClock.now - begin < .seconds(5))
    }

    @Test func imagesRoundTripAndShrinkForTheList() throws {
        board.clearContents()
        board.setData(Self.picture(width: 2_000, height: 1_000, type: .tiff), forType: .tiff)
        let draft = try draft()
        #expect(draft.payload.kind == .image)
        #expect(draft.width == 2_000 && draft.height == 1_000)
        #expect(ImageTools.typeIdentifier(of: try #require(draft.payload.image)) == "public.png")
        #expect(ImageTools.size(of: try #require(draft.thumbnail))?.width == 360)
        let target = NSPasteboard.withUniqueName()
        try PasteboardWriter.write([draft.payload], to: target)
        #expect(NSImage(pasteboard: target) != nil)
        #expect(target.data(forType: .png) == draft.payload.image)
    }

    @Test func pictureBeatsItsAddressButTextBeatsItsPicture() throws {
        set("https://example.com/cat.png", extra: ["public.png": Self.picture()])
        #expect(try draft().payload.kind == .image)
        set("Total\t42", extra: ["public.png": Self.picture()])
        #expect(try draft().payload.kind == .text)
    }

    /// Opening a file the app has no access to makes macOS ask the user about their Desktop or Documents, and the
    /// clipboard would wait for the answer.
    @Test func filesAreSavedWithoutOpeningThem() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let open = folder.appending(path: "open.txt"), locked = folder.appending(path: "locked.txt")
        for url in [open, locked] { try Data("x".utf8).write(to: url) }
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
        let source = NSPasteboard.withUniqueName()
        defer { source.releaseGlobally() }
        source.clearContents()
        source.writeObjects([open as NSURL, locked as NSURL])

        guard case .draft(let draft) = PasteboardReader.read(source, expecting: source.changeCount) else { Issue.record("not read"); return }
        #expect(draft.payload.files.map(\.name) == ["open.txt", "locked.txt"])
        #expect(draft.payload.files.allSatisfy { $0.bookmark == nil })
        // Later, only the file the app may read gets a bookmark.
        #expect(draft.payload.files.map { $0.bookmarked().bookmark != nil } == [true, false])
    }

    @Test func filesRoundTripAndMissingOnesAreReported() throws {
        let folder = temporaryDirectory()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let urls = ["report.pdf", "Größe ñ.txt"].map { folder.appending(path: $0) }
        for url in urls { try Data("x".utf8).write(to: url) }
        board.clearContents()
        board.writeObjects(urls.map { $0 as NSURL })
        let payload = try draft().payload
        #expect(payload.files.map(\.name) == ["report.pdf", "Größe ñ.txt"])
        #expect(TextTools.title(for: payload) == "report.pdf and 1 more")

        let target = NSPasteboard.withUniqueName()
        try PasteboardWriter.write([payload], to: target)
        let pasted = target.readObjects(forClasses: [NSURL.self], options: nil) as? [URL]
        #expect(pasted?.map(\.lastPathComponent) == ["report.pdf", "Größe ñ.txt"])

        try FileManager.default.removeItem(at: urls[0])
        target.clearContents()
        target.setString("still here", forType: .string)
        #expect(throws: WriteError.missingFiles(["report.pdf"])) { try PasteboardWriter.write([payload], to: target) }
        #expect(target.string(forType: .string) == "still here")
    }

    @Test func severalItemsKeepTheOrderTheyWerePicked() throws {
        let target = NSPasteboard.withUniqueName()
        let parts = ["third", "first", "second"].map { ClipPayload(kind: .text, text: $0) }
        try PasteboardWriter.write(parts, to: target)
        #expect(target.string(forType: .string) == "third\nfirst\nsecond")
        #expect(throws: WriteError.cannotCombine) {
            try PasteboardWriter.write([parts[0], ClipPayload(kind: .image, image: Self.picture())], to: target)
        }
        #expect(throws: WriteError.nothingToCopy) { try PasteboardWriter.write([], to: target) }
    }

    @Test func readsWordsInsideAnImage() {
        #expect(ImageTools.recognizeText(in: Self.picture("Invoice 2041")).contains("Invoice 2041"))
        #expect(ImageTools.recognizeText(in: Data([1, 2, 3])) == "")
    }
}
