import Foundation

/// Memory for what nobody should find later. It never prints, and it is wiped when nobody holds it any more.
public final class SecretBytes: @unchecked Sendable, CustomStringConvertible, CustomReflectable {
    // Filled by the one who made it, and only read after it was handed on.
    private var memory: UnsafeMutableRawPointer
    private var capacity: Int
    public private(set) var count = 0

    public init(capacity: Int = 1 << 16) {
        self.capacity = max(capacity, 16)
        memory = .allocate(byteCount: self.capacity, alignment: 16)
    }

    deinit { Self.free(memory, capacity) }

    public var bytes: UnsafeRawBufferPointer { UnsafeRawBufferPointer(start: memory, count: count) }
    var mutableBytes: UnsafeMutableRawBufferPointer { UnsafeMutableRawBufferPointer(start: memory, count: count) }

    func append(_ more: UnsafeRawBufferPointer) {
        guard let start = more.baseAddress, !more.isEmpty else { return }
        reserve(count + more.count)
        (memory + count).copyMemory(from: start, byteCount: more.count)
        count += more.count
    }

    /// Longer is filled with zeros.
    func resize(to size: Int) {
        reserve(size)
        if size > count { memset(memory + count, 0, size - count) }
        count = size
    }

    private func reserve(_ size: Int) {
        guard size > capacity else { return }
        let next = max(size, capacity * 2), larger = UnsafeMutableRawPointer.allocate(byteCount: next, alignment: 16)
        larger.copyMemory(from: memory, byteCount: count)
        Self.free(memory, capacity)
        (memory, capacity) = (larger, next)
    }

    private static func free(_ memory: UnsafeMutableRawPointer, _ size: Int) {
        // Unlike memset, this one is not left out by the compiler.
        memset_s(memory, size, 0, size)
        memory.deallocate()
    }

    public var description: String { "•••" }
    public var customMirror: Mirror { Mirror(self, children: []) }
}

extension [UInt8] {
    /// For what was unlocked for a moment.
    mutating func wipe() { withUnsafeMutableBytes { if let start = $0.baseAddress { memset_s(start, $0.count, 0, $0.count) } } }
}

/// The files of a database another app may be using, read into memory. No copy ever lies on the disk, so none can be left
/// there, also not after a crash. Nothing of the original is opened for writing or locked.
enum DatabaseImage {
    enum Problem: Error { case inUse, tooLarge, changed }

    /// No list of passwords or cookies is larger.
    private static let limit = 512 << 20

    /// - Returns: Nil when there is no such file.
    static func read(_ file: URL) throws -> SecretBytes? {
        // One that macOS keeps closed is not a missing one.
        guard access(file.path, F_OK) == 0 || errno != ENOENT else { return nil }
        for attempt in 0..<8 {
            if attempt > 0 { usleep(150_000) }
            let before = state(of: file)
            guard before[0]?.size ?? 0 <= limit, before[1]?.size ?? 0 <= limit else { throw Problem.tooLarge }
            // While this one has something in it, the file itself is half written.
            guard try !isBusy(file) else { continue }
            let image: SecretBytes, log: SecretBytes?
            do {
                guard let found = try content(file.path) else { return nil }
                (image, log) = (found, try content(file.path + "-wal"))
            } catch Problem.changed { continue }
            guard before == state(of: file) else { continue }
            if let log { apply(log, to: image) }
            // In memory there is no log beside it. The list of Firefox comes this way too, and is no database.
            if image.count >= 100, image.bytes.starts(with: Data("SQLite format 3\0".utf8)) {
                image.mutableBytes[18...19].copyBytes(from: [1, 1])
            }
            return image
        }
        throw Problem.inUse
    }

    private struct State: Equatable {
        let size: Int
        let changed: Double
    }

