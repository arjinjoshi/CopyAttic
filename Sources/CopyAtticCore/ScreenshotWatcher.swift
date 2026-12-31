import Foundation
import ImageIO
import os
import UniformTypeIdentifiers

/// When a screenshot was taken. macOS shows a small preview first and only writes the file when that goes away, seconds
/// or even minutes later. The exact time is in the name it gives the file.
public struct ScreenshotMoment: Equatable, Sendable {
    /// How long the preview can stay open, and so how far back anything about the moment has to be remembered.
    static let longestWait = 3_600.0

    public let date: Date
    /// The screenshot was taken somewhere in here.
    let window: ClosedRange<Date>

    init(date: Date, window: ClosedRange<Date>) {
        self.date = date
        self.window = window
    }

    init(name: String, written: Date, calendar: Calendar = .current) {
        if let date = Self.date(in: name, before: written, calendar) {
            self.init(date: date, window: date...date + 1)
        } else {
            // Dates can be switched off in these names. Then it could have been any moment since the preview may have
            // opened, and it is only kept if nothing in all that time speaks against it.
            self.init(date: written, window: written - Self.longestWait...written)
        }
    }

    /// The digits are in the same order in every language. "AM" and "PM" are not the same everywhere, so of the two
    /// possible hours the later one that still fits is taken.
    private static func date(in name: String, before written: Date, _ calendar: Calendar) -> Date? {
        guard let match = name.firstMatch(of: /(\d{4})-(\d{2})-(\d{2})\D+(\d{1,2})\.(\d{2})\.(\d{2})/) else { return nil }
        // Digits come in many scripts, ०१२ as well as 012, and `Int` only reads the last.
        let numbers = [match.1, match.2, match.3, match.4, match.5, match.6].map { $0.reduce(0) { $0 * 10 + ($1.wholeNumberValue ?? 0) } }
        return [numbers[3] % 12, numbers[3] % 12 + 12].compactMap { hour in
            var parts = DateComponents(year: numbers[0], month: numbers[1], day: numbers[2], hour: hour, minute: numbers[4], second: numbers[5])
            parts.calendar = calendar
            return parts.isValidDate ? calendar.date(from: parts) : nil
        }
        // Anything over an hour is more likely a name someone chose than a preview left open.
        .filter { $0 <= written + 2 && written.timeIntervalSince($0) < longestWait }.max()
    }
}

/// Notices new screenshots in the folder where macOS saves them. Only files that macOS itself marked as screenshots
/// are opened, and only ones taken while this is running. Nothing in the folder is ever changed.
public final class ScreenshotWatcher: @unchecked Sendable {
    /// How long a new picture gets to show that it is a screenshot. macOS can add the mark after the file.
    private static let patience = 5.0

    public let folder: URL
    private let onScreenshot: @Sendable (ClipDraft, ScreenshotMoment) -> Void
    private let onLost: @Sendable () -> Void
    private let queue = DispatchQueue(label: "screenshots", qos: .utility)
    /// Anything taken before `since` is left alone. Not kept on `queue`, so that a pause counts from the moment it is
    /// asked for, even while a large screenshot is still being read.
    private let state = OSAllocatedUnfairLock(initialState: (isPaused: false, since: Date()))
    // Everything below is only touched on `queue`.
    private var source: DispatchSourceFileSystemObject?
    /// Names that have been dealt with, so an edit to one of them is not a new screenshot.
    private var known: Set<String> = []
    /// Files that have been dealt with, so renaming one is not a new screenshot either.
    private var handled: Set<UInt64> = []
    /// New files that may still turn out to be screenshots, and when they were first seen.
    private var waiting: [String: Date] = [:]
    private var isRecheckPlanned = false

    /// - Parameters:
    ///   - onScreenshot: Gets the picture and the moment it was taken.
    ///   - onLost: Called when the folder is deleted or moved. The watcher has stopped by then.
    public init(folder: URL, onScreenshot: @escaping @Sendable (ClipDraft, ScreenshotMoment) -> Void, onLost: @escaping @Sendable () -> Void) {
        self.folder = folder
        self.onScreenshot = onScreenshot
        self.onLost = onLost
    }

    deinit { source?.cancel() }

