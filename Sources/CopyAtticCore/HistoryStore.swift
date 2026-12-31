import Foundation

/// Saves the history in one SQLite file. An actor, so nothing here ever runs on the main thread.
public actor HistoryStore {
    private let database: Database
    private let fileURL: URL
    /// Set when a damaged history had to be moved aside at launch.
    public nonisolated let recoveredFrom: URL?

    private static let columns = """
        items.id, kind, title, image_text, source_id, source_name, created, copied, copies, pinned, \
        bytes, width, height, chars, rich, files, thumb, screenshot
        """

    public init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        // A backup would keep copies long after they were deleted here.
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        fileURL = directory.appending(path: "History.sqlite")
        do {
            database = try Self.open(fileURL)
            recoveredFrom = nil
        } catch let error as DatabaseError where error.isDamage {
            recoveredFrom = try Self.moveAside(fileURL)
            database = try Self.open(fileURL)
        }
    }

    private static func open(_ url: URL) throws -> Database {
        // SQLite gives its side files the same permissions as the main file, so that has to be private first.
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        let database = try Database(url: url)
        try database.execute("""
            PRAGMA journal_mode = WAL;
            PRAGMA synchronous = NORMAL;
            PRAGMA secure_delete = ON;
            PRAGMA foreign_keys = ON;
            CREATE TABLE IF NOT EXISTS items (
                id INTEGER PRIMARY KEY AUTOINCREMENT, fingerprint TEXT NOT NULL UNIQUE, kind TEXT NOT NULL,
                title TEXT NOT NULL, image_text TEXT, source_id TEXT, source_name TEXT, created REAL NOT NULL,
                copied REAL NOT NULL, copies INTEGER NOT NULL, pinned INTEGER NOT NULL, bytes INTEGER NOT NULL,
                width INTEGER NOT NULL, height INTEGER NOT NULL, chars INTEGER NOT NULL, rich INTEGER NOT NULL,
                files INTEGER NOT NULL, thumb BLOB);
            CREATE INDEX IF NOT EXISTS items_by_time ON items (copied DESC, id DESC);
            CREATE TABLE IF NOT EXISTS payloads (
                item_id INTEGER PRIMARY KEY REFERENCES items (id) ON DELETE CASCADE,
                text TEXT, rtf BLOB, html BLOB, image BLOB, files BLOB);
            CREATE TABLE IF NOT EXISTS search (
                item_id INTEGER PRIMARY KEY REFERENCES items (id) ON DELETE CASCADE,
                body TEXT NOT NULL, image_text TEXT NOT NULL DEFAULT '');
            PRAGMA user_version = 1;
            """)
        // Added in 1.1.0. Looked up rather than taken from the version number, because 1.0.0 sets that back to 1.
        var columns: Set<String> = []
        try database.query("SELECT name FROM pragma_table_info('items')") { if let name = $0.text(0) { columns.insert(name) } }
        if !columns.contains("screenshot") {
            try database.execute("ALTER TABLE items ADD COLUMN screenshot INTEGER NOT NULL DEFAULT 0")
        }
        return database
    }

    private static func moveAside(_ url: URL) throws -> URL {
        let stamp = Int(Date().timeIntervalSince1970)
        let saved = url.deletingLastPathComponent().appending(path: "History-damaged-\(stamp).sqlite")
        try FileManager.default.moveItem(at: url, to: saved)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: saved.path)
        for suffix in ["-wal", "-shm"] {
            try? FileManager.default.removeItem(atPath: url.path + suffix)
        }
        return saved
    }

    /// Damaged files that were set aside. They can hold old copies, so every delete has to cover them too.
    private func damagedFiles() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: fileURL.deletingLastPathComponent(), includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("History-damaged-") }
    }

    // MARK: Adding

    /// Saves a copy. Something already in the history moves back to the top instead of appearing twice.
    @discardableResult
    public func add(_ draft: ClipDraft, now: Date = Date()) throws -> ClipItem {
        let fingerprint = draft.payload.fingerprint
        let id = try database.transaction { () -> Int64 in
            var existing: Int64?
            try database.query("SELECT id FROM items WHERE fingerprint = ?", [.text(fingerprint)]) { existing = $0.int(0) }
            if let existing {
                try database.run("""
                    UPDATE items SET copied = ?, copies = copies + 1, source_id = ?, source_name = ?, rich = ?, bytes = ?,
                        screenshot = max(screenshot, ?)
                    WHERE id = ?
                    """, [.real(now.timeIntervalSince1970), SQLValue(draft.sourceID), SQLValue(draft.sourceName),
                          SQLValue(draft.payload.isRich), SQLValue(draft.payload.byteCount), SQLValue(draft.isScreenshot), .int(existing)])
                // The same files have the same paths, and the saved ones may already have bookmarks.
                if draft.payload.kind != .file { try savePayload(draft.payload, for: existing) }
                return existing
            }
            let item = ClipItem(
                id: 0, kind: draft.payload.kind, title: TextTools.title(for: draft.payload, isScreenshot: draft.isScreenshot),
                thumbnail: draft.thumbnail,
                sourceID: draft.sourceID, sourceName: draft.sourceName, createdAt: now, copiedAt: now, copyCount: 1,
                isPinned: false, byteCount: draft.payload.byteCount, width: draft.width, height: draft.height,
                characterCount: draft.payload.text?.count ?? 0, isRich: draft.payload.isRich,
                fileCount: draft.payload.files.count, isScreenshot: draft.isScreenshot)
            return try insert(item, draft.payload, id: nil)
        }
        return try item(id)!
    }

    private func insert(_ item: ClipItem, _ payload: ClipPayload, id: Int64?) throws -> Int64 {
        try database.run("""
            INSERT INTO items (id, fingerprint, kind, title, image_text, source_id, source_name, created, copied, copies,
                pinned, bytes, width, height, chars, rich, files, thumb, screenshot)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """, [id.map(SQLValue.int) ?? .null, .text(payload.fingerprint), .text(item.kind.rawValue), .text(item.title),
                  SQLValue(item.imageText), SQLValue(item.sourceID), SQLValue(item.sourceName),
                  .real(item.createdAt.timeIntervalSince1970), .real(item.copiedAt.timeIntervalSince1970),
                  SQLValue(item.copyCount), SQLValue(item.isPinned), SQLValue(item.byteCount), SQLValue(item.width),
                  SQLValue(item.height), SQLValue(item.characterCount), SQLValue(item.isRich), SQLValue(item.fileCount),
                  SQLValue(item.thumbnail), SQLValue(item.isScreenshot)])
        let newID = database.lastInsertID
        try savePayload(payload, for: newID)
        try database.run("INSERT INTO search (item_id, body, image_text) VALUES (?, ?, ?)", [
            .int(newID), .text(TextTools.searchBody(for: payload, sourceName: item.sourceName, isScreenshot: item.isScreenshot)),
            .text(TextTools.fold(item.imageText ?? "")),
        ])
        return newID
    }

    private func savePayload(_ payload: ClipPayload, for id: Int64) throws {
        let files = payload.files.isEmpty ? nil : try JSONEncoder().encode(payload.files)
        try database.run("INSERT OR REPLACE INTO payloads (item_id, text, rtf, html, image, files) VALUES (?, ?, ?, ?, ?, ?)", [
            .int(id), SQLValue(payload.text), SQLValue(payload.rtf), SQLValue(payload.html), SQLValue(payload.image),
            SQLValue(files),
        ])
    }

    // MARK: Reading

    /// Newest first. Every word of the query has to appear somewhere in the item.
    public func page(query: String = "", filter: ClipFilter = .all, limit: Int = 100, offset: Int = 0) throws -> [ClipItem] {
        var conditions: [String] = []
        var values: [SQLValue] = []
        let words = TextTools.fold(query).split(whereSeparator: \.isWhitespace).prefix(8)
        switch filter {
        // A search without a tab chosen looks through everything, screenshots too.
        case .all: if words.isEmpty { conditions.append("screenshot = 0") }
        case .screenshot: conditions.append("screenshot = 1")
        case .pinned: conditions.append("pinned = 1")
        case .text, .link, .image, .file:
            conditions.append("kind = ? AND screenshot = 0")
            values.append(.text(filter.rawValue))
        }
        for word in words {
            conditions.append("(instr(search.body, ?) > 0 OR instr(search.image_text, ?) > 0)")
            values += [.text(String(word)), .text(String(word))]
        }
        let join = words.isEmpty ? "" : "JOIN search ON search.item_id = items.id"
        let columns = Self.columns.replacing("image_text", with: "items.image_text")
        let filterSQL = conditions.isEmpty ? "" : "WHERE " + conditions.joined(separator: " AND ")
        values += [SQLValue(limit), SQLValue(offset)]
        var items: [ClipItem] = []
        try database.query("SELECT \(columns) FROM items \(join) \(filterSQL) ORDER BY copied DESC, items.id DESC LIMIT ? OFFSET ?",
                           values) { items.append(Self.item(from: $0)) }
        return items
    }

    public func item(_ id: Int64) throws -> ClipItem? {
        var found: ClipItem?
        try database.query("SELECT \(Self.columns) FROM items WHERE id = ?", [.int(id)]) { found = Self.item(from: $0) }
        return found
    }

    public func payload(for id: Int64) throws -> ClipPayload? {
        var payload: ClipPayload?
        try database.query("""
            SELECT kind, text, rtf, html, image, payloads.files FROM payloads JOIN items ON items.id = item_id WHERE item_id = ?
            """, [.int(id)]) { row in
            let files = try row.blob(5).map { try JSONDecoder().decode([FileReference].self, from: $0) } ?? []
            payload = ClipPayload(kind: ClipKind(rawValue: row.text(0) ?? "") ?? .text, text: row.text(1), rtf: row.blob(2),
                                  html: row.blob(3), image: row.blob(4), files: files)
        }
        return payload
    }

    public func stats() throws -> HistoryStats {
        var stats = HistoryStats()
        try database.query("SELECT count(*), coalesce(sum(pinned), 0), coalesce(sum(screenshot), 0), coalesce(sum(pinned * screenshot), 0) FROM items") {
            stats.itemCount = Int($0.int(0))
            stats.pinnedCount = Int($0.int(1))
            stats.screenshotCount = Int($0.int(2))
            stats.pinnedScreenshotCount = Int($0.int(3))
        }
        for path in [fileURL.path, fileURL.path + "-wal"] + (try damagedFiles().map(\.path)) {
            let attributes = try? FileManager.default.attributesOfItem(atPath: path)
            stats.bytesOnDisk += (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        }
        return stats
    }

    private static func item(from row: SQLRow) -> ClipItem {
        ClipItem(id: row.int(0), kind: ClipKind(rawValue: row.text(1) ?? "") ?? .text, title: row.text(2) ?? "",
                 imageText: row.text(3), thumbnail: row.blob(16), sourceID: row.text(4), sourceName: row.text(5),
                 createdAt: Date(timeIntervalSince1970: row.real(6)), copiedAt: Date(timeIntervalSince1970: row.real(7)),
                 copyCount: Int(row.int(8)), isPinned: row.int(9) != 0, byteCount: Int(row.int(10)), width: Int(row.int(11)),
                 height: Int(row.int(12)), characterCount: Int(row.int(13)), isRich: row.int(14) != 0,
                 fileCount: Int(row.int(15)), isScreenshot: row.int(17) != 0)
    }

    // MARK: Changing

    /// Moves an item to the top because it is on the clipboard again.
    public func touch(_ id: Int64, now: Date = Date()) throws {
        try database.run("UPDATE items SET copied = ?, copies = copies + 1 WHERE id = ?",
                         [.real(now.timeIntervalSince1970), .int(id)])
    }

    public func setPinned(_ id: Int64, _ pinned: Bool) throws {
        try database.run("UPDATE items SET pinned = ? WHERE id = ?", [SQLValue(pinned), .int(id)])
    }

    public func setFiles(_ files: [FileReference], for id: Int64) throws {
        try database.run("UPDATE payloads SET files = ? WHERE item_id = ?", [SQLValue(try JSONEncoder().encode(files)), .int(id)])
    }

    public func setImageText(_ text: String, for id: Int64) throws {
        try database.transaction {
            try database.run("UPDATE items SET image_text = ? WHERE id = ?", [.text(text), .int(id)])
            try database.run("UPDATE search SET image_text = ? WHERE item_id = ?", [.text(TextTools.fold(text)), .int(id)])
        }
    }

    // MARK: Deleting

    public func delete(_ id: Int64) throws -> DeletedClip? {
        guard let item = try item(id), let payload = try payload(for: id) else { return nil }
        try database.run("DELETE FROM items WHERE id = ?", [.int(id)])
        try clearJournal()
        return DeletedClip(item: item, payload: payload)
    }

    /// Undoes a delete. Does nothing if the same thing has been copied again since.
    public func restore(_ deleted: DeletedClip) throws {
        try database.transaction {
            var exists = false
            try database.query("SELECT 1 FROM items WHERE fingerprint = ?", [.text(deleted.payload.fingerprint)]) { _ in exists = true }
            if !exists { _ = try insert(deleted.item, deleted.payload, id: deleted.item.id) }
        }
    }

    /// Clears one part of the history. A damaged one that was set aside is left alone, because its parts can't be told apart.
    public func deleteAll(_ shelf: ClipShelf, keepPinned: Bool) throws {
        try database.run("DELETE FROM items WHERE screenshot = ? AND pinned <= ?", [SQLValue(shelf == .screenshots), SQLValue(!keepPinned)])
        try shrinkIfWorthwhile()
        try clearJournal()
    }

    public func deleteAll(keepPinned: Bool) throws {
        try database.run(keepPinned ? "DELETE FROM items WHERE pinned = 0" : "DELETE FROM items")
        try database.execute("VACUUM")
        try clearJournal()
        for file in try damagedFiles() { try FileManager.default.removeItem(at: file) }
    }

    /// How many items a change of setting would delete right away.
    public func countExpired(_ retention: Retention, of shelf: ClipShelf, now: Date = Date()) throws -> Int {
        guard let cutoff = retention.cutoff(from: now) else { return 0 }
        var count = 0
        try database.query("SELECT count(*) FROM items WHERE pinned = 0 AND copied < ? AND screenshot = ?",
                           [.real(cutoff.timeIntervalSince1970), SQLValue(shelf == .screenshots)]) {
            count = Int($0.int(0))
        }
        return count
    }

    /// Images whose words have not been read yet, for example because the app was closed first.
    public func imagesWithoutText(limit: Int = 50) throws -> [Int64] {
        var ids: [Int64] = []
        try database.query("SELECT id FROM items WHERE kind = 'image' AND image_text IS NULL ORDER BY copied DESC LIMIT ?",
                           [SQLValue(limit)]) { ids.append($0.int(0)) }
        return ids
    }

    /// Removes unpinned items that are older than the limit and reports how many went.
    @discardableResult
    public func prune(_ retention: Retention, of shelf: ClipShelf, now: Date = Date()) throws -> Int {
        guard let cutoff = retention.cutoff(from: now) else { return 0 }
        try database.run("DELETE FROM items WHERE pinned = 0 AND copied < ? AND screenshot = ?",
                         [.real(cutoff.timeIntervalSince1970), SQLValue(shelf == .screenshots)])
        let removed = database.changes
        if removed > 0 {
            try shrinkIfWorthwhile()
            try clearJournal()
        }
        // A damaged history can't be sorted into copies and screenshots, so it follows the limit for copies.
        guard shelf == .copies else { return removed }
        for file in try damagedFiles() {
            // The name carries the moment it was set aside.
            let stamp = Double(file.deletingPathExtension().lastPathComponent.split(separator: "-").last ?? "") ?? 0
            if stamp < cutoff.timeIntervalSince1970 { try FileManager.default.removeItem(at: file) }
        }
        return removed
    }

    /// Rewrites the file without its empty space. With a lot of screenshots that takes seconds, so it only happens when
    /// a quarter of the file is empty. Until then the space is used again. Deleted data is overwritten either way.
    private func shrinkIfWorthwhile() throws {
        var pages: Int64 = 0, empty: Int64 = 0
        try database.query("PRAGMA page_count") { pages = $0.int(0) }
        try database.query("PRAGMA freelist_count") { empty = $0.int(0) }
        if empty * 4 >= pages { try database.execute("VACUUM") }
    }

    /// SQLite's journal still holds old pages after a delete. Emptying it makes the delete real.
    private func clearJournal() throws {
        try database.run("PRAGMA wal_checkpoint(TRUNCATE)")
    }

    public func close() { database.close() }
}

private extension ClipPayload {
    var isRich: Bool { rtf != nil || html != nil }
}
