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
        if payloads.allSatisfy({ $0.kind == .file }) {
            let urls = try locate(payloads.flatMap(\.files))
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

    private static func locate(_ files: [FileReference]) throws -> [URL] {
        var found: [URL] = []
        var missing: [String] = []
        for file in files {
            if let url = locate(file) { found.append(url) } else { missing.append(file.name) }
        }
        guard missing.isEmpty else { throw WriteError.missingFiles(missing) }
        return found
    }

    /// Follows the file if it was renamed or moved. A file in the Trash counts as gone.
    public static func locate(_ file: FileReference) -> URL? {
        var candidates: [URL] = []
        if let bookmark = file.bookmark {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI], bookmarkDataIsStale: &stale) {
                _ = url.startAccessingSecurityScopedResource()
                candidates.append(url)
            }
        }
        candidates.append(URL(filePath: file.path))
        return candidates.first { !$0.pathComponents.contains(".Trash") && FileManager.default.fileExists(atPath: $0.path) }
    }
}
