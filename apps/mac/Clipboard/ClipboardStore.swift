import AppKit
import CryptoKit
import SQLite3
import Synchronization

/// A single local database. Put searchable metadata first so list queries can
/// skip the overflow pages that contain full-size images.
final class ClipboardStore {
    private let db: OpaquePointer
    private let path: String
    private(set) lazy var reader = Reader(path: path)
    private(set) var trimRevision = 0

    private init(path: String, mode: Int32) throws {
        guard (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) == nil else {
            throw ClipboardError.storage
        }
        var connection: OpaquePointer?
        guard sqlite3_open_v2(path, &connection, mode, nil) == SQLITE_OK, let connection else {
            sqlite3_close(connection)
            throw ClipboardError.storage
        }
        self.path = path
        db = connection
        sqlite3_busy_timeout(db, 200)
    }

    convenience init(directory: URL) throws {
        let fm = FileManager.default
        var folder = directory
        guard (try? fm.destinationOfSymbolicLink(atPath: folder.path)) == nil else {
            throw ClipboardError.storage
        }
        try fm.createDirectory(
            at: folder, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        let path = folder.appendingPathComponent("History.sqlite").path
        try self.init(path: path, mode: SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        let setup = """
            PRAGMA auto_vacuum = FULL;
            PRAGMA secure_delete = ON;
            PRAGMA journal_mode = DELETE;
            PRAGMA temp_store = MEMORY;
            CREATE TABLE IF NOT EXISTS clips (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                format TEXT NOT NULL, title TEXT NOT NULL,
                source TEXT NOT NULL, bundle TEXT NOT NULL,
                copied REAL NOT NULL, pinned INTEGER NOT NULL DEFAULT 0,
                bytes INTEGER NOT NULL, digest BLOB NOT NULL UNIQUE,
                searchable TEXT NOT NULL, payload BLOB NOT NULL
            );
            CREATE INDEX IF NOT EXISTS recent ON clips(pinned DESC, copied DESC, id DESC, bytes);
            CREATE INDEX IF NOT EXISTS expiry ON clips(format, copied) WHERE pinned=0;
            """
        guard sqlite3_exec(db, setup, nil, nil, nil) == SQLITE_OK else {
            throw ClipboardError.storage
        }
    }

    deinit { sqlite3_close(db) }

    private enum Value {
        case string(String)
        case data(Data)
        case integer(Int64)
        case number(Double)
    }

    private func run(
        _ sql: String, _ values: [Value] = [],
        row: (OpaquePointer) throws -> Void = { _ in }
    ) throws {
        var raw: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &raw, nil) == SQLITE_OK, let statement = raw else {
            throw ClipboardError.storage
        }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in values.enumerated() {
            let n = Int32(index + 1)
            let result: Int32
            switch value {
            case .string(let text):
                result = sqlite3_bind_text(statement, n, text, Int32(text.utf8.count), transient)
            case .data(let data):
                result = data.withUnsafeBytes {
                    sqlite3_bind_blob(statement, n, $0.baseAddress, Int32(data.count), transient)
                }
            case .integer(let number): result = sqlite3_bind_int64(statement, n, number)
            case .number(let number): result = sqlite3_bind_double(statement, n, number)
            }
            guard result == SQLITE_OK else { throw ClipboardError.storage }
        }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: try row(statement)
            case SQLITE_DONE: return
            case SQLITE_INTERRUPT: throw CancellationError()
            default: throw ClipboardError.storage
            }
        }
    }

    private func string(_ row: OpaquePointer, _ column: Int32) -> String {
        guard let start = sqlite3_column_text(row, column) else { return "" }
        let length = Int(sqlite3_column_bytes(row, column))
        return String(decoding: UnsafeBufferPointer(start: start, count: length), as: UTF8.self)
    }

    private func transaction(_ update: () throws -> Void) throws {
        try reader.write {
            try run("BEGIN IMMEDIATE")
            do {
                try update()
                try run("COMMIT")
            } catch {
                try? run("ROLLBACK")
                throw error
            }
        }
    }

    private func folded(_ text: String) -> String {
        text.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX"))
    }

    struct Limits {
        var cutoffs: [ClipboardEntry.Kind: Date] = [:]
        let maxItems: Int
        var maxBytes = 256 << 20
    }

    func save(
        _ content: ClipboardContent, app: String, bundle: String, at date: Date,
        limits: Limits, restoringPin: Bool? = nil
    ) throws {
        let (title, searchable) = try content.metadata()
        let key = folded(searchable + "\n" + app)
        let bytes = content.data.count + key.utf8.count + title.utf8.count
        var hash = SHA256()
        hash.update(data: Data(content.type.rawValue.utf8))
        hash.update(data: content.data)
        let digest = Data(hash.finalize())
        // A new copy made since deletion takes precedence over the old timestamp and source.
        let conflict =
            restoringPin != nil
            ? "pinned=max(pinned,excluded.pinned)"
            : """
            source=excluded.source, bundle=excluded.bundle, copied=excluded.copied,
            searchable=excluded.searchable, bytes=excluded.bytes
            """
        try transaction {
            try run(
                """
                INSERT INTO clips(format,title,source,bundle,copied,bytes,digest,searchable,payload,pinned)
                VALUES (?,?,?,?,?,?,?,?,?,?)
                ON CONFLICT(digest) DO UPDATE SET \(conflict)
                """,
                [
                    .string(content.type.rawValue), .string(title), .string(app), .string(bundle),
                    .number(date.timeIntervalSince1970), .integer(Int64(bytes)), .data(digest),
                    .string(key), .data(content.data), .integer(restoringPin == true ? 1 : 0),
                ])
            try applyLimits(limits)
            // If pins use all the space, keep the previous history intact.
            var kept = false
            try run("SELECT 1 FROM clips WHERE digest=?", [.data(digest)]) { _ in kept = true }
            guard kept else { throw ClipboardError.full }
        }
    }

    func trim(to limits: Limits) throws {
        try transaction { try applyLimits(limits) }
    }

    private func applyLimits(_ limits: Limits) throws {
        let changes = sqlite3_total_changes64(db)
        defer { if sqlite3_total_changes64(db) != changes { trimRevision &+= 1 } }
        for (kind, cutoff) in limits.cutoffs {
            // Keep the range scan within one format even when other types never expire.
            for format in ClipboardContent.formats(for: kind) {
                try run(
                    "DELETE FROM clips INDEXED BY expiry WHERE pinned=0 AND format=? AND copied<=?",
                    [.string(format.rawValue), .number(cutoff.timeIntervalSince1970)])
            }
        }
        let totals = try statistics()
        let extraItems = totals.count - limits.maxItems
        let extraBytes = totals.bytes - limits.maxBytes
        guard extraItems > 0 || extraBytes > 0 else { return }
        if extraBytes <= 0 {
            try run(
                """
                DELETE FROM clips WHERE id IN (
                    SELECT id FROM clips WHERE pinned=0 ORDER BY copied,id LIMIT ?
                )
                """, [.integer(Int64(extraItems))])
            return
        }
        // Count the smallest prefix of unpinned oldest items that frees enough space.
        try run(
            """
            DELETE FROM clips WHERE id IN (
                SELECT id FROM (
                    SELECT id, row_number() OVER w AS position,
                           sum(bytes) OVER w - bytes AS prior
                    FROM clips WHERE pinned=0 WINDOW w AS (ORDER BY copied,id)
                ) WHERE position<=? OR prior<?
            )
            """, [.integer(Int64(extraItems)), .integer(Int64(extraBytes))])
    }

    func statistics() throws -> (count: Int, bytes: Int) {
        var result = (0, 0)
        try run("SELECT count(*), sum(bytes) FROM clips INDEXED BY recent") { row in
            result = (Int(sqlite3_column_int64(row, 0)), Int(sqlite3_column_int64(row, 1)))
        }
        return result
    }

    /// A separate read-only handle lets typing and navigation continue during long scans.
    actor Reader {
        private let path: String
        private var store: ClipboardStore?

        private let gate = NSLock()
        private let writing = Atomic(false)

        fileprivate init(path: String) { self.path = path }

        // The main actor is the only writer. Interrupt long scans before waiting for
        // their statements to finalize. This keeps a copy from racing a read lock.
        fileprivate nonisolated func write<T>(_ update: () throws -> T) rethrows -> T {
            writing.store(true, ordering: .relaxed)
            return try gate.withLock {
                defer { writing.store(false, ordering: .relaxed) }
                return try update()
            }
        }

        private nonisolated var interrupted: Bool {
            Task.isCancelled || writing.load(ordering: .relaxed)
        }

        private func read<T>(_ query: (ClipboardStore) throws -> T) throws -> T {
            try gate.withLock {
                guard !interrupted else { throw CancellationError() }
                if store == nil {
                    let reader = try ClipboardStore(path: path, mode: SQLITE_OPEN_READONLY)
                    sqlite3_progress_handler(
                        reader.db, 100,
                        { context in
                            guard let context else { return 1 }
                            let owner = Unmanaged<Reader>.fromOpaque(context).takeUnretainedValue()
                            return owner.interrupted ? 1 : 0
                        }, Unmanaged.passUnretained(self).toOpaque())
                    store = reader
                }
                guard let store else { throw ClipboardError.storage }
                let result = Result { try query(store) }
                guard !interrupted else { throw CancellationError() }
                return try result.get()
            }
        }

        func search(_ query: String, limit: Int, offset: Int) throws -> [ClipboardEntry] {
            try read { try $0.search(query, limit: limit, offset: offset) }
        }

        func content(_ id: Int64) throws -> ClipboardContent {
            try read { try $0.read(id).content }
        }

        func fullText(_ id: Int64) throws -> String? {
            try content(id).text
        }

        #if AIR_TESTS
            // Run the test while SQLite has a row and still holds its read lock.
            func duringRead(_ observe: @Sendable (() -> Bool) -> Void) throws {
                try read { connection in
                    try connection.run("SELECT id FROM clips LIMIT 1") { _ in
                        observe { self.interrupted }
                    }
                }
            }
        #endif
    }

    // Translate type labels once per query. Only matching terms need an alternative
    // to the literal search, so ordinary searches keep the same SQLite filter.
    private func searchFilter(_ terms: [Substring], values: inout [Value]) -> String {
        guard !terms.isEmpty else { return "" }
        let query = terms.joined(separator: " ")
        func words(_ labels: String...) -> Set<Substring> {
            var result = Set<Substring>()
            for label in labels {
                let name = folded(label)
                let parts = name.split(whereSeparator: \.isWhitespace)
                // Avoid matching every file for an isolated preposition such as “des”.
                if parts.count == 1 || query.contains(name) { result.formUnion(parts) }
            }
            return result
        }
        let image = tr("Image · %@ × %@", "", "").prefix(while: \.isLetter)
        let images = words("image", "images", String(image), tr("Images"))
        let files = words("file", "files", "file links", tr("Files"), tr("File links"))
        let whitespace = words("whitespace", tr("Whitespace"))
        let counters = Set(folded(tr("%@ files · %@", "", "")).split(whereSeparator: \.isWhitespace))
        let includesFiles = terms.contains { files.contains($0) || (counters.contains($0) && $0 != "·") }
        let clauses = terms.enumerated().map { index, term in
            var matches = ["instr(searchable, ?\(index + 3)) > 0"]
            if images.contains(term) { matches.append("format NOT IN (?1,?2)") }
            if whitespace.contains(term) {
                // A literal copy of “Whitespace” shares the fallback title.
                matches.append(
                    "format=?1 AND title='Whitespace' AND instr(substr(searchable,1,256),'whitespace')=0")
            }
            // Some languages attach a counter to the number or the file type.
            if files.contains(term) {
                matches.append("format=?2")
            } else if counters.contains(term) {
                matches.append("format=?2 AND title GLOB '[0-9]* files · *'")
            } else if term.first?.isNumber == true {
                let number = term.prefix(while: \.isNumber)
                let unit = term.dropFirst(number.count)
                if unit.isEmpty ? includesFiles : counters.contains(unit) {
                    values.append(.string("\(number) files · "))
                    matches.append("format=?2 AND instr(title, ?\(values.count))=1")
                }
            }
            return "(" + matches.joined(separator: " OR ") + ")"
        }
        return "WHERE " + clauses.joined(separator: " AND ")
    }

    func search(_ query: String, limit: Int, offset: Int) throws -> [ClipboardEntry] {
        let terms = folded(query).split(maxSplits: 15, whereSeparator: \.isWhitespace)
        var values = [
            Value.string(NSPasteboard.PasteboardType.string.rawValue),
            .string(NSPasteboard.PasteboardType.fileURL.rawValue),
        ]
        values.append(contentsOf: terms.map { Value.string(String($0)) })
        let filter = searchFilter(terms, values: &values)
        // Keep a phrase together when possible. Leave enough room before the
        // trailing ellipsis to show the actual match, even in a narrow list.
        var position = "instr(searchable, ?3)"
        if terms.count > 1 {
            values.append(.string(terms.joined(separator: " ")))
            position = "coalesce(nullif(instr(searchable, ?\(values.count)), 0), \(position))"
        }
        values += [.integer(Int64(max(0, limit))), .integer(Int64(max(0, offset)))]
        let context =
            terms.isEmpty
            ? "NULL"
            : """
            CASE WHEN format=?1 AND \(position) BETWEEN 19 AND length(CAST(payload AS TEXT))
                THEN substr(CAST(payload AS TEXT), \(position)-8, 128) END
            """
        var entries: [ClipboardEntry] = []
        try run(
            """
            SELECT id,format,title,source,copied,pinned,
                CASE WHEN format=?1 THEN substr(payload,1,8192) END, \(context), length(payload),
                CASE WHEN format=?2 AND title GLOB '[0-9]* files · *'
                    THEN CASE WHEN json_valid(CAST(payload AS TEXT))
                        THEN json_array_length(CAST(payload AS TEXT)) END END
            FROM clips \(filter) ORDER BY pinned DESC,copied DESC,id DESC LIMIT ? OFFSET ?
            """, values
        ) { row in
            let kind = ClipboardContent.kind(for: .init(string(row, 1)))
            let app = string(row, 3)
            let preview = kind == .text ? String(string(row, 6).prefix(2_048)) : nil
            let words = string(row, 7).split(whereSeparator: \.isWhitespace)
            let hit = words.joined(separator: " ")
            entries.append(
                ClipboardEntry(
                    id: sqlite3_column_int64(row, 0), kind: kind,
                    storedTitle: hit.isEmpty ? string(row, 2) : "… " + hit,
                    fileCount: Int(sqlite3_column_int(row, 9)),
                    text: preview,
                    isTruncated: kind == .text && (preview?.utf8.count ?? 0) < sqlite3_column_int(row, 8),
                    date: Date(timeIntervalSince1970: sqlite3_column_double(row, 4)),
                    source: app.isEmpty ? nil : app, isPinned: sqlite3_column_int(row, 5) != 0
                ))
        }
        return entries
    }

    func read(_ id: Int64) throws -> (content: ClipboardContent, bundle: String) {
        var result: (ClipboardContent, String)?
        try run("SELECT format,payload,bundle FROM clips WHERE id=?", [.integer(id)]) { row in
            guard let data = sqlite3_column_blob(row, 1) else { throw ClipboardError.invalid }
            let size = Int(sqlite3_column_bytes(row, 1))
            result = (
                ClipboardContent(
                    type: .init(string(row, 0)),
                    data: Data(bytes: data, count: size)), string(row, 2)
            )
        }
        guard let result else { throw ClipboardError.missing }
        return result
    }

    func togglePin(_ id: Int64, limits: Limits, at date: Date = .now) throws {
        try transaction {
            // Start a full retention interval when an item leaves the pinned list.
            try run(
                """
                UPDATE clips SET copied=CASE WHEN pinned=1 THEN ? ELSE copied END,
                    pinned=1-pinned WHERE id=?
                """, [.number(date.timeIntervalSince1970), .integer(id)])
            guard sqlite3_changes(db) > 0 else { throw ClipboardError.missing }
            try applyLimits(limits)
            // A user can lower the count limit below the number of existing pins.
            var kept = false
            try run("SELECT 1 FROM clips WHERE id=?", [.integer(id)]) { _ in kept = true }
            guard kept else { throw ClipboardError.pinLimit }
        }
    }

    struct Deletion {
        let content: ClipboardContent
        let app: String
        let bundle: String
        let copied: Date
        let pinned: Bool
    }

    func delete(_ id: Int64) throws -> Deletion {
        try reader.write {
            var deletion: Deletion?
            try run(
                "DELETE FROM clips WHERE id=? RETURNING format,payload,source,bundle,copied,pinned",
                [.integer(id)]
            ) { row in
                guard let data = sqlite3_column_blob(row, 1) else { throw ClipboardError.invalid }
                let payload = Data(bytes: data, count: Int(sqlite3_column_bytes(row, 1)))
                deletion = Deletion(
                    content: .init(type: .init(string(row, 0)), data: payload), app: string(row, 2),
                    bundle: string(row, 3),
                    copied: Date(timeIntervalSince1970: sqlite3_column_double(row, 4)),
                    pinned: sqlite3_column_int(row, 5) != 0)
            }
            guard let deletion else { throw ClipboardError.missing }
            return deletion
        }
    }

    func clear(includingPinned: Bool) throws {
        try reader.write {
            try run(includingPinned ? "DELETE FROM clips" : "DELETE FROM clips WHERE pinned=0")
        }
    }
}
