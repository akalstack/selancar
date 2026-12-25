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

    public var displayName: String { name.isEmpty ? say("Profile") : name }
    public var letter: String { displayName.prefix(1).uppercased() }
}

/// There is always one.
public struct ProfileList: Equatable, Sendable, Codable {
    public private(set) var all: [Profile]
    /// Sites that always open in one profile, by their name.
    public private(set) var sites: [String: Profile.ID] = [:]

    /// The one Selancar started with, also after it was removed.
    private let original: Profile.ID

    public init() {
        let first = Profile(name: say("Personal"), color: .blue)
        all = [first]
        original = first.id
    }

    /// Where Chromium keeps the sites and extensions of a profile, in the folder "Chromium". The first one never gets
    /// another: Apple's list of browsers has its place.
    public func engineFolder(of id: Profile.ID) -> String {
        id == original ? "Default" : "Profile \(id.value.uuidString)"
    }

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

    /// To the place of another one. Shortcuts follow the order.
    public mutating func move(_ id: Profile.ID, to other: Profile.ID) {
        guard let from = all.firstIndex(where: { $0.id == id }), let to = all.firstIndex(where: { $0.id == other }) else {
            return
        }
        all.insert(all.remove(at: from), at: to)
    }

    /// The last one stays.
    /// - Returns: False when nothing was removed.
    @discardableResult
    public mutating func remove(_ id: Profile.ID) -> Bool {
        guard all.count > 1, let index = all.firstIndex(where: { $0.id == id }) else { return false }
        all.remove(at: index)
        sites = sites.filter { $0.value != id }
        return true
    }

    // MARK: Sites that belong to one

    /// The name a rule is about. Nil for what is no website.
    public static func site(of url: URL) -> String? {
        ["http", "https"].contains(url.scheme) && url.host() != nil ? url.siteName : nil
    }

    /// - Parameter id: Nil lets the site open wherever the person is.
    public mutating func setHome(of site: String, _ id: Profile.ID?) { sites[site] = id.flatMap { self[$0] == nil ? nil : $0 } }

    /// The profile an address the person opens belongs to, when that is another one.
    /// - Parameter page: The page the link is on. Who stays on a site stays in the profile.
    public func home(of url: URL, in id: Profile.ID, from page: URL? = nil) -> Profile? {
        guard let site = Self.site(of: url), let home = sites[site], home != id, page.flatMap(Self.site) != site,
            !Self.isSignIn(url)
        else { return nil }
        return self[home]
    }

    /// On the way to another site, which waits for the answer in this profile.
    private static func isSignIn(_ url: URL) -> Bool {
        let names: Set = ["redirect_uri", "redirect_url", "client_id", "samlrequest", "returnurl", "return_to", "continue", "wa"]
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return items.contains { names.contains($0.name.lowercased()) }
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let saved = try values.decode([Profile].self, forKey: .all)
        guard let first = saved.first else {
            self = ProfileList()
            return
        }
        all = saved
        original = try values.decodeIfPresent(Profile.ID.self, forKey: .original) ?? first.id
        sites = try values.decodeIfPresent([String: Profile.ID].self, forKey: .sites) ?? [:]
    }
}
