/// The extensions in the toolbar: the few the person keeps there, and one button at the end with the list of all.
public struct ExtensionRow<Item: Identifiable> {
    /// More would push the address away.
    public static var most: Int { KeptExtensions.most }

    public let shown: [Item]
    /// The rest is only in the list.
    public let rest: [Item]

    /// - Parameters:
    ///   - kept: In the order the person gave them.
    ///   - places: How many buttons fit, with the one of the list.
    public init(_ items: [Item], kept: [Item.ID], places: Int) {
        shown = Array(Self.wanted(items, kept).prefix(max(0, places - 1)))
        let ids = Set(shown.map(\.id))
        rest = places > 0 ? items.filter { !ids.contains($0.id) } : []
    }

    private static func wanted(_ items: [Item], _ kept: [Item.ID]) -> [Item] {
        Array(kept.compactMap { id in items.first { $0.id == id } }.prefix(most))
    }

    /// The buttons it would like to have. None without an extension.
    public static func places(for items: [Item], kept: [Item.ID]) -> Int {
        items.isEmpty ? 0 : wanted(items, kept).count + 1
    }
}

/// Which extensions the person keeps in the toolbar.
public struct KeptExtensions: Codable, Equatable, Sendable {
    public static let most = 3
    /// Before there was one button for all, every extension stood outside but these.
    private var hidden: Set<String> = []
    /// Nil until it is known whether there were some before.
    private var kept: [String]?

    public init() {}

    public var ids: [String] { kept ?? [] }
    public var isSettled: Bool { kept != nil }
    public var isFull: Bool { ids.count >= Self.most }

    public func contains(_ id: String) -> Bool { ids.contains(id) }

    /// Whoever had extensions already keeps the first three of those they saw. Everybody else begins with none.
    public mutating func settle(before ids: [String]) {
        guard kept == nil else { return }
        kept = Array(ids.filter { !hidden.contains($0) }.prefix(Self.most))
        hidden = []
    }

    /// - Returns: False when there is no place left.
    @discardableResult
    public mutating func set(_ id: String, isKept: Bool) -> Bool {
        var next = ids.filter { $0 != id }
        if isKept {
            guard next.count < Self.most else { return false }
            guard !contains(id) else { return true }
            next.append(id)
        }
        kept = next
        return true
    }

    /// One place or several to the side.
    public mutating func move(_ id: String, by steps: Int) {
        var next = ids
        guard let place = next.firstIndex(of: id) else { return }
        next.remove(at: place)
        next.insert(id, at: min(max(place + steps, 0), next.count))
        kept = next
    }
}

/// The icons in the head of the panel. The one that is open is always among them.
public struct PanelSwitch<ID: Hashable> {
    public let shown: [ID]
    /// In a menu at the end.
    public let rest: [ID]

    /// - Parameter places: With the one of the menu.
    public init(_ ids: [ID], open: ID?, places: Int) {
        guard ids.count > places else {
            (shown, rest) = (ids, [])
            return
        }
        var first = Array(ids.prefix(max(0, places - 1)))
        if let open, ids.contains(open), !first.contains(open), !first.isEmpty { first[first.count - 1] = open }
        shown = first
        rest = ids.filter { !first.contains($0) }
    }
}

public enum PasswordExtensions {
    /// Extensions from the Chrome Web Store that keep passwords.
    private static let known: Set<String> = [
        "nngceckbapebfimnlniiiahkandclblb",  // Bitwarden
        "aeblfdkhhhdcdjpifhhbdiojplfjncoa",  // 1Password
        "hdokiejnpimakedhajhdlcegeplioahd",  // LastPass
        "fdjamakpfbbddfjaooikfcpapjohcfmg",  // Dashlane
        "ghmbeldphafepmbegfdlkpapadhbakde",  // Proton Pass
        "eiaeiblijfjekdanodkjadfinkhbfgcd",  // NordPass
        "bfogiafebfohielmmehodmfbbebbbpei",  // Keeper
        "kmcfomidfpdkfieipokbalgegidffkal",  // Enpass
        "oboonakemofpalcgghocfoadofidjkkk",  // KeePassXC
        "pnlccmojcmeohlpggmfnbbiapkmbliob",  // RoboForm
        "pejdijmoenmkgeppbflobdenhhabjlaj",  // iCloud Passwords
    ]

    public static func contains(_ id: String) -> Bool { known.contains(id) }
}

extension Shortcut {
    /// As a manifest writes it: "Command+Shift+Y". Nil when extensions cannot have these keys.
    public var extensionKeys: String? {
        let names = [
            "left": "Left", "right": "Right", "up": "Up", "down": "Down", "home": "Home", "end": "End", "pageup": "PageUp",
            "pagedown": "PageDown", "space": "Space", ",": "Comma", ".": "Period",
        ]
        let isPlain = key.count == 1 && key.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        guard !modifiers.isDisjoint(with: [.command, .control, .option]),
            let name = names[key] ?? (isPlain ? key.uppercased() : nil)
        else { return nil }
        let held: [(Modifiers, String)] = [(.control, "Ctrl"), (.option, "Alt"), (.command, "Command"), (.shift, "Shift")]
        return (held.filter { modifiers.contains($0.0) }.map(\.1) + [name]).joined(separator: "+")
    }
}
