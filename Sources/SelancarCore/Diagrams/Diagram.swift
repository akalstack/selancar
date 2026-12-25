import Foundation

/// A diagram as AI described it in Mermaid's text. Only what it says is read: links, clicks, scripts, styles and themes in
/// that text are left out, so a diagram is never more than a picture of words.
public struct Diagram: Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        case graph(DiagramGraph)
        case sequence(DiagramSequence)
        case timeline(DiagramTimeline)
        case tree(DiagramTree)
    }

    public var title: String?
    public var content: Content

    /// Why a text cannot be drawn, in words for the AI that wrote it.
    public struct Problem: Error, Equatable, Sendable {
        public var words: String
        public init(_ words: String) { self.words = words }
    }

    /// More than this nobody can read in a chat, and it would only make it slow.
    public static let mostText = 20_000, mostNodes = 100, mostEdges = 200, mostLabel = 300

    public init(title: String? = nil, content: Content) { (self.title, self.content) = (title, content) }

    public init(reading text: String) throws(Problem) { self = try DiagramReader.read(text) }
}

/// A color a part may have. AI says its name, and Selancar has the color.
public enum DiagramTint: String, CaseIterable, Sendable {
    case accent, blue, teal, green, yellow, orange, red, pink, purple, grey
}

/// Boxes and what connects them: steps, states, a structure, classes or tables.
public struct DiagramGraph: Equatable, Sendable {
    public enum Direction: Sendable { case down, up, right, left }
    public enum Look: Sendable { case box, round, decision, store, begin, end, bar, note }
    public enum Head: Sendable { case none, arrow, triangle, diamond, openDiamond, cross, dot }
    public enum Line: Sendable { case plain, dashed, thick, hidden }

    public struct Node: Equatable, Sendable {
        public var id: String
        public var label: String
        public var look = Look.box
        public var tint: DiagramTint?
        /// What stands below the name, in groups with a line between them.
        public var rows: [[String]] = []
        public var group: Int?
    }

    public struct Edge: Equatable, Sendable {
        /// Places in `nodes`. When an end is a group, it is one of its nodes.
        public var from: Int, to: Int
        public var label = ""
        public var line = Line.plain
        public var start = Head.none, end = Head.arrow
        public var fromGroup: Int?, toGroup: Int?
    }

    public struct Group: Equatable, Sendable {
        public var id: String
        public var title: String
        public var parent: Int?
    }

    /// What it is called for somebody who cannot see it.
    public var kind = say("Diagram")
    public var direction = Direction.down
    public var nodes: [Node] = []
    public var edges: [Edge] = []
    public var groups: [Group] = []
}

/// Who says what to whom, from top to bottom.
public struct DiagramSequence: Equatable, Sendable {
    public struct Person: Equatable, Sendable {
        public var id: String
        public var label: String
    }

    public enum Step: Equatable, Sendable {
        case message(from: Int, to: Int, text: String, isDashed: Bool, head: DiagramGraph.Head)
        /// Over one or several of them, or beside one.
        case note(from: Int, to: Int, side: Int, text: String)
        case begin(kind: String, text: String)
        case otherwise(text: String)
        case end
    }

    public var people: [Person] = []
    public var steps: [Step] = []
    public var isNumbered = false
}

public struct DiagramTimeline: Equatable, Sendable {
    public struct Moment: Equatable, Sendable {
        public var section: String?
        public var time: String
        public var events: [String]
    }

    public var moments: [Moment] = []
}

/// Thoughts that branch out from one.
public struct DiagramTree: Equatable, Sendable {
    public struct Branch: Equatable, Sendable {
        public var label: String
        public var parent: Int?
        public var tint: DiagramTint?
    }

    /// Parents stand before their children.
    public var branches: [Branch] = []
}

extension Diagram {
    /// What VoiceOver says first.
    public var summary: String {
        // The kind, then its title: "Flow: Checkout, 7 parts".
        func named(_ kind: String) -> String { title.map { "\(kind): \($0)" } ?? kind }
        switch content {
        case .graph(let graph):
            let count = graph.nodes.count { $0.look != .begin && $0.look != .end }
            let name = named(graph.kind)
            return say(count, "\(name), 1 part", "\(name), \(count) parts")
        case .sequence(let sequence):
            return say("\(named(say("Who talks to whom"))), between \(say(all: sequence.people.map(\.label.oneLine)))")
        case .timeline(let timeline):
            let name = named(say("Timeline")), count = timeline.moments.count
            return say(count, "\(name), 1 moment", "\(name), \(count) moments")
        case .tree(let tree): return "\(say("Mind map")): \(title ?? tree.branches.first?.label.oneLine ?? "")"
        }
    }

    /// Its parts in the order in which one reads them.
    public var parts: [String] {
        switch content {
        case .graph(let graph):
            return graph.nodes.indices.compactMap { index in
                let node = graph.nodes[index]
                if node.look == .end { return nil }
                let ways = graph.edges.filter { $0.from == index && $0.line != .hidden }.map { edge in
                    let next = graph.nodes[edge.to]
                    let name = next.look == .end ? say("the end") : next.label.oneLine
                    return edge.label.isEmpty ? name : "\(name) (\(edge.label.oneLine))"
                }
                let name =
                    node.look == .begin
                    ? say("The start") : ([node.label.oneLine] + node.rows.flatMap(\.self)).joined(separator: ", ")
                let placed = node.group.map { say("\(name), in \(graph.groups[$0].title.oneLine)") } ?? name
                return ways.isEmpty ? placed : say("\(placed), to \(say(all: ways))")
            }
        case .sequence(let sequence):
            func name(_ index: Int) -> String { sequence.people[index].label.oneLine }
            return sequence.steps.compactMap { step in
                switch step {
                case .message(let from, let to, let text, _, _):
                    return from == to
                        ? say("\(name(from)) to itself: \(text.oneLine)") : say("\(name(from)) to \(name(to)): \(text.oneLine)")
                case .note(_, _, _, let text): return say("Note: \(text.oneLine)")
                case .begin(let kind, let text): return text.isEmpty ? kind : "\(kind): \(text.oneLine)"
                case .otherwise(let text): return text.isEmpty ? say("Otherwise") : say("Otherwise: \(text.oneLine)")
                case .end: return nil
                }
            }
        case .timeline(let timeline):
            return timeline.moments.map { "\($0.time.oneLine): \($0.events.map(\.oneLine).joined(separator: ", "))" }
        case .tree(let tree):
            return tree.branches.map { branch in
                branch.parent.map { "\(tree.branches[$0].label.oneLine): \(branch.label.oneLine)" } ?? branch.label.oneLine
            }
        }
    }
}

extension String {
    var oneLine: String { split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}
