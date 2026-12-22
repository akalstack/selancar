import Foundation

/// Work, personal or another part of life, each with its own sites, history, bookmarks and tabs.
public struct Profile: Identifiable, Equatable, Sendable, Codable {
    public struct ID: Hashable, Sendable, Codable {
        /// The engine keeps the data of sites under this.
        public let value: UUID
        public init(_ value: UUID = UUID()) { self.value = value }
    }

    public let id: ID
    public var name: String
    public var color: TabGroup.Color

    public init(id: ID = ID(), name: String, color: TabGroup.Color) {
        self.id = id
        self.name = name
        self.color = color
    }

    public var displayName: String { name.isEmpty ? "Profile" : name }
    public var letter: String { displayName.prefix(1).uppercased() }
}

/// There is always one.
public struct ProfileList: Equatable, Sendable, Codable {
    public private(set) var all: [Profile]

    public init() { all = [Profile(name: "Personal", color: .blue)] }

    public var first: Profile { all[0] }
    public subscript(id: Profile.ID) -> Profile? { all.first { $0.id == id } }

    @discardableResult
    public mutating func add(name: String) -> Profile {
        let used = all.map(\.color)
        let color =
            TabGroup.Color.allCases.first { !used.contains($0) }
            ?? TabGroup.Color.allCases[all.count % TabGroup.Color.allCases.count]
        let profile = Profile(name: name.trimmingCharacters(in: .whitespacesAndNewlines), color: color)
        all.append(profile)
        return profile
    }

    public mutating func update(_ profile: Profile) {
        if let index = all.firstIndex(where: { $0.id == profile.id }) { all[index] = profile }
    }

    /// The last one stays.
    /// - Returns: False when nothing was removed.
    @discardableResult
    public mutating func remove(_ id: Profile.ID) -> Bool {
        guard all.count > 1, let index = all.firstIndex(where: { $0.id == id }) else { return false }
        all.remove(at: index)
        return true
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        all = try values.decode([Profile].self, forKey: .all)
        if all.isEmpty { self = ProfileList() }
    }
}
