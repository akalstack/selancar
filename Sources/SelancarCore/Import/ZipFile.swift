import Compression
import Foundation

/// Takes single files out of a zip file, in memory. Safari saves its data in one, together with passwords and cards: so
/// nothing is unpacked to the disk, and only what is asked for is opened.
struct ZipFile {
    struct Entry: Equatable {
        var name: String
        fileprivate var method: Int
        fileprivate var packed: Int
        fileprivate var size: Int
        fileprivate var start: Int
    }

    let entries: [Entry]
    private let data: Data
    /// A file that claims to be larger is not one that a browser saved.
    private static let limit = 1 << 30

    /// Nil when this is not a zip file.
    init?(_ data: Data) {
        // The list of files stands at the end, before a comment of up to 64 KB.
        guard data.count >= 22 else { return nil }
        let ending = Data([0x50, 0x4B, 5, 6])
        let from = max(data.startIndex, data.endIndex - 22 - 0xFFFF)
        guard let end = data.range(of: ending, options: .backwards, in: from..<data.endIndex)?.lowerBound,
            let count = data.number(end + 10, 2), var place = data.number(end + 16, 4)
        else { return nil }
        var entries: [Entry] = []
        for _ in 0..<count {
            guard data.number(place, 4) == 0x0201_4B50, let method = data.number(place + 10, 2),
                let packed = data.number(place + 20, 4), let size = data.number(place + 24, 4),
                let name = data.number(place + 28, 2), let extra = data.number(place + 30, 2),
                let comment = data.number(place + 32, 2), let start = data.number(place + 42, 4),
                let text = data.part(place + 46, name)
            else { return nil }
            entries.append(
                Entry(name: String(decoding: text, as: UTF8.self), method: method, packed: packed, size: size, start: start))
            place += 46 + name + extra + comment
        }
        self.entries = entries
        self.data = data
    }

    func content(of entry: Entry) -> Data? {
        guard data.number(entry.start, 4) == 0x0403_4B50, let name = data.number(entry.start + 26, 2),
            let extra = data.number(entry.start + 28, 2), let packed = data.part(entry.start + 30 + name + extra, entry.packed)
        else { return nil }
        switch entry.method {
        case 0: return Data(packed)
        case 8:
            guard entry.size > 0, !packed.isEmpty else { return Data() }
            guard entry.size <= Self.limit else { return nil }
            var result = Data(count: entry.size)
            let written = result.withUnsafeMutableBytes { target in
                packed.withUnsafeBytes { source in
                    // What Apple calls ZLIB is the bare method of zip files.
                    compression_decode_buffer(
                        target.bindMemory(to: UInt8.self).baseAddress!, target.count,
                        source.bindMemory(to: UInt8.self).baseAddress!, source.count, nil, COMPRESSION_ZLIB)
                }
            }
            return written == entry.size ? result : nil
        default: return nil
        }
    }
}

extension Data {
    fileprivate func part(_ start: Int, _ count: Int) -> Data? {
        guard start >= 0, count >= 0, start <= self.count - count else { return nil }
        return self[startIndex + start..<startIndex + start + count]
    }

    /// The smallest byte comes first.
    fileprivate func number(_ start: Int, _ count: Int) -> Int? {
        part(start, count).map { $0.reversed().reduce(0) { $0 << 8 | Int($1) } }
    }
}
