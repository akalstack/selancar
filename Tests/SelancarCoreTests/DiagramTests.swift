import CoreGraphics
import Foundation
import Testing

@testable import SelancarCore

/// Diagrams as different AIs write them.
struct DiagramTests {
    /// Letters of one width, so a place can be worked out by hand.
    static let ruler: DiagramPicture.Ruler = { text, words in
        CGSize(width: CGFloat(text.count) * (words == .small || words == .group ? 6 : 7), height: words == .title ? 18 : 16)
    }

    static let samples: [String: String] = [
        "steps": """
        flowchart TD
            A[Start the order] --> B{Is it paid?}
            B -->|Yes| C[Pack it]
            B -->|No| D["Ask again (once)"]
            D --> B
            C --> E([Send it]) --> F[(Archive)]
        """,
        "groups": """
        graph LR;
        subgraph shop [The shop]
          direction TB
          A[Site] --> B[Cart]
          subgraph pay [Payment]
            C[Card]; D[Bank]
          end
        end
        subgraph house [Warehouse]
          E[Shelf] -.-> F[Truck]
        end
        B --> pay
        C & D ==> E
        A -- looks up --> E
        shop --> G((You))
        style A fill:#f9f,stroke:#333
        classDef big font-size:40px
        class A,B accent
        click A "https://bad.example" _blank
        """,
        "states": """
        stateDiagram-v2
            [*] --> Still
            Still --> Moving : push
            Moving --> Still
            Moving --> Crash
            state Moving {
                [*] --> Slow
                Slow --> Fast: more
                Fast --> [*]
            }
            Crash --> [*]
            note right of Crash : It hurts
        """,
        "classes": """
        classDiagram
            Animal <|-- Duck
            Animal <|-- Fish : is a
            Owner "1" --> "0..n" Animal : has
            class Animal {
                <<interface>>
                +int age
                +isMammal() bool
            }
            Duck : +String beak
            class List~T~
        """,
        "tables": """
        erDiagram
            CUSTOMER ||--o{ ORDER : places
            ORDER ||--|{ LINE-ITEM : contains
            CUSTOMER {
                string name
                int id PK "the key"
            }
        """,
        "talk": """
        sequenceDiagram
            autonumber
            participant A as Ann
            actor B as The bank
            A->>+B: Pay 12.50: now
            B-->>-A: Done
            loop Every day
                B->>B: Look for fraud
                alt Something is wrong
                    B-)A: Call
                else All fine
                    Note over A,B: Nothing happens
                end
            end
            Note right of B: A long note about what the bank does
        """,
        "timeline": """
        timeline
            title History of the web
            section Early
            1989 : Proposal
            1993 : Mosaic : CERN gives it away
            section Later
            09:30 : A meeting
                 : and what came after
        """,
        "map": """
        mindmap
          root((Trip))
            Go
              Train
              By boat (slow)
            Stay
              ::icon(fa fa-bed)
              Hut["A hut<br/>in the hills"]
        """,
    ]

    private func graph(_ text: String) throws -> DiagramGraph {
        guard case .graph(let graph) = try Diagram(reading: text).content else { throw Diagram.Problem("no graph") }
        return graph
    }

    // MARK: Reading

