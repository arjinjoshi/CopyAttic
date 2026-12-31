import CryptoKit
import Foundation

public enum ClipKind: String, Codable, CaseIterable, Sendable {
    case text, link, image, file
}

/// A copied file. The bookmark lets the sandboxed app find the file again after a restart.
public struct FileReference: Codable, Equatable, Sendable {
    public var path: String
    public var bookmark: Data?

    public init(path: String, bookmark: Data? = nil) {
        self.path = path
        self.bookmark = bookmark
    }

    public var name: String { (path as NSString).lastPathComponent }

    /// Adds a bookmark if the app was given access to the file, which is normally the case. Trying without access
    /// would make macOS ask the user about the folder the file is in, so `access` is checked first. That never asks.
    public func bookmarked() -> FileReference {
        guard access(path, R_OK) == 0 else { return self }
        let options: URL.BookmarkCreationOptions = [.withSecurityScope, .securityScopeAllowOnlyReadAccess]
        return FileReference(path: path, bookmark: (try? URL(filePath: path).bookmarkData(options: options)) ?? bookmark)
    }
}

/// The full contents of one copy, loaded only when it is needed.
public struct ClipPayload: Equatable, Sendable {
    public var kind: ClipKind
    public var text: String?
    public var rtf: Data?
    public var html: Data?
    public var image: Data?
    public var files: [FileReference]

    public init(kind: ClipKind, text: String? = nil, rtf: Data? = nil, html: Data? = nil,
                image: Data? = nil, files: [FileReference] = []) {
        self.kind = kind
        self.text = text
        self.rtf = rtf
        self.html = html
        self.image = image
        self.files = files
    }

    public var byteCount: Int {
        (text?.utf8.count ?? 0) + (rtf?.count ?? 0) + (html?.count ?? 0) + (image?.count ?? 0)
    }

    /// Two copies with the same fingerprint are the same item, whatever app they came from.
    var fingerprint: String {
        var hash = SHA256()
        switch kind {
        case .text, .link:
            hash.update(data: Data("t".utf8))
            hash.update(data: Data((text ?? "").utf8))
        case .image:
            hash.update(data: Data("i".utf8))
            hash.update(data: image ?? Data())
        case .file:
            hash.update(data: Data("f".utf8))
            hash.update(data: Data(files.map(\.path).joined(separator: "\n").utf8))
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// A copy that has been read from the clipboard but not saved yet.
public struct ClipDraft: Sendable {
    public var payload: ClipPayload
    public var thumbnail: Data?
    public var width: Int
    public var height: Int
    public var sourceID: String?
    public var sourceName: String?
    public var isScreenshot: Bool

    public init(payload: ClipPayload, thumbnail: Data? = nil, width: Int = 0, height: Int = 0,
                sourceID: String? = nil, sourceName: String? = nil, isScreenshot: Bool = false) {
        self.payload = payload
        self.thumbnail = thumbnail
        self.width = width
        self.height = height
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.isScreenshot = isScreenshot
    }
}

/// One row of the history. Light enough to keep hundreds in memory.
public struct ClipItem: Identifiable, Equatable, Sendable {
    public let id: Int64
    public var kind: ClipKind
    /// The first few lines, never the whole of a long text.
    public var title: String
    public var imageText: String?
    public var thumbnail: Data?
    public var sourceID: String?
    public var sourceName: String?
    public var createdAt: Date
    public var copiedAt: Date
    public var copyCount: Int
    public var isPinned: Bool
    public var byteCount: Int
    public var width: Int
    public var height: Int
    public var characterCount: Int
    public var isRich: Bool
    public var fileCount: Int
    public var isScreenshot: Bool
}

/// The tabs, in the order they are shown.
public enum ClipFilter: String, CaseIterable, Sendable {
    /// Everything except screenshots, which have a tab of their own.
    case all
    case screenshot, text, link, image, file, pinned
}

/// The two parts of the history. Each has its own limit for how long things are kept.
public enum ClipShelf: Sendable { case copies, screenshots }

/// Everything needed to undo a delete.
public struct DeletedClip: Sendable {
    let item: ClipItem
    let payload: ClipPayload
}

public struct HistoryStats: Equatable, Sendable {
    public var itemCount = 0
    public var pinnedCount = 0
    /// Counted in `itemCount` too.
    public var screenshotCount = 0
    public var pinnedScreenshotCount = 0
    public var bytesOnDisk: Int64 = 0

    public init() {}
}
