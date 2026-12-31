import AppKit
import CopyAtticCore

/// The folder where macOS saves screenshots, and the user's permission to look in it.
@MainActor
enum ScreenshotFolder {
    /// The Desktop, unless another folder was chosen in the Screenshot app (⇧⌘5 › Options).
    static var expected: URL {
        #if DEMO
        if let folder = Demo.screenshotFolder { return folder }
        #endif
        // The usual home folder calls answer with the app's own container.
        let home = getpwuid(getuid()).flatMap { String(validatingCString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        let domain = "com.apple.screencapture" as CFString
        CFPreferencesAppSynchronize(domain)
        guard let path = CFPreferencesCopyAppValue("location" as CFString, domain) as? String, !path.isEmpty else {
            return URL(filePath: home).appending(path: "Desktop")
        }
        return URL(filePath: path.hasPrefix("~") ? home + path.dropFirst() : path)
    }

    static func name(of folder: URL) -> String { FileManager.default.displayName(atPath: folder.path) }

    static func isSame(_ one: URL, _ other: URL) -> Bool {
        // Settles nearly every case without touching the disk, which could be asleep or far away.
        if one.path == other.path { return true }
        if one.resolvingSymlinksInPath().path == other.resolvingSymlinksInPath().path { return true }
        var first = stat(), second = stat()
        return stat(one.path, &first) == 0 && stat(other.path, &second) == 0
            && first.st_dev == second.st_dev && first.st_ino == second.st_ino
    }

    /// Lets the user hand over the folder. That gives CopyAttic this one folder, to read only, and nothing else.
    static func ask() -> Data? {
        let expected = expected
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.directoryURL = expected
        picker.prompt = "Allow"
        picker.message = "Your Mac saves screenshots in \u{201C}\(name(of: expected))\u{201D}. Click Allow to let CopyAttic read new ones from there."
        let check = RightFolderCheck(expected: expected)
        picker.delegate = check
        NSApp.activate()
        guard withExtendedLifetime(check, { picker.runModal() }) == .OK, let folder = picker.url else { return nil }
        return bookmark(for: folder)
    }

    /// The folder, ready to be read, if the permission for it still holds. Whoever asks has to stop the access again.
    static func open(_ bookmark: Data) -> (folder: URL, renewed: Data?)? {
        var isStale = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI], bookmarkDataIsStale: &isStale),
              folder.startAccessingSecurityScopedResource() else { return nil }
        return (folder, isStale ? self.bookmark(for: folder) : nil)
    }

    private static func bookmark(for folder: URL) -> Data? {
        try? folder.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
    }

    /// Any other folder would never get a screenshot, and nobody would be told why.
    private final class RightFolderCheck: NSObject, NSOpenSavePanelDelegate {
        let expected: URL
        init(expected: URL) { self.expected = expected }

        func panel(_ sender: Any, validate url: URL) throws {
            guard !ScreenshotFolder.isSame(url, expected) else { return }
            throw NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError + 1, userInfo: [
                NSLocalizedDescriptionKey: "Screenshots aren\u{2019}t saved in \u{201C}\(ScreenshotFolder.name(of: url))\u{201D}.",
                NSLocalizedRecoverySuggestionErrorKey: "Your Mac puts them in \u{201C}\(ScreenshotFolder.name(of: expected))\u{201D}. Choose that folder, or change where they go first: press \u{21E7}\u{2318}5 and open Options.",
            ])
        }
    }
}