    @Test func `steps are read with their words, shapes and lines`() throws {
        let graph = try graph(Self.samples["steps"]!)
        #expect(
            graph.nodes.map(\.label) == ["Start the order", "Is it paid?", "Pack it", "Ask again (once)", "Send it", "Archive"])
        #expect(graph.nodes.map(\.look) == [.box, .decision, .box, .box, .round, .store])
        #expect(graph.edges.map(\.label) == ["", "Yes", "No", "", "", ""] && graph.direction == .down)
    }

    @Test func `groups are read, and looks, clicks and styles are left out`() throws {
        let graph = try graph(Self.samples["groups"]!)
        #expect(graph.groups.map(\.title) == ["The shop", "Payment", "Warehouse"] && graph.groups[1].parent == 0)
        #expect(graph.nodes.map(\.id) == ["A", "B", "C", "D", "E", "F", "G"])
        #expect(graph.nodes[0].tint == .accent && graph.nodes[2].tint == nil)
        #expect(
            graph.edges.contains { $0.from == 1 && $0.toGroup == 1 } && graph.edges.contains { $0.fromGroup == 0 && $0.to == 6 })
        #expect(!"\(graph)".contains("bad.example") && !"\(graph)".contains("f9f"))
    }

    @Test(arguments: [
        ("A-->B", "A B", ""), ("A --> B", "A B", ""), ("A---B", "A B", ""), ("A-- yes -->B", "A B", "yes"),
        ("A-->|yes| B", "A B", "yes"), ("A -. maybe .-> B", "A B", "maybe"), ("A -.-> B", "A B", ""),
        ("A == sure ==> B", "A B", "sure"),
        ("A x--x B", "A B", ""), ("A o--o B", "A B", ""), ("A <--> B", "A B", ""), ("A ----> B", "A B", ""),
        ("A@{ shape: cyl, label: \"Store\" } --> B", "Store B", ""), ("A e1@--> B", "A B", ""),
        ("A[\"Say &quot;hi&quot; #35;1\"] --> B", "Say \"hi\" #1 B", ""),
        ("A[f(x) = [1, 2]] --> B{x > 1}", "f(x) = [1, 2] x > 1", ""),
        ("a-b.c --> d_e;", "a-b.c d_e", ""), ("波 --> 風[強い風]", "波 強い風", ""), ("A(\"`**Bold** text`\") --> B", "Bold text B", ""),
        ("A[fa:fa-car Drive] --> B:::red", "Drive B", ""),
    ]) func `every way to write a line is understood`(line: String, names: String, label: String) throws {
        let graph = try graph("flowchart LR\n" + line)
        #expect(graph.nodes.map(\.label).joined(separator: " ") == names)
        #expect(graph.edges.map(\.label) == [label])
    }

    @Test func `states, classes and tables become boxes with their parts`() throws {
        let states = try graph(Self.samples["states"]!)
        #expect(states.groups.map(\.id) == ["Moving"] && states.nodes.count { $0.look == .begin } == 2)
        #expect(states.nodes.contains { $0.look == .note && $0.label == "It hurts" })
        let classes = try graph(Self.samples["classes"]!)
        let animal = try #require(classes.nodes.first { $0.id == "Animal" })
        #expect(animal.label == "interface\nAnimal" && animal.rows == [["+int age"], ["+isMammal() bool"]])
        #expect(classes.nodes.contains { $0.label == "List<T>" })
        #expect(classes.edges.map(\.label) == ["", "is a", "has\n1 – 0…n"] && classes.edges[0].start == .triangle)
        let tables = try graph(Self.samples["tables"]!)
        #expect(tables.nodes.map(\.label) == ["CUSTOMER", "ORDER", "LINE-ITEM"])
        #expect(tables.nodes[0].rows == [["name  string", "id  int  PK"]] && tables.edges[0].label == "places\n1 – 0…n")
    }

    @Test func `a talk, a timeline and a mind map are read`() throws {
        guard case .sequence(let talk) = try Diagram(reading: Self.samples["talk"]!).content else {
            Issue.record("no talk"); return
        }
        #expect(talk.people.map(\.label) == ["Ann", "The bank"] && talk.isNumbered)
        #expect(talk.steps.first == .message(from: 0, to: 1, text: "Pay 12.50: now", isDashed: false, head: .arrow))
        #expect(talk.steps.count { $0 == .end } == 2 && talk.steps.contains(.otherwise(text: "All fine")))
        let history = try Diagram(reading: Self.samples["timeline"]!)
        guard case .timeline(let timeline) = history.content else { Issue.record("no timeline"); return }
        #expect(history.title == "History of the web" && timeline.moments.map(\.time) == ["1989", "1993", "09:30"])
        #expect(timeline.moments[2].events == ["A meeting", "and what came after"] && timeline.moments[2].section == "Later")
        guard case .tree(let tree) = try Diagram(reading: Self.samples["map"]!).content else { Issue.record("no map"); return }
        #expect(tree.branches.map(\.label) == ["Trip", "Go", "Train", "By boat (slow)", "Stay", "A hut\nin the hills"])
        #expect(tree.branches.map(\.parent) == [nil, 0, 1, 1, 0, 4])
    }

    @Test(arguments: [
        ("", "empty"), ("flowchart TD", "empty"), ("gitGraph\ncommit", "cannot be drawn"),
        ("flowchart TD\nA --> B\nA -->", "Line 3"),
        ("sequenceDiagram\nhello there", "Line 2"), ("Just words", "cannot be drawn"),
    ]) func `what cannot be read says why`(text: String, why: String) {
        #expect(throws: Diagram.Problem.self) { try Diagram(reading: text) }
        do { _ = try Diagram(reading: text) } catch { #expect(error.words.contains(why)) }
    }

    @Test func `setup lines, notes and comments of Mermaid change nothing`() throws {
        let text =
            "---\ntitle: Tea\nconfig:\n  theme: dark\n---\n%%{init: {'theme': 'dark'}}%%\n%% note\nflowchart TD\nA --> B %% why"
        let diagram = try Diagram(reading: text)
        #expect(diagram.title == "Tea")
        #expect(diagram.content == (try Diagram(reading: "flowchart TD\nA --> B")).content)
    }

    // MARK: Drawing

    /// Points along a line, close to each other.
    private func points(_ stroke: DiagramPicture.Stroke) -> [CGPoint] {
        var points: [CGPoint] = [], at = CGPoint.zero
        for step in stroke.steps {
            switch step {
            case .move(let to): at = to
            case .line(let to):
                points += (0...20).map {
                    CGPoint(x: at.x + (to.x - at.x) * CGFloat($0) / 20, y: at.y + (to.y - at.y) * CGFloat($0) / 20)
                }
                at = to
            case .curve(let a, let b, let to):
                points += (0...20).map { index in
                    let t = CGFloat(index) / 20, u = 1 - t
                    let x = u * u * u * at.x + 3 * u * u * t * a.x + 3 * u * t * t * b.x + t * t * t * to.x
                    let y = u * u * u * at.y + 3 * u * u * t * a.y + 3 * u * t * t * b.y + t * t * t * to.y
                    return CGPoint(x: x, y: y)
                }
                at = to
            }
        }
        return points
    }

    /// Everything that would look wrong: words or boxes over each other, words cut off, lines through a box.
    func faults(_ picture: DiagramPicture) -> [String] {
        var faults: [String] = []
        let whole = CGRect(origin: .zero, size: picture.size).insetBy(dx: -1, dy: -1)
        let boxes = picture.boxes.filter { ![.group, .active, .dot].contains($0.shape) }
        for (index, a) in boxes.enumerated() {
            if !whole.contains(a.frame) { faults.append("a box outside: \(a.frame) in \(picture.size)") }
            for b in boxes[(index + 1)...] where a.frame.insetBy(dx: 1, dy: 1).intersects(b.frame) {
                faults.append("boxes \(a.frame) \(b.frame)")
            }
        }
        for (index, a) in picture.texts.enumerated() {
            if !whole.contains(a.frame) { faults.append("words outside: \(a.lines) \(a.frame) in \(picture.size)") }
            for line in a.lines where Self.ruler(line, a.words).width > a.frame.width + 1 { faults.append("cut: \(line)") }
            for b in picture.texts[(index + 1)...] where a.frame.insetBy(dx: 1, dy: 1).intersects(b.frame) {
                faults.append("words \(a.lines) over \(b.lines)")
            }
        }
        for stroke in picture.strokes {
            let points = points(stroke)
            for box in boxes where points.contains(where: { box.frame.insetBy(dx: 4, dy: 4).contains($0) }) {
                if box.shape == .decision || box.shape == .note { continue }
                faults.append("a line through a box at \(box.frame)")
            }
            for text in picture.texts
            where !text.hasGround && points.contains(where: { text.frame.insetBy(dx: 3, dy: 3).contains($0) }) {
                faults.append("a line through \(text.lines)")
            }
        }
        for a in picture.boxes where a.shape == .group {
            if !whole.contains(a.frame) { faults.append("a group outside") }
            for b in picture.boxes
            where b.shape == .group && b.frame != a.frame && a.frame.insetBy(dx: 1, dy: 1).intersects(b.frame) {
                if !a.frame.contains(b.frame), !b.frame.contains(a.frame) { faults.append("groups \(a.frame) \(b.frame)") }
            }
            for b in boxes
            where a.frame.insetBy(dx: 1, dy: 1).intersects(b.frame) && !a.frame.insetBy(dx: -1, dy: -1).contains(b.frame) {
                faults.append("a box half in a group: \(b.frame) in \(a.frame)")
            }
        }
        return faults
    }

    @Test(arguments: samples.keys.sorted(), [320.0, 640, 1000])
    func `nothing lies over something else and no word is cut`(name: String, room: Double) throws {
        let picture = try DiagramPicture.of(try Diagram(reading: Self.samples[name]!), room: room, ruler: Self.ruler)
        #expect(faults(picture) == [])
        #expect(picture.size.width > 60 && picture.size.height > 60)
    }

    @Test func `a flow in every direction has its first step where it begins`() throws {
        for (word, isFirst) in [
            ("TD", { (a: CGRect, b: CGRect) in a.maxY < b.minY }), ("BT", { $0.minY > $1.maxY }), ("LR", { $0.maxX < $1.minX }),
            ("RL", { $0.minX > $1.maxX }),
        ] {
            let picture = try DiagramPicture.of(
                try Diagram(reading: "flowchart \(word)\nA[One] -->|then| B[Two] --> C[Three]"), room: 1000, ruler: Self.ruler)
            #expect(
                isFirst(picture.boxes[0].frame, picture.boxes[1].frame) && isFirst(picture.boxes[1].frame, picture.boxes[2].frame)
            )
            #expect(faults(picture) == [])
        }
    }

    @Test func `a wide flow goes down where there is little room`() throws {
        let diagram = try Diagram(
            reading: "flowchart LR\n" + (0..<8).map { "S\($0)[Step number \($0)] --> S\($0 + 1)" }.joined(separator: "\n"))
        let wide = try DiagramPicture.of(diagram, room: 2000, ruler: Self.ruler)
        let narrow = try DiagramPicture.of(diagram, room: 320, ruler: Self.ruler)
        #expect(wide.size.width > wide.size.height && narrow.size.width < 320 && narrow.size.height > narrow.size.width)
    }

    /// Many flows nobody wrote by hand, with ways back, groups, words and lines to themselves.
    @Test func `flows of every form keep their boxes and words apart`() throws {
        var seed: UInt64 = 42
        func random(_ below: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(below))
        }
        var bad: [String] = []
        for round in 0..<150 {
            let count = 2 + random(18)
            var text = "flowchart \(["TD", "LR", "BT", "RL"][random(4)])\n"
            let groups = random(4)
            for group in 0..<groups {
                text += "subgraph g\(group) [Group \(group) \(String(repeating: "name ", count: random(4)))]\n"
                for node in 0..<count where node % (groups + 1) == group {
                    text += "n\(node)[\(String(repeating: "word ", count: 1 + random(9)))]\n"
                }
                text += "end\n"
            }
            for _ in 0..<(count + random(count)) {
                let label = random(3) == 0 ? "|\(String(repeating: "say ", count: 1 + random(8)))|" : ""
                text += "n\(random(count)) \(["-->", "-.->", "==>"][random(3)])\(label) n\(random(count))\n"
            }
            let picture = try DiagramPicture.of(try Diagram(reading: text), room: 600, ruler: Self.ruler)
            let found = faults(picture)
            if !found.isEmpty { bad.append("\(round): \(found.prefix(2))\n\(text)") }
        }
        #expect(bad.isEmpty, "\(bad.count) of 150, such as \(bad.first ?? "")")
    }

    @Test func `the largest diagram is quick, and a larger one is refused`() throws {
        var text = "flowchart TD\n"
        for index in 0..<200 { text += "n\(index % 100) -->|step \(index)| n\((index * 7 + 3) % 100)\n" }
        let clock = ContinuousClock(), diagram = try Diagram(reading: text)
        let time = try clock.measure { _ = try DiagramPicture.of(diagram, room: 600, ruler: Self.ruler) }
        #expect(time < .seconds(5), "\(time)")
        #expect(throws: Diagram.Problem.self) { try Diagram(reading: text + "extra --> more") }
        #expect(throws: Diagram.Problem.self) {
            try Diagram(reading: "flowchart TD\n" + String(repeating: "A[x] ", count: 9_000))
        }
    }

    @Test func `nonsense never crashes the reader`() {
        let signs = [
            "A", "B", "-->", "--", "-.", ".->", "[", "]", "(", ")", "{", "}", "|", "\"", ":", ";", "subgraph", "end", "\n", "\n",
            " ", "&", "@{", ":::", "<<", ">>", "<|--", "||--o{", "~", "note", "state", "class", "[*]", "->>", "%%", "é", "🌊",
            "<br>", "#35;", "loop", "else", "section",
        ]
        var seed: UInt64 = 7
        for round in 0..<3_000 {
            var text = [
                "flowchart TD\n", "sequenceDiagram\n", "stateDiagram-v2\n", "classDiagram\n", "erDiagram\n", "timeline\n",
                "mindmap\n",
            ][round % 7]
            for _ in 0..<(round % 40) {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                text += signs[Int((seed >> 33) % UInt64(signs.count))] + (seed >> 60 > 8 ? " " : "")
            }
            if let diagram = try? Diagram(reading: text) {
                _ = try? DiagramPicture.of(diagram, room: 400, ruler: Self.ruler)
                _ = diagram.parts
            }
        }
    }

    @Test func `it can be read aloud`() throws {
        let diagram = try Diagram(reading: "flowchart TD\nA[Order] -->|paid| B[Pack]\nB --> C[Send]")
        #expect(diagram.summary == "Flow, 3 parts")
        #expect(diagram.parts == ["Order, to Pack (paid)", "Pack, to Send", "Send"])
        #expect(try Diagram(reading: Self.samples["talk"]!).parts.first == "Ann to The bank: Pay 12.50: now")
    }
}
