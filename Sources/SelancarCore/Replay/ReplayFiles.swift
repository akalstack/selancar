import Foundation

/// One step as Replay keeps it. Its words, its site and the cards are in the chat already, so here is only what a chat
/// does not have.
public struct ReplayStep: Codable, Equatable, Sendable {
    /// The step of the chat.
    public var id: String
    /// The name of its picture. Nil when none could be kept, or when it is too old.
    public var picture: String?
    /// Where AI pressed or typed, as parts of the picture from its upper left corner.
    public var mark: CGRect?
    /// The page after a step that changed it. Nil when it looked the same.
    public var after: String?
    /// The covered parts of the picture. Wide enough that nobody can tell from them how long a hidden word is.
    public var covers: [CGRect]?
    /// How far the page was scrolled since the picture before, in heights of the picture. Nil when it is another page.
    public var moved: Double?
    /// Why there is no picture.
    public var missing: Missing?
    /// The same step for a macro. Nil when it cannot be one.
    public var acts: [Act]?
    /// What the person wrote down about it.
    public var note: String?

    public enum Missing: String, Codable, Error, Sendable {
        /// The page kept moving, so nobody could say where its private parts were.
        case moving
        /// The page did not say what is private, or not in time.
        case silent
        /// AI may not look at this page.
        case closed
    }

    public struct Act: Codable, Equatable, Sendable {
        public var act: MacroAct
        public var site: String
        public var isPersonal: Bool
        public init(_ did: MacroHabits.Did) { (act, site, isPersonal) = (did.act, did.site, did.isPersonal) }
        public var did: MacroHabits.Did { .init(act, on: site, isPersonal: isPersonal) }
        /// It has words in it that somebody put into a field.
        public var writes: Bool {
            switch act {
            case .type, .choose: true
            default: false
            }
        }
    }

    public var pictures: [String] { [picture, after].compactMap(\.self) }

    public init(id: String, picture: String? = nil, mark: CGRect? = nil, acts: [Act]? = nil, note: String? = nil) {
        (self.id, self.picture, self.mark, self.acts, self.note) = (id, picture, mark, acts, note)
    }
}