    private static func state(of file: URL) -> [State?] {
        ["", "-wal"].map { ending in
            var found = stat()
            guard stat(file.path + ending, &found) == 0 else { return nil }
            let time = found.st_mtimespec
            return State(size: Int(found.st_size), changed: Double(time.tv_sec) + Double(time.tv_nsec) / 1e9)
        }
    }

    private static func isBusy(_ file: URL) throws -> Bool {
        guard let journal = FileHandle(forReadingAtPath: file.path + "-journal") else { return false }
        defer { try? journal.close() }
        // An old one stays there empty, or with its beginning wiped.
        return try journal.read(upToCount: 8)?.contains { $0 != 0 } ?? false
    }

    private static func content(_ path: String) throws -> SecretBytes? {
        let file = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard file >= 0 else {
            if errno == ENOENT { return nil }
            throw CocoaError(.fileReadNoPermission)
        }
        defer { close(file) }
        // Not kept in the memory of macOS for others.
        _ = fcntl(file, F_NOCACHE, 1)
        var found = stat()
        guard fstat(file, &found) == 0, found.st_mode & S_IFMT == S_IFREG, found.st_size <= limit else {
            throw CocoaError(.fileReadUnknown)
        }
        let content = SecretBytes(capacity: Int(found.st_size))
        content.resize(to: Int(found.st_size))
        var place = 0
        while place < content.count {
            let count = Darwin.read(file, content.mutableBytes.baseAddress! + place, content.count - place)
            if count < 0, errno == EINTR { continue }
            // It became shorter in the meantime.
            guard count > 0 else { throw Problem.changed }
            place += count
        }
        return content
    }

    /// Puts in what the other app wrote and has not moved into the file yet: SQLite's "write-ahead log", as described in
    /// sqlite.org/fileformat2.html. Only what was finished counts.
    static func apply(_ log: SecretBytes, to image: SecretBytes) {
        let log = log.bytes
        func number(_ place: Int) -> Int { Int(UInt32(bigEndian: log.loadUnaligned(fromByteOffset: place, as: UInt32.self))) }
        guard log.count > 32, number(0) & ~1 == 0x377f_0682 else { return }
        let isBig = number(0) & 1 == 1, page = number(8)
        guard page >= 512, page <= 65_536, page & (page - 1) == 0 else { return }
        var sum: (UInt32, UInt32) = (0, 0)
        func add(_ start: Int, _ count: Int) {
            for place in stride(from: start, to: start + count, by: 8) {
                let a = log.loadUnaligned(fromByteOffset: place, as: UInt32.self)
                let b = log.loadUnaligned(fromByteOffset: place + 4, as: UInt32.self)
                sum.0 = sum.0 &+ (isBig ? UInt32(bigEndian: a) : UInt32(littleEndian: a)) &+ sum.1
                sum.1 = sum.1 &+ (isBig ? UInt32(bigEndian: b) : UInt32(littleEndian: b)) &+ sum.0
            }
        }
        add(0, 24)
        guard Int(sum.0) == number(24), Int(sum.1) == number(28) else { return }

        var pending: [Int: Int] = [:], finished: [Int: Int] = [:], pages = 0, place = 32
        while place + 24 + page <= log.count {
            // Behind the newest ones lie those of before, with another mark.
            guard number(place + 8) == number(16), number(place + 12) == number(20) else { break }
            add(place, 8)
            add(place + 24, page)
            guard Int(sum.0) == number(place + 16), Int(sum.1) == number(place + 20) else { break }
            let index = number(place), size = number(place + 4)
            guard index > 0, index <= limit / page else { break }
            pending[index] = place + 24
            if size > 0 {
                guard size <= limit / page else { break }
                finished.merge(pending) { $1 }
                (pending, pages) = ([:], size)
            }
            place += 24 + page
        }
        guard pages > 0 else { return }
        image.resize(to: pages * page)
        for (index, source) in finished where index <= pages {
            (image.mutableBytes.baseAddress! + (index - 1) * page).copyMemory(from: log.baseAddress! + source, byteCount: page)
        }
    }
}
