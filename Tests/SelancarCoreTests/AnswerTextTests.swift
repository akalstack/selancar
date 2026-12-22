import Foundation
import Testing

@testable import SelancarCore

struct TextPaceTests {
    /// Plays arrivals and returns, for every tick, how much was on screen and how old the oldest hidden character was.
    private func play(_ arrivals: [(at: Double, text: String)], tick: Double = 1.0 / 30) -> (shown: [Int], oldest: Double) {
        var pace = TextPace()
        var waiting = arrivals[...]
        var born: [Double] = []
        var shown: [Int] = [], oldest = 0.0, time = 0.0
        while time < (arrivals.last?.at ?? 0) + 1 {
            while let next = waiting.first, next.at <= time {
                pace.arrive(next.text, at: next.at)
                born += next.text.map { _ in next.at }
                waiting = waiting.dropFirst()
            }
            _ = pace.tick(at: time)
            if pace.shown < born.count { oldest = max(oldest, time - born[pace.shown]) }
            shown.append(pace.shown)
            time += tick
        }
        #expect(!pace.isBehind)
        return (shown, oldest)
    }

    @Test func `a burst is spread out and never too late`() {
        let burst = String(repeating: "wave ", count: 60)
        let (shown, oldest) = play([(0, burst), (0.5, burst), (0.55, burst), (2, "end")])
        #expect(oldest < 0.3)
        let steps = zip(shown.dropFirst(), shown).map(-).filter { $0 > 0 }
        #expect(steps.count > 12, "in small groups")
        #expect(steps.max()! < 150, "no large jump")
    }

    @Test func `a slow answer is shown word by word`() {
        let (shown, oldest) = play((0..<20).map { (Double($0) * 0.1, "word\($0) ") })
        #expect(oldest < 0.3)
        #expect(Set(shown).count > 15)
    }

    @Test func `a word waits for its end, but not for long`() {
        var pace = TextPace()
        pace.arrive("The surf", at: 0)
        for time in [0.0, 0.05, 0.1] { _ = pace.tick(at: time) }
        #expect(pace.shownText == "The ")
        _ = pace.tick(at: 0.27)
        #expect(pace.shownText == "The surf")
    }

    @Test func `the end shows everything`() {
        var pace = TextPace(text: "Before ")
        #expect(pace.shownText == "Before ")
        pace.arrive(String(repeating: "word ", count: 500), at: 0)
        pace.showAll()
        #expect(!pace.isBehind)
    }
}

struct AnswerDocumentTests {
    private static let text = """
        ## Where to start
        Pick **Kuta** for a *first* trip, see [the guide](https://example.com/a_b) and `tide.now`.

        - **Bottom:** sand, not reef
          - 2 * 3 is not italic
        12. Twelfth

        | Beach | Level |
        |---|---:|
        | Kuta | **Easy** |
        | Uluwatu | Hard |

        ```swift
        let tide = "**not bold**"
        ```
        > A quote
        Last line \\*as is\\*
        """

    @Test func `every form is read`() {
        let blocks = AnswerDocument(Self.text).blocks
        #expect(
            blocks.map(\.kind).map { String(describing: $0).prefix(while: \.isLetter) } == [
                "heading", "paragraph", "item", "item", "item", "row", "row", "row", "code", "quote", "paragraph",
            ])
        #expect(blocks[1].text == "Pick Kuta for a first trip, see the guide and tide.now.")
        #expect(blocks[1].runs.contains { $0.link?.absoluteString == "https://example.com/a_b" })
        #expect(blocks[3].text == "2 * 3 is not italic")
        #expect(blocks[8].text == "let tide = \"**not bold**\"")
        #expect(blocks[10].text == "Last line *as is*")
        guard case .row(let cells, let isHeader, _) = blocks[6].kind else { Issue.record("No row"); return }
        #expect(!isHeader && cells[1] == [.init(text: "Easy", style: .bold)])
    }

    /// The heart of it: at every moment, what shows is the beginning of what will show in the end.
    @Test func `nothing on screen changes while more arrives`() {
        let whole = AnswerDocument(Self.text).blocks
        var growing = AnswerDocument("", isComplete: false)
        for end in Self.text.indices {
            growing.update(to: String(Self.text[..<end]), isComplete: false)
            #expect(growing.blocks == AnswerDocument(String(Self.text[..<end]), isComplete: false).blocks)
            for (index, block) in growing.blocks.enumerated() {
                #expect(block.kind == whole[index].kind, "at \(Self.text[..<end].suffix(12))")
                #expect(whole[index].text.hasPrefix(block.text), "at \(Self.text[..<end].suffix(12))")
                var place = 0
                for run in block.runs {
                    let styles = whole[index].runs.flatMap { run in run.text.map { _ in run.style } }
                    #expect(styles[place..<(place + run.text.count)].allSatisfy { $0 == run.style })
                    place += run.text.count
                }
            }
        }
    }

    @Test func `a mark that never closes is shown in the end`() {
        #expect(AnswerDocument("5 *stars").blocks[0].text == "5 *stars")
        #expect(AnswerDocument("5 **stars", isComplete: false).blocks[0].text == "5 stars")
        let swell = AnswerDocument("See [swell](https://en.wikipedia.org/wiki/Swell_(ocean)) (or not)").blocks[0]
        #expect(swell.text == "See swell (or not)")
        #expect(swell.runs[1].link?.absoluteString == "https://en.wikipedia.org/wiki/Swell_(ocean)")
        #expect(AnswerDocument("[not a link").blocks[0].text == "[not a link")
    }
}
