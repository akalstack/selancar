import Foundation

/// Keys for a command. Written as "shift+cmd+t" when it is saved.
public struct Shortcut: Hashable, Sendable {
    public struct Modifiers: OptionSet, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1)
        public static let option = Modifiers(rawValue: 2)
        public static let shift = Modifiers(rawValue: 4)
        public static let command = Modifiers(rawValue: 8)

        /// In the order macOS shows them.
        fileprivate static let names: [(Modifiers, String, String)] = [
            (.control, "ctrl", "⌃"), (.option, "opt", "⌥"), (.shift, "shift", "⇧"), (.command, "cmd", "⌘"),
        ]
    }

    /// One character, or the name of a key that has none.
    public var key: String
    public var modifiers: Modifiers

    public static let named: [String: String] = [
        "tab": "⇥", "return": "↩", "space": say("Space", meaning: "the key"), "delete": "⌫", "left": "←", "right": "→", "up": "↑",
        "down": "↓",
        "home": "↖", "end": "↘", "pageup": "⇞", "pagedown": "⇟",
    ]

    public init(_ key: String, _ modifiers: Modifiers = .command) {
        self.key = key.lowercased()
        self.modifiers = modifiers
    }

    public init?(text: String) {
        // The key itself can be "+".
        var parts = text.hasSuffix("++") ? text.dropLast(2).split(separator: "+") + ["+"] : text.split(separator: "+")
        guard let key = parts.popLast(), key.count == 1 || Self.named[String(key)] != nil else { return nil }
        var modifiers: Modifiers = []
        for part in parts {
            guard let known = Modifiers.names.first(where: { $0.1 == part }) else { return nil }
            modifiers.insert(known.0)
        }
        self.init(String(key), modifiers)
    }

    public var text: String {
        (Modifiers.names.filter { modifiers.contains($0.0) }.map(\.1) + [key]).joined(separator: "+")
    }

    /// As macOS writes it: "⇧⌘T".
    public var label: String {
        Modifiers.names.filter { modifiers.contains($0.0) }.map(\.2).joined() + (Self.named[key] ?? key.uppercased())
    }

    public enum Problem: Equatable, Sendable {
        /// Without Command or Control it would take letters away from pages.
        case needsModifier
        /// It belongs to macOS or to editing text.
        case reserved

        public var text: String {
            switch self {
            case .needsModifier: say("Use Command or Control with another key.")
            case .reserved: say("This one belongs to macOS or to editing text.")
            }
        }
    }

    public var problem: Problem? {
        if modifiers.isDisjoint(with: [.command, .control]) { return .needsModifier }
        return Self.reserved.contains(self) ? .reserved : nil
    }

    private static let reserved = Set<Shortcut>([
        Shortcut("q"), Shortcut("h"), Shortcut("h", [.option, .command]), Shortcut("m"), Shortcut("z"),
        Shortcut("z", [.shift, .command]),
        Shortcut("x"), Shortcut("c"), Shortcut("v"), Shortcut("v", [.shift, .command]), Shortcut("a"), Shortcut("tab"),
        Shortcut("space"), Shortcut("space", [.control]),
        Shortcut("q", [.control, .command]),
        Shortcut("3", [.shift, .command]), Shortcut("4", [.shift, .command]), Shortcut("5", [.shift, .command]),
        Shortcut("m", [.option, .command]),
    ]).union((1...9).map { Shortcut("\($0)") })
}

extension Shortcut {
    /// What Chromium's developer tools do with these keys, while the keyboard is in them. Everywhere else they are Selancar's.
    public static let ofDeveloperTools: Set<Shortcut> = [
        Shortcut("d", [.shift, .command]), Shortcut("f"), Shortcut("g"), Shortcut("g", [.shift, .command]), Shortcut("p"),
        Shortcut("o"), Shortcut("k"), Shortcut("["), Shortcut("]"), Shortcut("="), Shortcut("-"), Shortcut("0"),
        Shortcut("f", [.option, .command]), Shortcut("p", [.shift, .command]), Shortcut("f", [.shift, .command]),
        Shortcut("o", [.shift, .command]), Shortcut("m", [.shift, .command]),
    ]
}

/// Which keys run which command: the defaults, and what the person changed.
public struct ShortcutMap: Equatable, Sendable {
    /// Nil means that the person took the keys away.
    private var changes: [BrowserCommand: Shortcut?] = [:]

    public init() {}

    public subscript(command: BrowserCommand) -> Shortcut? {
        if let change = changes[command] { return change }
        return command.defaultShortcut
    }

    public func command(for shortcut: Shortcut) -> BrowserCommand? { BrowserCommand.allCases.first { self[$0] == shortcut } }
    public func isChanged(_ command: BrowserCommand) -> Bool { changes[command] != nil }
    public var hasChanges: Bool { !changes.isEmpty }

    /// Keys belong to one command only: whoever had them loses them.
    /// - Returns: The command that had them.
    @discardableResult
    public mutating func set(_ shortcut: Shortcut?, for command: BrowserCommand) -> BrowserCommand? {
        var previous: BrowserCommand?
        if let shortcut, let owner = self.command(for: shortcut), owner != command {
            previous = owner
            changes[owner] = .some(nil)
        }
        if shortcut == command.defaultShortcut { changes[command] = nil } else { changes[command] = .some(shortcut) }
        return previous
    }

    /// Back to the default keys, which it takes back from whoever has them now.
    public mutating func reset(_ command: BrowserCommand) { set(command.defaultShortcut, for: command) }
    public mutating func resetAll() { changes = [:] }

    // MARK: Saving

    public var saved: [String: String] {
        Dictionary(uniqueKeysWithValues: changes.map { ($0.key.rawValue, $0.value?.text ?? "") })
    }

    public init(saved: [String: String]) {
        for (name, text) in saved {
            // A command that is gone, or keys that cannot be read, are left out.
            guard let command = BrowserCommand(rawValue: name) else { continue }
            if text.isEmpty {
                changes[command] = .some(nil)
            } else if let shortcut = Shortcut(text: text) {
                changes[command] = shortcut
            }
        }
    }
}
