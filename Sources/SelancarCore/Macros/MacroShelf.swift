import Foundation

/// Every macro of a person. Which of them are on is up to each profile.
public struct MacroShelf: Codable, Equatable, Sendable {
    public private(set) var macros: [Macro] = []
    public init() {}

    public subscript(id: Macro.ID) -> Macro? { macros.first { $0.id == id } }

    public mutating func save(_ macro: Macro) {
        if let index = macros.firstIndex(where: { $0.id == macro.id }) { macros[index] = macro } else { macros.append(macro) }
    }
    public mutating func remove(_ id: Macro.ID) { macros.removeAll { $0.id == id } }
}

/// What a profile chose about them.
public struct MacroChoices: Codable, Equatable, Sendable {
    private var on: Set<Macro.ID> = []
    private var inPrivate: Set<Macro.ID> = []
    /// Sites where none runs for now.
    public private(set) var paused: Set<String> = []
    public init() {}

    public func isOn(_ id: Macro.ID) -> Bool { on.contains(id) }
    /// In a private window a macro only runs when that was turned on for it.
    public func runs(_ id: Macro.ID, inPrivate isPrivate: Bool) -> Bool {
        on.contains(id) && (!isPrivate || inPrivate.contains(id))
    }
    public func isInPrivate(_ id: Macro.ID) -> Bool { inPrivate.contains(id) }
    public func isPaused(_ url: URL?) -> Bool { url.map { paused.contains($0.siteName) } == true }

    public mutating func turn(_ id: Macro.ID, on isOn: Bool) { if isOn { on.insert(id) } else { on.remove(id) } }
    public mutating func setInPrivate(_ id: Macro.ID, _ isOn: Bool) {
        if isOn { inPrivate.insert(id) } else { inPrivate.remove(id) }
    }
    public mutating func pause(_ url: URL, _ isPaused: Bool) {
        if isPaused { paused.insert(url.siteName) } else { paused.remove(url.siteName) }
    }
    public mutating func forget(_ id: Macro.ID) {
        on.remove(id)
        inPrivate.remove(id)
    }
}

/// A macro in a file. Whoever opens one sees all of it first, and it is off until they turn it on.
public enum MacroFile {
    public static let mostBytes = 200_000
    private struct Content: Codable {
        var selancarMacro = 1
        var macro: Macro
    }

    public static func write(_ macro: Macro) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(Content(macro: macro))
    }

    /// - Returns: A new one that belongs to the person, or nil when it breaks a rule.
    public static func read(_ data: Data) -> Macro? {
        guard data.count <= mostBytes, var macro = try? JSONDecoder().decode(Content.self, from: data).macro else { return nil }
        macro.id = Macro.ID()
        macro.origin = .own
        macro.sites = macro.sites.map(Macro.site)
        macro.name = String(macro.name.prefix(80))
        // It cannot name macros of another Mac.
        guard macro.others.isEmpty, MacroRules.problem(of: macro, other: { _ in nil }) == nil else { return nil }
        return macro
    }
}
