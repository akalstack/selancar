import Foundation

/// An address with a phone and an email, for forms.
public struct SavedAddress: Identifiable, Equatable, Codable, Sendable {
    /// Nil for a new one.
    public var id: String?
    public var name = "", company = "", street = "", postal = "", city = "", state = "", phone = "", email = ""
    /// Two letters, such as "ID".
    public var country = ""
    public init() {}

    /// Such as "Ann Reef" and "1 Harbor Road, 12345 Tidetown".
    public var title: String { [name, company, email, phone].first { !$0.isEmpty } ?? place }
    public var place: String {
        let town = [postal, city].filter { !$0.isEmpty }.joined(separator: " ")
        return [street.replacing("\n", with: ", "), town].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// A payment card. Its number goes in once and never comes back, and the code on the back is never kept.
public struct SavedCard: Identifiable, Equatable, Codable, Sendable {
    public var id: String?
    /// Its kind and the last four digits.
    public var title = ""
    public var holder = ""
    public var month = 1
    public var year = 0
    public init() {}
}

public struct SavedForms: Equatable, Codable, Sendable {
    public var addresses: [SavedAddress] = []
    public var cards: [SavedCard] = []
    public init() {}
}

/// The person sent a form with something that is not saved yet.
public struct FormQuestion: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable { case address, card }
    public let id: UInt64
    public let kind: Kind
    public let isUpdate: Bool
    /// What would be saved. Of a card only its kind, the last digits and the date.
    public let lines: [String]
    public init(id: UInt64, kind: Kind, isUpdate: Bool, lines: [String]) {
        (self.id, self.kind, self.isUpdate, self.lines) = (id, kind, isUpdate, lines)
    }
}

/// The addresses and cards of one profile. AI gets none of this and answers none of its questions.
public protocol FormEngine: AnyObject {
    func savedForms() async throws(PageControlError) -> SavedForms
    func save(_ address: SavedAddress) async throws(PageControlError)
    /// - Parameter number: Nil for a card that is saved already.
    func save(_ card: SavedCard, number: Secret?) async throws(PageControlError)
    func deleteForm(_ id: String)
}

/// A page whose engine asks to save them.
public protocol FormPage: PageEngine {
    func reply(_ yes: Bool, to question: FormQuestion.ID)
}
