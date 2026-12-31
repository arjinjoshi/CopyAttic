import AppKit

public enum WriteError: LocalizedError, Equatable {
    case missingFiles([String])
    case cannotCombine
    case nothingToCopy

    public var errorDescription: String? {
        switch self {
        case .missingFiles(let names) where names.count == 1: "\u{201C}\(names[0])\u{201D} has been moved or deleted."
        case .missingFiles(let names): "\(names.count) of these files have been moved or deleted."
        case .cannotCombine: "Text, images and files can\u{2019}t be combined. Paste them one by one instead."
        case .nothingToCopy: "There is nothing to copy."
        }
    }
}

public enum PasteboardWriter {
    /// Puts one item, or several of the same sort in the order given, on the clipboard.
    /// The clipboard is left untouched when this throws.
    public static func write(_ payloads: [ClipPayload], plainTextOnly: Bool = false, to pasteboard: NSPasteboard) throws {
        guard let first = payloads.first else { throw WriteError.nothingToCopy }
        var objects: [NSPasteboardWriting] = []
        // Access has to last until the clipboard has the files, or the app being pasted into can't open them.
        var opened: [OpenedFile] = []
        defer { opened.forEach { $0.close() } }
        if payloads.allSatisfy({ $0.kind == .file }) {
            opened = try open(payloads.flatMap(\.files))
            let urls = opened.map(\.url)
            objects = plainTextOnly ? [textItem(urls.map(\.path).joined(separator: "\n"))] : urls.map { $0 as NSURL }
        } else if payloads.allSatisfy({ $0.kind == .image }) {
            objects = payloads.compactMap { $0.image.flatMap(imageItem) }
        } else if payloads.allSatisfy({ $0.kind == .text || $0.kind == .link }) {
            let item = textItem(payloads.compactMap(\.text).joined(separator: "\n"))
            if payloads.count == 1, !plainTextOnly {
                if let rtf = first.rtf { item.setData(rtf, forType: .rtf) }
                if let html = first.html { item.setData(html, forType: .html) }
            }
            objects = [item]
        } else {
            throw WriteError.cannotCombine
        }
        guard !objects.isEmpty else { throw WriteError.nothingToCopy }
        pasteboard.clearContents()
        pasteboard.writeObjects(objects)
        pasteboard.addTypes([.copyAtticOwn], owner: nil)
        pasteboard.setData(Data(), forType: .copyAtticOwn)
    }

    private static func textItem(_ string: String) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(string, forType: .string)
        return item
    }

    private static func imageItem(_ data: Data) -> NSPasteboardItem? {
        guard let type = ImageTools.typeIdentifier(of: data) else { return nil }
        let item = NSPasteboardItem()
        item.setData(data, forType: NSPasteboard.PasteboardType(type))
        // Every app can read PNG, but not every app can read HEIC or GIF.
        if type != NSPasteboard.PasteboardType.png.rawValue, let png = ImageTools.png(from: data) {
            item.setData(png, forType: .png)
        }
        return item
    }

    /// A file this app may read until `close` is called. macOS only hands out a limited number of these.
    private struct OpenedFile {
        let url: URL
        let hasAccess: Bool
        func close() { if hasAccess { url.stopAccessingSecurityScopedResource() } }
    }

    private static func open(_ files: [FileReference]) throws -> [OpenedFile] {
        var found: [OpenedFile] = []
        var missing: [String] = []
        for file in files {
            if let opened = open(file) { found.append(opened) } else { missing.append(file.name) }
        }
        guard missing.isEmpty else {
            found.forEach { $0.close() }
            throw WriteError.missingFiles(missing)
        }
        return found
    }

    /// Follows the file if it was renamed or moved. A file in the Trash counts as gone.
    private static func open(_ file: FileReference) -> OpenedFile? {
        var candidates: [OpenedFile] = []
        if let bookmark = file.bookmark {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI], bookmarkDataIsStale: &stale) {
                candidates.append(OpenedFile(url: url, hasAccess: url.startAccessingSecurityScopedResource()))
            }
        }
        candidates.append(OpenedFile(url: URL(filePath: file.path), hasAccess: false))
        let found = candidates.first { !$0.url.pathComponents.contains(".Trash") && FileManager.default.fileExists(atPath: $0.url.path) }
        candidates.filter { $0.url != found?.url }.forEach { $0.close() }
        return found
    }

    /// Runs `work` with the file where it is now, or with nil if it is gone.
    public static func withFile<Result>(_ file: FileReference, _ work: (URL?) -> Result) -> Result {
        let opened = open(file)
        defer { opened?.close() }
        return work(opened?.url)
    }
}
