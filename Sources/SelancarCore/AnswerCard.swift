import Foundation

/// A ready card for a result. AI said what stands on it, and Selancar draws it.
public struct AnswerCard: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable { case product, compare, choose, place, trip }

    public struct Fact: Equatable, Sendable {
        public var label: String
        public var value: String
        /// The page it is from. Nil when AI did not read one for it.
        public var source: URL?

        public init(_ label: String, _ value: String, source: URL? = nil) {
            (self.label, self.value, self.source) = (label, value, source)
        }
    }

    public struct Item: Equatable, Sendable {
        public var name: String
        public var source: URL?
        public var price: String
        /// When the page with the price was read.
        public var priceReadAt: Date?
        public var when: String
        public var note: String
        public var facts: [Fact]

        public init(
            _ name: String, source: URL? = nil, price: String = "", priceReadAt: Date? = nil, when: String = "",
            note: String = "", facts: [Fact] = []
        ) {
            (self.name, self.source, self.price, self.priceReadAt) = (name, source, price, priceReadAt)
            (self.when, self.note, self.facts) = (when, note, facts)
        }
    }

    public var id: String
    public var kind: Kind
    public var title: String
    public var items: [Item]
    /// All of it as words, for the clipboard.
    public var text: String
    /// What the person took from it.
    public var chosen: String?

    public init(id: String, kind: Kind, title: String, items: [Item], text: String = "", chosen: String? = nil) {
        (self.id, self.kind, self.title, self.items) = (id, kind, title, items)
        (self.text, self.chosen) = (text, chosen)
    }

    /// Every label once, in the order in which they come. The rows of a comparison.
    public var labels: [String] {
        var known: Set<String> = []
        return items.flatMap(\.facts).map(\.label).filter { known.insert($0).inserted }
    }
}