/// The pictures of what AI did, on this Mac only: one folder for each profile and in it one for each chat. Nobody else on
/// the Mac can read them, and no backup takes them along.
public actor ReplayFiles {
    public static let days = 14
    public static let most = 200_000_000

    public nonisolated let folder: URL
    private let most: Int
    private var known: [String: [ReplayStep]] = [:]

    public init(folder: URL, most: Int = ReplayFiles.most) { (self.folder, self.most) = (folder, most) }

    /// Names come from the core and are never a way out of the folder.
    private func place(_ profile: String, _ chat: String) -> URL? {
        guard Self.isName(profile), Self.isName(chat) else { return nil }
        return folder.appending(path: profile).appending(path: chat)
    }

    private static func isName(_ text: String) -> Bool {
        !text.isEmpty && text.count < 100
            && text.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" }
    }

    // MARK: Reading

    public func steps(of chat: String, in profile: String) -> [ReplayStep] {
        guard let place = place(profile, chat) else { return [] }
        if let known = known[place.path] { return known }
        let data = try? Data(contentsOf: place.appending(path: "steps.json"))
        let steps = data.flatMap { try? JSONDecoder().decode([ReplayStep].self, from: $0) } ?? []
        known[place.path] = steps
        return steps
    }

    public func picture(_ name: String, of chat: String, in profile: String) -> Data? {
        guard let place = place(profile, chat), Self.isName(name) else { return nil }
        return file(of: name, in: place).flatMap { try? Data(contentsOf: $0) }
    }

    /// Together, in bytes.
    public func size() -> Int { all().reduce(0) { $0 + $1.size } }

    // MARK: Keeping

    /// - Parameters:
    ///   - picture: Finished, with everything private painted over.
    ///   - after: The page after the step, finished too.
    public func keep(
        _ step: ReplayStep, _ picture: Data?, after: Data? = nil, of chat: String, in profile: String
    ) {
        guard let place = place(profile, chat) else { return }
        var steps = steps(of: chat, in: profile), step = step
        // Many steps leave the page as it was. The same picture is kept once.
        let last = steps.last.flatMap { $0.after ?? $0.picture }
        step.picture = picture.flatMap { write($0, in: place, orUse: last) }
        step.after = after.flatMap { write($0, in: place, orUse: step.picture) }
        if step.after == step.picture { step.after = nil }
        if step.picture != nil { step.missing = nil }
        if let index = steps.firstIndex(where: { $0.id == step.id }) {
            // The same step once more, such as after a test for people.
            let old = steps[index]
            if step.picture == nil {
                (step.picture, step.mark, step.covers, step.moved) = (old.picture, old.mark, old.covers, old.moved)
                if step.after == nil { step.after = old.after }
                if step.picture != nil { step.missing = nil }
            }
            step.note = old.note
            steps[index] = step
            let used = Set(steps.flatMap(\.pictures))
            for name in old.pictures where !used.contains(name) { remove(name, in: place) }
        } else {
            steps.append(step)
        }
        save(steps, in: place)
    }

    /// - Returns: The name of the picture, or of the one that is the same.
    private func write(_ picture: Data, in place: URL, orUse last: String?) -> String? {
        if let last, let file = file(of: last, in: place), (try? Data(contentsOf: file)) == picture { return last }
        let name = UUID().uuidString
        do {
            try make(place)
            let isSmall = picture.dropFirst(4).starts(with: Data("ftyp".utf8))
            let file = place.appending(path: name + (isSmall ? ".heic" : ".jpg"))
            try picture.write(to: file, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            return name
        } catch { return nil }
    }

    private static let kinds = ["heic", "jpg"]

    private func file(of name: String, in place: URL) -> URL? {
        Self.kinds.map { place.appending(path: "\(name).\($0)") }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    public func note(_ text: String?, on step: String, of chat: String, in profile: String) {
        guard let place = place(profile, chat) else { return }
        var steps = steps(of: chat, in: profile)
        if !steps.contains(where: { $0.id == step }) { steps.append(ReplayStep(id: step)) }
        for index in steps.indices where steps[index].id == step { steps[index].note = text }
        save(steps, in: place)
    }

    // MARK: Removing

    public func remove(chat: String, in profile: String) {
        guard let place = place(profile, chat) else { return }
        known[place.path] = nil
        try? FileManager.default.removeItem(at: place)
    }

    public func remove(profile: String) {
        guard Self.isName(profile) else { return }
        let place = folder.appending(path: profile)
        known = known.filter { !$0.key.hasPrefix(place.path + "/") }
        try? FileManager.default.removeItem(at: place)
    }

    /// Every picture of every profile. What the person wrote down goes too.
    public func removeAll() {
        known = [:]
        try? FileManager.default.removeItem(at: folder)
    }

    /// Pictures that are too old, and then the oldest until the rest is small enough.
    /// - Parameter chats: Those that still exist, by profile. Folders of others are left behind by a crash.
    public func tidy(now: Date, chats: [String: Set<String>] = [:]) {
        for (profile, ids) in chats where Self.isName(profile) {
            for name in names(in: folder.appending(path: profile)) where !ids.contains(name) { remove(chat: name, in: profile) }
        }
        let oldest = now.addingTimeInterval(-Double(Self.days) * 86_400)
        var all = all().sorted { $0.date < $1.date }, size = all.reduce(0) { $0 + $1.size }
        while let first = all.first, first.date < oldest || size > most {
            all.removeFirst()
            size -= first.size
            try? FileManager.default.removeItem(at: first.file)
        }
        // What has no picture and no words any more is of no use.
        for profile in names(in: folder) {
            for chat in names(in: folder.appending(path: profile)) {
                let place = folder.appending(path: profile).appending(path: chat)
                let left = Set(names(in: place))
                guard !left.contains(where: { name in Self.kinds.contains { name.hasSuffix("." + $0) } }) else { continue }
                let steps = steps(of: chat, in: profile)
                if steps.allSatisfy({ $0.note == nil }) { remove(chat: chat, in: profile) }
            }
        }
    }

    private func names(in place: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: place.path)) ?? []).filter { !$0.hasPrefix(".") }
    }

    private func all() -> [(file: URL, size: Int, date: Date)] {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { return [] }
        return files.compactMap { item in
            guard let file = item as? URL, Self.kinds.contains(file.pathExtension),
                let facts = try? file.resourceValues(forKeys: Set(keys))
            else { return nil }
            return (file, facts.fileSize ?? 0, facts.contentModificationDate ?? .distantPast)
        }
    }

    private func make(_ place: URL) throws {
        try FileManager.default.createDirectory(
            at: place, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var root = folder, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? root.setResourceValues(values)
    }

    private func remove(_ picture: String, in place: URL) {
        for kind in Self.kinds { try? FileManager.default.removeItem(at: place.appending(path: "\(picture).\(kind)")) }
    }

    private func save(_ steps: [ReplayStep], in place: URL) {
        known[place.path] = steps
        guard let data = try? JSONEncoder().encode(steps) else { return }
        try? make(place)
        let file = place.appending(path: "steps.json")
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
