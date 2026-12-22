import CoreGraphics
import Foundation
import ImageIO

/// What sleeping tabs leave behind: where each page was, and a picture of it. One folder for each profile.
public actor PageArchive {
    private let folder: URL?
    /// Private windows keep it here, and nowhere else.
    private var memory: [String: Data] = [:]

    public init(folder: URL?) { self.folder = folder }

    private func file(_ id: TabID, _ kind: String) -> String { "\(id.fileName).\(kind)" }

    private func write(_ data: Data, _ name: String) {
        guard let folder else { return memory[name] = data }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appending(path: name), options: .atomic)
    }

    private func read(_ name: String) -> Data? {
        guard let folder else { return memory[name] }
        return try? Data(contentsOf: folder.appending(path: name))
    }

    private func delete(_ name: String) {
        memory[name] = nil
        if let folder { try? FileManager.default.removeItem(at: folder.appending(path: name)) }
    }

    public func keep(state: Data, of id: TabID) { write(state, file(id, "state")) }

    /// Every tab that has one. Read once at the start.
    public func states(of ids: [TabID]) -> [TabID: Data] {
        ids.reduce(into: [:]) { $0[$1] = read(file($1, "state")) }
    }

    /// Small enough for a hundred of them, and good enough for the moment until the page is there.
    public func keep(picture: CGImage, of id: TabID) {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(target, picture, [kCGImageDestinationLossyCompressionQuality: 0.6] as CFDictionary)
        if CGImageDestinationFinalize(target) { write(data as Data, file(id, "jpg")) }
    }

    /// Decoded here, so showing it costs the main thread nothing.
    public func picture(of id: TabID) -> CGImage? {
        guard let data = read(file(id, "jpg")), let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    public func forget(_ ids: [TabID]) {
        for id in ids {
            delete(file(id, "state"))
            delete(file(id, "jpg"))
        }
    }

    /// Tabs that are gone since the last start.
    public func forgetAll(except ids: Set<TabID>) {
        let kept = Set(ids.map(\.fileName))
        for name in memory.keys where !kept.contains(String(name.prefix(36))) { memory[name] = nil }
        guard let folder, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        for name in names where !kept.contains(String(name.prefix(36))) {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }
}

/// Small files by name, such as the icons of sites. The names are not readable, because they would tell where someone was.
public actor DataShelf {
    private let folder: URL?
    public init(folder: URL?) { self.folder = folder }

    private func file(_ name: String) -> URL? { folder?.appending(path: name.fingerprint) }

    public func data(_ name: String) -> Data? { file(name).flatMap { try? Data(contentsOf: $0) } }

    public func keep(_ data: Data, _ name: String) {
        guard let folder, let file = file(name) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    public func removeAll() { if let folder { try? FileManager.default.removeItem(at: folder) } }
}
