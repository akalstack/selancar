/// Which extensions have a button in the toolbar. The rest waits in a menu at the end of the row.
public struct ExtensionRow<Item: Identifiable> {
    /// More would push the address away.
    public static var most: Int { 6 }

    public let shown: [Item]
    public let rest: [Item]

    /// - Parameters:
    ///   - hidden: The person wants these only in the menu.
    ///   - places: How many buttons fit, with the one of the menu.
    public init(_ items: [Item], hidden: Set<Item.ID>, places: Int) {
        let wanted = items.filter { !hidden.contains($0.id) }.prefix(Self.most)
        let fits = wanted.count == items.count && wanted.count <= places
        shown = Array(fits ? wanted : wanted.prefix(max(0, places - 1)))
        let ids = Set(shown.map(\.id))
        rest = places > 0 ? items.filter { !ids.contains($0.id) } : []
    }

    /// The buttons it would like to have, with the one of the menu.
    public static func places(for items: [Item], hidden: Set<Item.ID>) -> Int {
        let wanted = items.count { !hidden.contains($0.id) }
        return min(wanted, most) + (min(wanted, most) < items.count ? 1 : 0)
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
