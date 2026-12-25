import Foundation

/// What the button at the end of an input shows, so it is known before the click where it goes.
public enum ReturnFace: Hashable, Sendable {
    /// Nothing is typed.
    case quiet
    /// To AI.
    case arrow
    /// A search engine by its name, or "Open".
    case place(String)
    /// It does something here, such as running a command.
    case sign

    /// A longer name of an engine of one's own is cut, so the button never comes over the text.
    static let longest = 14

    public init(_ kind: Destination.Kind?, engine: SearchEngine) {
        switch kind {
        case nil: self = .quiet
        case .ask: self = .arrow
        case .open: self = .place(say("Open"))
        case .search:
            let name = engine.name
            self = .place(name.count > Self.longest ? name.prefix(Self.longest - 1) + "…" : name)
        }
    }
}

extension CommandBarItem {
    /// While this row is chosen, Return takes it, so the button is about it.
    public func face(engine: SearchEngine) -> ReturnFace {
        switch action {
        case .go(let destination): ReturnFace(destination.kind, engine: engine)
        case .openPage, .switchTo, .openChat, .openSettings: ReturnFace(.open, engine: engine)
        case .askAbout: .arrow
        case .run, .runMacro, .pressExtension, .useSkill, .makeRoutine, .moveToGroup, .switchProfile, .searchWith, .addQuickLink:
            .sign
        }
    }
}

extension [CommandBarItem] {
    /// The rows that Tab goes through: one for each way the text can go.
    private var ways: [(index: Int, kind: Destination.Kind)] {
        var seen: Set<Destination.Kind> = []
        return enumerated().compactMap { index, item in
            guard let way = item.way, seen.insert(way.kind).inserted else { return nil }
            return (index, way.kind)
        }
    }

    /// The row Return takes while the arrow keys chose none.
    public func home(_ kind: Destination.Kind?) -> Int? { ways.first { $0.kind == kind }?.index }

    /// The keys that lead to a row that says where the text goes. Nil for every other row.
    /// - Parameters:
    ///   - kind: Where the text goes now. Tab counts from there.
    ///   - chosen: The row Return takes.
    public func keys(of row: Int, now kind: Destination.Kind?, chosen: Int?) -> String? {
        let ways = ways
        guard let place = ways.firstIndex(where: { $0.index == row }) else { return nil }
        if row == chosen { return "↩" }
        guard let now = ways.firstIndex(where: { $0.kind == kind }), now != place else { return nil }
        return (now + 1) % ways.count == place ? say("Tab") : "⇧" + say("Tab")
    }
}
