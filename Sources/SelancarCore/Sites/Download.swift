import Foundation

/// A file that is coming from the web, or came.
public struct Download: Identifiable, Equatable, Sendable, Codable {
    public enum State: Equatable, Sendable, Codable {
        case running, done, cancelled
        case failed(String)
    }

    public let id: UUID
    public var name: String
    /// Where it comes from.
    public var source: URL?
    /// Nil until its place is chosen.
    public var file: URL?
    public var received: Int64 = 0
    /// Nil when the site does not say.
    public var total: Int64?
    public var state = State.running
    public var started: Date
    /// The rest is true only while its engine has it, and is not saved.
    public var isPaused = false
    /// The engine keeps it from being opened until the person says yes.
    public var danger: Danger?
    /// It failed, and can go on from there.
    public var canResume = false

    public enum Danger: String, Sendable {
        case unusual, insecure, harmful

        /// What the person reads before they decide.
        public var warning: String {
            switch self {
            case .unusual: say("A file of this kind can change your Mac. Keep it only if you trust the site.")
            case .insecure: say("It came without encryption, so somebody could have changed it on the way.")
            case .harmful: say("This file is known to be dangerous.")
            }
        }
    }

    private enum CodingKeys: CodingKey { case id, name, source, file, received, total, state, started }

    public init(name: String, source: URL?, file: URL? = nil, started: Date = .now) {
        id = UUID()
        self.name = name
        self.source = source
        self.file = file
        self.started = started
    }

    public var isRunning: Bool { state == .running }
    /// 0 to 1. Nil when nobody knows how much there is.
    public var progress: Double? {
        guard let total, total > 0 else { return nil }
        return min(1, Double(received) / Double(total))
    }

    public var detail: String {
        let site = source?.siteName
        switch state {
        case .running where danger != nil: return say("Waiting for your answer")
        case .running:
            let received = received.formatted(.byteCount(style: .file))
            let amount = total.map { say("\(received) of \($0.formatted(.byteCount(style: .file)))") } ?? received
            return isPaused ? say("Paused, \(amount)") : amount
        case .done:
            return [received > 0 ? received.formatted(.byteCount(style: .file)) : nil, site].compactMap { $0 }.joined(
                separator: ", ")
        case .cancelled: return say("Stopped")
        case .failed(let reason): return reason
        }
    }
}

/// Newest first.
public struct Downloads: Equatable, Sendable, Codable {
    public private(set) var all: [Download] = []
    private static let limit = 300

    public init() {}

    public subscript(id: UUID) -> Download? { all.first { $0.id == id } }
    public var running: [Download] { all.filter(\.isRunning) }
    /// Those that wait for a yes or no.
    public var held: [Download] { all.filter { $0.isRunning && $0.danger != nil } }

    /// Of everything that is running. Nil when nothing is, or when nobody knows how much there is.
    public var progress: Double? {
        let known = running.compactMap(\.progress)
        return known.isEmpty ? nil : known.reduce(0, +) / Double(known.count)
    }

    public mutating func add(_ download: Download) {
        all.insert(download, at: 0)
        if all.count > Self.limit, let old = all.lastIndex(where: { !$0.isRunning }) { all.remove(at: old) }
    }

    public mutating func update(_ id: UUID, _ body: (inout Download) -> Void) {
        if let index = all.firstIndex(where: { $0.id == id }) { body(&all[index]) }
    }

    /// Only from the list. The files stay.
    public mutating func remove(_ ids: Set<UUID>) { all.removeAll { ids.contains($0.id) && !$0.isRunning } }
    public mutating func removeFinished(since start: Date? = nil) {
        all.removeAll { !$0.isRunning && $0.started >= start ?? .distantPast }
    }

    /// After a restart nothing is running any more.
    public mutating func endAll() {
        for index in all.indices where all[index].isRunning { all[index].state = .failed(say("Stopped when Selancar closed")) }
    }

    // MARK: Names

    /// A name that cannot leave its folder and is not hidden, whatever the site says.
    public static func safeName(_ name: String) -> String {
        var name = String(
            name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && !Self.tricks.contains($0) }
        )
        .replacing("/", with: "-").replacing(":", with: "-").trimmingCharacters(in: .whitespaces)
        while name.hasPrefix(".") { name.removeFirst() }
        // Longer names cannot be written. The ending is kept.
        while name.utf8.count > 230 {
            let ending = (name as NSString).pathExtension
            let stem = (name as NSString).deletingPathExtension
            guard !stem.isEmpty, ending.utf8.count < 20 else { name.removeLast(); continue }
            name = String(stem.dropLast()) + (ending.isEmpty ? "" : "." + ending)
        }
        return name.isEmpty ? say("Download") : name
    }

    /// They turn text around, so "exe.jpg" can be made of "gpj.exe".
    private static let tricks = CharacterSet(
        charactersIn: "\u{200E}\u{200F}\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}\u{2066}\u{2067}\u{2068}\u{2069}")

    /// "photo.jpg", "photo 2.jpg" when that is taken, and so on.
    public static func freeName(_ name: String, isTaken: (String) -> Bool) -> String {
        let name = safeName(name)
        guard isTaken(name) else { return name }
        // Both parts of "backup.tar.gz" are the ending.
        let ending = name.lowercased().hasSuffix(".tar.gz") ? "tar.gz" : (name as NSString).pathExtension
        let stem = ending.isEmpty ? name : String(name.dropLast(ending.count + 1))
        for number in 2... {
            let next = "\(stem) \(number)" + (ending.isEmpty ? "" : ".\(ending)")
            if !isTaken(next) { return next }
        }
        return name
    }
}