    /// False when the folder can't be read.
    public func start() -> Bool {
        queue.sync {
            guard source == nil else { return true }
            let handle = open(folder.path, O_EVTONLY)
            guard handle >= 0 else { return false }
            guard let names = names() else {
                Darwin.close(handle)
                return false
            }
            known = names
            state.withLock { $0.since = Date() }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: handle, eventMask: [.write, .delete, .rename, .revoke], queue: queue)
            source.setEventHandler { [weak self] in
                guard let self, let events = self.source?.data else { return }
                if events.isDisjoint(with: [.delete, .rename, .revoke]) { return self.check() }
                self.end()
                self.onLost()
            }
            source.setCancelHandler { Darwin.close(handle) }
            source.resume()
            self.source = source
            return true
        }
    }

    public func stop() { queue.sync { end() } }

    /// Screenshots taken while paused are passed over for good, like copies are.
    public func setPaused(_ paused: Bool) {
        state.withLock { state in
            if state.isPaused, !paused { state.since = Date() }
            state.isPaused = paused
        }
        queue.async { [weak self] in self?.check() }
    }

    private func end() {
        source?.cancel()
        source = nil
        waiting = [:]
    }

    private func names() -> Set<String>? {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)).map(Set.init)
    }

    private func check() {
        guard source != nil, let names = names() else { return }
        known.formIntersection(names)
        waiting = waiting.filter { names.contains($0.key) }
        let (isPaused, since) = state.withLock { $0 }
        guard !isPaused else {
            known = names
            waiting = [:]
            return
        }
        var found: [(url: URL, moment: ScreenshotMoment)] = []
        // Hidden files are ones still being written. They get their real name when they are done.
        for name in names.subtracting(known) where !name.hasPrefix(".") {
            let url = folder.appending(path: name)
            switch look(at: url, since: since) {
            case .screenshot(let file, let moment):
                handled.insert(file)
                found.append((url, moment))
            case .maybeLater where Date().timeIntervalSince(waiting[name] ?? Date()) < Self.patience:
                waiting[name] = waiting[name] ?? Date()
                continue
            case .maybeLater, .somethingElse: break
            }
            known.insert(name)
            waiting[name] = nil
        }
        // Several screens give several files at the same moment.
        for file in found.sorted(by: { ($0.moment.date, $0.url.path) < ($1.moment.date, $1.url.path) }) {
            autoreleasepool {
                guard let draft = Self.read(file.url), !state.withLock({ $0.isPaused }) else { return }
                onScreenshot(draft, file.moment)
            }
        }
        planRecheck()
    }

    private func planRecheck() {
        guard !waiting.isEmpty, !isRecheckPlanned else { return }
        isRecheckPlanned = true
        queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.isRecheckPlanned = false
            self?.check()
        }
    }

    private enum Look {
        case screenshot(file: UInt64, moment: ScreenshotMoment)
        case maybeLater, somethingElse
    }

    private func look(at url: URL, since: Date) -> Look {
        var info = stat()
        guard UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true, lstat(url.path, &info) == 0,
              info.st_mode & S_IFMT == S_IFREG,
              // Only in iCloud so far. Reading it would download it.
              info.st_flags & UInt32(SF_DATALESS) == 0, !handled.contains(info.st_ino) else { return .somethingElse }
        let written = Date(timeIntervalSince1970: Double(info.st_birthtimespec.tv_sec) + Double(info.st_birthtimespec.tv_nsec) / 1e9)
        let moment = ScreenshotMoment(name: url.lastPathComponent, written: written)
        guard moment.date >= since else { return .somethingElse }
        guard Self.isMarked(url), Self.isComplete(url) else { return .maybeLater }
        return .screenshot(file: info.st_ino, moment: moment)
    }

    /// The mark macOS puts on every screenshot file.
    private static func isMarked(_ url: URL) -> Bool {
        var bytes = [UInt8](repeating: 0, count: 256)
        let count = getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", &bytes, bytes.count, 0, 0)
        guard count > 0 else { return false }
        let value = try? PropertyListSerialization.propertyList(from: Data(bytes.prefix(count)), format: nil)
        return (value as? NSNumber)?.boolValue ?? false
    }

    private static func isComplete(_ url: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return false }
        return CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
    }

    private static func read(_ url: URL) -> ClipDraft? {
        // Checked before anything is loaded. TIFF is uncompressed, so there only the pixel count matters.
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), ImageTools.isSafeToDecode(source),
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= PasteboardReader.sizeLimit || CGImageSourceGetType(source) as String? == UTType.tiff.identifier,
              let data = try? Data(contentsOf: url), case .draft(var draft) = PasteboardReader.imageOutcome(for: data) else { return nil }
        draft.isScreenshot = true
        return draft
    }
}
