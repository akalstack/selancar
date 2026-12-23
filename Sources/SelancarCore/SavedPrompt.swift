import Foundation

/// What there was before skills. It is only read, to make a skill of it.
public struct SavedPrompt: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var text: String
    public var sites: [String]

    public init(id: String = UUID().uuidString, title: String, text: String, sites: [String] = []) {
        (self.id, self.title, self.text, self.sites) = (id, title, text, sites)
    }
}
