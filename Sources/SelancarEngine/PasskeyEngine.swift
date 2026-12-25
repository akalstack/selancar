/// A passkey that the engine keeps in the Keychain of this Mac. Its key never leaves the Mac, and nobody here sees it.
public struct Passkey: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    /// Such as "example.com".
    public let site: String
    /// What the site calls the account, or what the person made of it.
    public var name: String
    public let display: String
    public init(id: String, site: String, name: String, display: String = "") {
        (self.id, self.site, self.name, self.display) = (id, site, name, display)
    }

    public var label: String { name.isEmpty ? display : name }
}

public struct SavedPasskeys: Equatable, Codable, Sendable {
    /// Whether this build has a part of the Keychain for them. macOS gives it only to one with our signature.
    public var hasPlace = false
    /// Also those that are not in the list, because a site finds them only by their number.
    public var count = 0
    public var passkeys: [Passkey] = []
    public init() {}
}

/// An engine that keeps passkeys, each profile its own.
public protocol PasskeyEngine: AnyObject {
    func savedPasskeys() async throws(PageControlError) -> SavedPasskeys
    func renamePasskey(_ id: Passkey.ID, to name: String) async throws(PageControlError)
    func deletePasskey(_ id: Passkey.ID) async throws(PageControlError)
    /// Before the profile goes: nobody finds them again without it.
    func deletePasskeys() async throws(PageControlError)
}
