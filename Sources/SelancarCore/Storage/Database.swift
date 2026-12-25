import Foundation
import SQLite3

/// A thin layer over the SQLite of macOS. It belongs to one actor, so nothing here is ever used by two at once.
final class Database {
    enum Value: Equatable {
        case text(String), number(Int64), real(Double), blob(Data), null

        var text: String { if case .text(let value) = self { value } else { "" } }
        var number: Int64 { if case .number(let value) = self { value } else { 0 } }
        var real: Double {
            switch self {
            case .real(let value): value
            case .number(let value): Double(value)
            default: 0
            }
        }
        var data: Data? { if case .blob(let value) = self { value } else { nil } }
    }

    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    private let handle: OpaquePointer
    /// What it reads, when that lies in memory.
    private let image: SecretBytes?
    /// A file from outside gets no more time than this.
    private var ends = Double.infinity

    /// - Parameter path: ":memory:" keeps everything in memory.
    init(path: String, isReadOnly: Bool = false) throws {
        var opened: OpaquePointer?
        let flags = isReadOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        let code = sqlite3_open_v2(path, &opened, flags | SQLITE_OPEN_NOMUTEX, nil)
        guard let opened, code == SQLITE_OK else {
            let reason = opened.map { String(cString: sqlite3_errmsg($0)) } ?? "no memory"
            sqlite3_close_v2(opened)
            throw Failure(description: reason)
        }
        handle = opened
        image = nil
        sqlite3_busy_timeout(handle, 2_000)
    }

    /// Only for reading.
    private init(_ image: SecretBytes) throws {
        var opened: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(":memory:", &opened, flags, nil) == SQLITE_OK, let opened else {
            sqlite3_close_v2(opened)
            throw Failure(description: "no memory")
        }
        let bytes = image.mutableBytes, size = Int64(bytes.count)
        let start = bytes.baseAddress?.assumingMemoryBound(to: UInt8.self)
        guard
            sqlite3_deserialize(opened, "main", start, size, size, UInt32(SQLITE_DESERIALIZE_READONLY)) == SQLITE_OK
        else {
            sqlite3_close_v2(opened)
            throw Failure(description: "not a database")
        }
        handle = opened
        self.image = image
        // What it sorts would lie in a file otherwise. And the file comes from outside, so its own rules start nothing.
        try run("PRAGMA temp_store = MEMORY")
        try run("PRAGMA trusted_schema = OFF")
        // Nothing that is read here is near this size, and a rule in the file could make one up.
        sqlite3_limit(handle, SQLITE_LIMIT_LENGTH, 4_000_000)
        ends = ProcessInfo.processInfo.systemUptime + 30
        sqlite3_progress_handler(
            handle, 10_000,
            { place in
                guard let place else { return 0 }
                let database = Unmanaged<Database>.fromOpaque(place).takeUnretainedValue()
                return ProcessInfo.processInfo.systemUptime > database.ends ? 1 : 0
            }, Unmanaged.passUnretained(self).toOpaque())
    }

    deinit { sqlite3_close_v2(handle) }

    /// Reads a database another app may be using, for what nobody should find on the disk. See `DatabaseImage`.
    /// - Returns: Nil when there is no such file.
    static func inMemory<Result>(_ original: URL, _ body: (Database) throws -> Result) throws -> Result? {
        guard let image = try DatabaseImage.read(original) else { return nil }
        return try body(Database(image))
    }

    /// Opens a copy of a database another app may be using. Nothing of the original is changed.
    /// - Returns: Nil when there is no such file.
    static func withCopy<Result>(of original: URL, _ body: (Database) throws -> Result) throws -> Result? {
        let files = FileManager.default
        guard files.fileExists(atPath: original.path) else { return nil }
        let place = files.temporaryDirectory.appending(path: "selancar-import-\(UUID().uuidString)", directoryHint: .isDirectory)
        // Only this person may read it, and it is gone right after.
        try files.createDirectory(at: place, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: place) }
        let copy = place.appending(path: "copy")
        for ending in ["", "-wal", "-journal"] where files.fileExists(atPath: original.path + ending) {
            try files.copyItem(atPath: original.path + ending, toPath: copy.path + ending)
        }
        return try body(Database(path: copy.path))
    }

    /// How many rows the last change touched.
    var changes: Int { Int(sqlite3_changes(handle)) }

    func run(_ sql: String, _ values: [Value] = []) throws { _ = try rows(sql, values) }

    func rows(_ sql: String, _ values: [Value] = []) throws -> [[Value]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else { throw failure }
        defer { sqlite3_finalize(statement) }
        // SQLite copies what it is given.
        let copies = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in values.enumerated() {
            let place = Int32(index + 1)
            switch value {
            case .text(let text): sqlite3_bind_text(statement, place, text, -1, copies)
            case .number(let number): sqlite3_bind_int64(statement, place, number)
            case .real(let number): sqlite3_bind_double(statement, place, number)
            case .blob(let data):
                _ = data.withUnsafeBytes { sqlite3_bind_blob(statement, place, $0.baseAddress, Int32($0.count), copies) }
            case .null: sqlite3_bind_null(statement, place)
            }
        }
        var rows: [[Value]] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: rows.append((0..<sqlite3_column_count(statement)).map { Self.value(statement, $0) })
            case SQLITE_DONE: return rows
            default: throw failure
            }
        }
    }

    /// One row, right where SQLite has it. Good only until the next one.
    struct Row {
        fileprivate let statement: OpaquePointer?
        func text(_ column: Int32) -> String { Database.value(statement, column).text }
        func number(_ column: Int32) -> Int64 { sqlite3_column_int64(statement, column) }
        func bytes(_ column: Int32) -> UnsafeRawBufferPointer {
            // In this order, as SQLite asks for it.
            let start = sqlite3_column_blob(statement, column)
            return UnsafeRawBufferPointer(start: start, count: Int(sqlite3_column_bytes(statement, column)))
        }
    }

    /// Without keeping any of them.
    func each(_ sql: String, _ body: (Row) throws -> Void) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else { throw failure }
        defer { sqlite3_finalize(statement) }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: try body(Row(statement: statement))
            case SQLITE_DONE: return
            default: throw failure
            }
        }
    }

    func columns(of table: String) throws -> Set<String> {
        // Something that only calls itself a table could go on forever.
        guard try !rows("SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = ? COLLATE NOCASE", [.text(table)]).isEmpty
        else { return [] }
        return Set(try rows("SELECT name FROM pragma_table_info(?)", [.text(table)]).map(\.[0].text))
    }

    /// All of it or nothing.
    func transaction(_ body: () throws -> Void) throws {
        try run("BEGIN IMMEDIATE")
        do {
            try body()
            try run("COMMIT")
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }

    private var failure: Failure { Failure(description: String(cString: sqlite3_errmsg(handle))) }

    fileprivate static func value(_ statement: OpaquePointer?, _ column: Int32) -> Value {
        switch sqlite3_column_type(statement, column) {
        case SQLITE_INTEGER: .number(sqlite3_column_int64(statement, column))
        case SQLITE_FLOAT: .real(sqlite3_column_double(statement, column))
        case SQLITE_TEXT: .text(sqlite3_column_text(statement, column).map { String(cString: $0) } ?? "")
        case SQLITE_BLOB:
            .blob(
                sqlite3_column_blob(statement, column).map {
                    Data(bytes: $0, count: Int(sqlite3_column_bytes(statement, column)))
                }
                    ?? Data())
        default: .null
        }
    }
}
