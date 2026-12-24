import AppKit
import SelancarCore
import Testing

@testable import Selancar

/// Code between the words of an answer.
@Suite struct AnswerBoxTests {
    private static func code(_ count: Int, _ language: String = "swift") -> String {
        "```\(language)\n" + (0..<count).map { "let value\($0) = \"\($0)\"\n" }.joined() + "```\n"
    }

    /// An answer as wide as it would be in a chat.
    private func shown(_ text: String, width: CGFloat = 600, isComplete: Bool = true) -> AnswerTextView {
        let view = AnswerTextView.make()
        view.show(text, isComplete: isComplete)
        view.setFrameSize(CGSize(width: width, height: view.height(for: width)))
        view.layoutSubtreeIfNeeded()
        return view
    }

    private func box(_ view: AnswerTextView, _ id: Int = 0) throws -> CodeBox { try #require(view.boxes[id] as? CodeBox) }

    @Test func `code has its place between the words, and none lies over another`() throws {
        let view = shown("Before\n\n" + Self.code(3) + "\nBetween\n\n" + Self.code(40) + "\nAfter")
        let first = try box(view).frame, second = try box(view, 1).frame
        let words = try #require(view.textStorage?.string as NSString?)
        func top(_ word: String) -> CGFloat { view.top(ofCharacter: words.range(of: word).location) }
        #expect(first.minY >= 17 && first.width == 600 && first.height == 36 + 3 * CodeBox.lineHeight + 12)
        #expect(top("Between") + 8 >= first.maxY && second.minY >= top("Between") + 17)
        #expect(top("After") + 8 >= second.maxY && view.frame.height > second.maxY + 15)
    }

    @Test func `a line that is there keeps its place while more arrives, with its colors`() throws {
        let whole = Self.code(12) + "The end"
        let view = AnswerTextView.make()
        var tops: [Int: CGFloat] = [:], seen = 0
        for end in whole.indices {
            view.show(String(whole[..<end]), isComplete: false)
            view.setFrameSize(CGSize(width: 500, height: view.height(for: 500)))
            guard let box = view.boxes[0] as? CodeBox else { continue }
            view.layoutSubtreeIfNeeded()
            let text = try #require(box.text.textStorage), manager = try #require(box.text.layoutManager)
            for line in 0..<(text.length == 0 ? 0 : text.string.split(separator: "\n").count) {
                let start = (text.string as NSString).range(of: "let value\(line) ").location
                let rect = manager.lineFragmentRect(forGlyphAt: manager.glyphIndexForCharacter(at: start), effectiveRange: nil)
                let top = box.text.convert(rect.origin, to: view).y
                #expect(tops[line] == nil || tops[line] == top)
                #expect(rect.height == CodeBox.lineHeight)
                tops[line] = top
                seen = max(seen, line + 1)
                let color = text.attribute(.foregroundColor, at: start, effectiveRange: nil) as? NSColor
                #expect(color.flatMap { Shade($0.cgColor) } == Shade(Theme.code(.keyword).ns(.standard).cgColor))
            }
        }
        #expect(seen == 12)
    }

    @Test func `long code is folded, opens to all of it and folds again`() throws {
        let view = shown(Self.code(400) + "After")
        let folds = view.folds, box = try box(view), low = view.height(for: 600)
        func lines() -> Int { box.text.string.split(separator: "\n").count }
        #expect(lines() == CodeBox.folded)
        box.toggleFold()
        #expect(lines() == 400 && view.height(for: 600) == low + CGFloat(400 - CodeBox.folded) * CodeBox.lineHeight)
        #expect(folds.isOpen("code .0"), "the chat remembers it")
        box.toggleFold()
        #expect(lines() == CodeBox.folded && view.height(for: 600) == low && !folds.isOpen("code .0"))
        #expect(box.words.hasSuffix("let value399 = \"399\""), "a copy has all of it, folded or not")
    }

    @Test func `long lines stay in one row until somebody wraps them`() throws {
        let view = shown("```\n" + String(repeating: "word ", count: 200) + "\n```")
        let box = try box(view), low = view.height(for: 600)
        #expect(box.frame.height == 36 + CodeBox.lineHeight + 12 && box.text.frame.width > 5_000)
        box.toggleWrap()
        view.setFrameSize(CGSize(width: 600, height: view.height(for: 600)))
        view.layoutSubtreeIfNeeded()
        #expect(view.height(for: 600) > low + 8 * CodeBox.lineHeight && box.text.frame.width == 600)
        #expect(view.height(for: 300) > view.height(for: 600))
    }

    @Test func `selected code is copied as text`() throws {
        let view = shown("Before\n\n" + Self.code(2) + "After")
        view.setSelectedRange(NSRange(location: 0, length: view.textStorage?.length ?? 0))
        #expect(view.selectedWords == "Before\nlet value0 = \"0\"\nlet value1 = \"1\"\nAfter\n")
        view.setSelectedRange(NSRange(location: 0, length: 6))
        #expect(view.selectedWords == nil, "words alone are copied as always")
    }

    @Test func `changes have a sign and a ground of their own`() throws {
        let box = try box(shown("```diff\n+new\n-old\n same\n```"))
        #expect(box.text.marks == [0: .added, 1: .removed] && box.text.string == "+new\n-old\n same")
    }

    @Test func `a huge line or a huge block stays quick and is cut only for the eye`() throws {
        let line = String(repeating: "x", count: 300_000)
        let box = try box(shown("```json\n\(line)\n```"))
        #expect(box.words == line && box.text.string.count < 6_000)
        let many = try self.box(shown(Self.code(50_000)))
        #expect(many.text.string.split(separator: "\n").count == CodeBox.folded)
    }

    @Test func `VoiceOver finds the code, its language and its length`() throws {
        let view = shown("Before\n\n" + Self.code(2) + "After"), box = try box(view)
        #expect(box.accessibilityLabel() == "Code, Swift, 2 lines")
        #expect(view.accessibilityChildren()?.contains { $0 as? NSView === box } == true)
    }
}
