import Foundation

/// Writes a file with secrets so that nobody else can read it at any moment, and so that a failure leaves nothing: neither a
/// half of it, nor a hole where another file was.
public struct PrivateFile: Sendable {
    public enum Problem: Error, Equatable { case isFull, notPossible }

    /// Where the unfinished ones are noted, for the next start.
    private let notes: URL

    public init(notes: URL) { self.notes = notes }

    /// An unfinished one. Its numbers say later whether it is still the same file.
    struct Note: Codable, Equatable {
        var path: String
        var device: Int64
        var number: UInt64
    }

    /// - Parameter step: For tests: is told each part that is about to be written.
    public func write(_ data: Data, to target: URL, step: (Int) throws -> Void = { _ in }) throws(Problem) {
        let name = ".\(target.lastPathComponent.prefix(100)).\(UUID().uuidString)"
        let new = target.deletingLastPathComponent().appending(path: name).path
        let file = open(new, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw Self.problem(errno) }
        var isOpen = true, isDone = false
        defer {
            if isOpen { close(file) }
            if !isDone { unlink(new) }
            forget(new)
        }
        var about = stat()
        guard fstat(file, &about) == 0 else { throw Self.problem(errno) }
        remember(Note(path: new, device: Int64(about.st_dev), number: UInt64(about.st_ino)))
        var from = 0
        while from < data.count {
            do { try step(from) } catch { throw .isFull }
            let end = min(from + 65_536, data.count)
            let count = data[data.startIndex + from..<data.startIndex + end].withUnsafeBytes {
                Darwin.write(file, $0.baseAddress, $0.count)
            }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { throw Self.problem(errno) }
            from += count
        }
        guard fsync(file) == 0 else { throw Self.problem(errno) }
        isOpen = false
        // Some disks say only now that there was no room.
        guard close(file) == 0, rename(new, target.path) == 0 else { throw Self.problem(errno) }
        isDone = true
    }

    /// Removes what the end of Selancar or of the Mac left in the middle.
    public func cleanUp() {
        for note in all {
            var about = stat()
            if lstat(note.path, &about) == 0, about.st_mode & S_IFMT == S_IFREG, Int64(about.st_dev) == note.device,
                UInt64(about.st_ino) == note.number
            {
                unlink(note.path)
            }
        }
        try? FileManager.default.removeItem(at: notes)
    }

    var all: [Note] {
        (try? Data(contentsOf: notes)).flatMap { try? JSONDecoder().decode([Note].self, from: $0) } ?? []
    }

    private func remember(_ note: Note) { save(all + [note]) }
    private func forget(_ path: String) { save(all.filter { $0.path != path }) }
    private func save(_ list: [Note]) {
        if list.isEmpty { return (try? FileManager.default.removeItem(at: notes)) ?? () }
        try? JSONEncoder().encode(list).write(to: notes, options: .atomic)
    }

    private static func problem(_ number: Int32) -> Problem { number == ENOSPC || number == EDQUOT ? .isFull : .notPossible }
}
