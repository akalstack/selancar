import Foundation
import Testing

@testable import SelancarCore

struct LinePaceTests {
    @Test func `a burst of lines is spread out and never too late`() throws {
        var pace = LinePace()
        let due = pace.arrive(Array(0..<20), isLastFull: true, at: 10)
        let times = try (0..<20).map { try #require(due[$0]) }
        #expect(times == times.sorted() && times[0] == 10, "the first line does not wait")
        #expect(Set(times).count > 15, "one after the other")
        #expect(times[19] <= 10 + LinePace.longestWait + 0.0001)
        // The next burst goes on after this one, and is on time too.
        let next = try #require(pace.arrive([20], isLastFull: true, at: 10.1)[20])
        #expect(next > times[19] - 0.0001 && next <= 10.1 + LinePace.longestWait + 0.0001)
    }

    @Test func `a line waits until it is full, but not for long`() {
        var pace = LinePace()
        #expect(pace.arrive([0], isLastFull: false, at: 0) == [0: LinePace.longestWait])
        #expect(pace.arrive([0], isLastFull: false, at: 0.1) == [0: LinePace.longestWait], "more words do not delay it")
        // The next line began, so this one is full.
        let due = pace.arrive([0, 40], isLastFull: false, at: 0.15)
        #expect(due == [0: 0.15, 40: 0.15 + LinePace.longestWait])
    }

    @Test func `a line that shows already takes its next words together`() {
        var pace = LinePace()
        _ = pace.arrive([0], isLastFull: false, at: 0)
        #expect(pace.arrive([0], isLastFull: false, at: 1) == [0: 1 + LinePace.longestWait])
        #expect(pace.arrive([0], isLastFull: false, at: 1.1) == [0: 1 + LinePace.longestWait])
    }

    @Test(arguments: [
        ("The surf", "The "), ("The surf ", "The surf "), ("surf", ""), ("", ""), ("One.\nTwo", "One.\n"), ("波が来", "波が来"),
        ("波は big", "波は "),
    ]) func `a word waits for its end`(text: String, shown: String) {
        #expect(text.wholeWords == shown)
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
                if case .code(let code) = block.kind, case .code(let all) = whole[index].kind {
                    // Its lines come one by one, and each is there as it will be.
                    #expect(code.id == all.id && code.language == all.language && all.lines.starts(with: code.lines))
                } else {
                    #expect(block.kind == whole[index].kind, "at \(Self.text[..<end].suffix(12))")
                }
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

    private func codes(_ text: String, isComplete: Bool = true) -> [AnswerDocument.Code] {
        AnswerDocument(text, isComplete: isComplete).blocks.compactMap { block in
            if case .code(let code) = block.kind { code } else { nil }
        }
    }

    @Test func `code keeps its language, its empty lines and its indent`() {
        let code = codes("- Try this:\n  ```Python title=x\n  def a():\n\n      pass\n  ```\n")
        #expect(code == [.init(id: 0, language: "python", lines: ["def a():", "", "    pass"], isClosed: true)])
    }

    @Test func `only the same fence ends code`() {
        let code = codes("````md\n```\ninside\n```\n````\n~~~\nb\n~~~\nAfter")
        #expect(code.map(\.lines) == [["```", "inside", "```"], ["b"]] && code.map(\.id) == [0, 1])
        #expect(codes("```not code``` here").isEmpty)
    }

    @Test func `code that was not ended goes on when more comes`() {
        var document = AnswerDocument("```swift\nlet a = 1\nlet b", isComplete: true)
        #expect(document.blocks[0].text == "let a = 1\nlet b")
        document.update(to: "```swift\nlet a = 1\nlet b = 2\n```\nDone", isComplete: true)
        #expect(document.blocks.map(\.text) == ["let a = 1\nlet b = 2", "Done"])
        #expect(codes("```swift\nlet a = 1\n", isComplete: false).map(\.isClosed) == [false])
    }
}

struct CodeReaderTests {
    /// What has a color, as words with their color.
    private func colors(_ language: String, _ text: String) -> [String] {
        var reader = CodeReader(language: language)
        return text.components(separatedBy: "\n").flatMap { line in
            reader.read(line).map { "\(String(decoding: Array(line.utf16)[$0.range], as: UTF16.self)): \($0.tint)" }
        }
    }

    @Test(arguments: [
        ("swift", "let a = \"b\" // c", ["let: keyword", "\"b\": text", "// c: comment"]),
        ("python", "def go(x): return 12 # é", ["def: keyword", "go: name", "return: keyword", "12: number", "# é: comment"]),
        ("rust", "fn f<'a>(c: char) { 'x' }", ["fn: keyword", "'a: name", "char: keyword", "'x': text"]),
        ("sql", "SELECT a FROM b -- all", ["SELECT: keyword", "FROM: keyword", "-- all: comment"]),
        ("json", "{\"a\": \"b\", \"c\": true}", ["\"a\": name", "\"b\": text", "\"c\": name", "true: number"]),
        ("yaml", "a-b: http://x.example/#c", ["a-b: name", "http: name"]),
        (
            "html", "<a href=\"b\">let</a>",
            ["<a: keyword", "href: name", "\"b\": text", ">: keyword", "</a: keyword", ">: keyword"]
        ),
        ("diff", "+new\n-old\n same", ["+new: added", "-old: removed"]),
        ("made-up", "let a = 1", []),
        (
            "js", "fetch(`a\nb`) /* c\nd */ let",
            ["fetch: name", "`a: text", "b`: text", "/* c: comment", "d */: comment", "let: keyword"]
        ),
        ("lua", "--[[ a\nb ]] end", ["--[[ a: comment", "b ]]: comment", "end: keyword"]),
    ]) func `code gets its colors`(language: String, text: String, expected: [String]) {
        #expect(colors(language, text) == expected)
    }

    @Test func `no line of any language breaks it, and no color goes past the line`() {
        let signs = [
            "\"", "'", "`", "\\", "/*", "*/", "//", "#", "<", ">", "<!--", "-->", "--[[", "]]", "\"\"\"", "a", "9", " ", "🌊", "é",
            ":", "$", "@", "+", "-", "(",
        ]
        var number = 7
        for language in [
            "swift", "python", "rust", "js", "json", "yaml", "html", "css", "shell", "sql", "php", "lua", "diff", "ruby", "toml",
            "md",
        ] {
            var reader = CodeReader(language: language)
            for _ in 0..<300 {
                var line = ""
                for _ in 0..<(number % 14) {
                    number = (number &* 1_103_515_245 &+ 12_345) & 0x7FFF_FFFF
                    line += signs[(number >> 8) % signs.count]
                }
                number = (number &* 1_103_515_245 &+ 12_345) & 0x7FFF_FFFF
                var place = 0
                for part in reader.read(line) {
                    #expect(part.range.lowerBound >= place && part.range.upperBound <= line.utf16.count && !part.range.isEmpty)
                    place = part.range.upperBound
                }
            }
        }
    }

    @Test func `names are written as people write them`() {
        #expect(
            ["ts", "c++", "", "brainfuck", "sh"].map(CodeReader.name) == ["TypeScript", "C++", "Text", "Brainfuck", "Shell"])
    }
}
