import Foundation

/// The open tabs of Chrome. It writes every change of a window behind the last one, so reading the file is playing
/// all of them again.
///
/// The file begins with "SNSS" and a version. Each change is its length, a number for its kind, and its values.
struct ChromiumSession {
    var tabs: [ImportedData.Tab] = []
    var groups: [Int: ImportedData.Group] = [:]

    init() {}

    private struct Tab {
        var window: Int32 = 0
        var place: Int32 = 0
        var pages: [Int32: (url: String, title: String)] = [:]
        var current: Int32?
        var isPinned = false
        var group: Token?
    }

    private struct Token: Hashable { var high: UInt64, low: UInt64 }

    /// Nil when this is not such a file, or a version whose content is locked.
    init?(_ data: Data) {
        var file = Reader(data)
        guard file.bytes(4) == Data("SNSS".utf8), let version = file.int32(), version == 1 || version == 3 else { return nil }
        var tabs: [Int32: Tab] = [:], selected: [Int32: Int32] = [:], looks: [Token: ImportedData.Group] = [:]
        var order: [Int32] = [], closed: Set<Int32> = []

        while let length = file.uint16(), length > 0, let kind = file.uint8(), let body = file.bytes(Int(length) - 1) {
            var values = Reader(body)
            switch kind {
            case 0:
                guard let window = values.int32(), let tab = values.int32() else { continue }
                tabs[tab, default: Tab()].window = window
                if !order.contains(window) { order.append(window) }
            case 2:
                guard let tab = values.int32(), let place = values.int32() else { continue }
                tabs[tab, default: Tab()].place = place
            case 6:
                // This one says its length again.
                _ = values.int32()
                guard let tab = values.int32(), let index = values.int32(), let url = values.text8(), let title = values.text16()
                else {
                    continue
                }
                tabs[tab, default: Tab()].pages[index] = (url, title)
            case 7:
                guard let tab = values.int32(), let index = values.int32() else { continue }
                tabs[tab, default: Tab()].current = index
            case 8:
                guard let window = values.int32(), let place = values.int32() else { continue }
                selected[window] = place
            case 12:
                guard let tab = values.int32(), let isPinned = values.uint8() else { continue }
                tabs[tab, default: Tab()].isPinned = isPinned != 0
            case 16:
                if let tab = values.int32() { tabs[tab] = nil }
            case 17:
                if let window = values.int32() { closed.insert(window) }
            case 25:
                guard let tab = values.int32(), values.skip(4), let high = values.uint64(), let low = values.uint64(),
                    let hasGroup = values.uint8()
                else { continue }
                tabs[tab, default: Tab()].group = hasGroup != 0 ? Token(high: high, low: low) : nil
            case 27:
                _ = values.int32()
                guard let high = values.uint64(), let low = values.uint64(), let name = values.text16(),
                    let color = values.int32()
                else { continue }
                looks[Token(high: high, low: low)] = .init(name: name, color: Self.color(color))
            default: continue
            }
        }

        var numbers: [Token: Int] = [:]
        let open = tabs.values.filter { !closed.contains($0.window) }.sorted { a, b in
            let windows = (order.firstIndex(of: a.window) ?? .max, order.firstIndex(of: b.window) ?? .max)
            return windows.0 != windows.1 ? windows.0 < windows.1 : a.place < b.place
        }
        for tab in open {
            guard let page = tab.current.flatMap({ tab.pages[$0] }) ?? tab.pages.max(by: { $0.key < $1.key })?.value,
                let url = URL(string: page.url), History.remembers(url)
            else { continue }
            var group: Int?
            if let token = tab.group {
                group = numbers[token] ?? numbers.count + 1
                numbers[token] = group
                groups[group!] = looks[token]
            }
            self.tabs.append(
                .init(
                    url: url, title: page.title, isPinned: tab.isPinned, group: group,
                    isActive: tab.window == order.last && selected[tab.window] == tab.place))
        }
    }

    /// Chrome's nine colors, in its order.
    private static func color(_ number: Int32) -> TabGroup.Color {
        let colors: [TabGroup.Color] = [.grey, .blue, .pink, .yellow, .green, .pink, .purple, .teal, .orange]
        return colors.indices.contains(Int(number)) ? colors[Int(number)] : .grey
    }
}

/// Goes through bytes from front to back. Everything is nil at the end instead of reading past it.
private struct Reader {
    private let data: Data
    private var place: Int

    init(_ data: Data) {
        self.data = data
        place = data.startIndex
    }

    mutating func bytes(_ count: Int) -> Data? {
        guard count >= 0, data.endIndex - place >= count else { return nil }
        defer { place += count }
        return data[place..<place + count]
    }

    mutating func skip(_ count: Int) -> Bool { bytes(count) != nil }

    /// Chrome fills up to four bytes behind every text.
    private mutating func padded(_ count: Int) -> Data? {
        guard let bytes = bytes(count) else { return nil }
        _ = self.bytes((4 - count % 4) % 4)
        return bytes
    }

    private mutating func number<Value: FixedWidthInteger>(_ type: Value.Type) -> Value? {
        bytes(MemoryLayout<Value>.size).map { $0.reversed().reduce(0) { $0 << 8 | Value(truncatingIfNeeded: $1) } }
    }

    mutating func uint8() -> UInt8? { bytes(1)?.first }
    mutating func uint16() -> UInt16? { number(UInt16.self) }
    mutating func int32() -> Int32? { number(UInt32.self).map(Int32.init(bitPattern:)) }
    mutating func uint64() -> UInt64? { number(UInt64.self) }
    mutating func text8() -> String? { int32().flatMap { padded(Int($0)) }.map { String(decoding: $0, as: UTF8.self) } }
    mutating func text16() -> String? {
        guard let count = int32(), count >= 0, let data = padded(Int(count) * 2) else { return nil }
        let bytes = Array(data)
        return String(
            decoding: stride(from: 0, to: bytes.count, by: 2).map { UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8 },
            as: UTF16.self)
    }
}
