import AppKit
import SelancarCore
import Testing

@testable import Selancar

/// Formulas between the words of an answer, and alone on their lines.
extension AppTests {
    @Suite struct FormulaAnswerTests {
        private func shown(_ text: String, in view: AnswerTextView = .make(), isComplete: Bool = true) -> AnswerTextView {
            view.show(text, isComplete: isComplete)
            view.setFrameSize(CGSize(width: 500, height: view.height(for: 500)))
            view.layoutSubtreeIfNeeded()
            return view
        }

        private func rooms(_ view: AnswerTextView) -> [FormulaRoom] {
            var found: [FormulaRoom] = []
            guard let storage = view.textStorage else { return [] }
            storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
                if let room = value as? FormulaRoom { found.append(room) }
            }
            return found
        }

        @Test func `a usual formula fits into its line and a high one makes room`() throws {
            let words = shown("The area is small here").frame.height
            for formula in ["x^2", "a_1 + b", "\\sqrt{x}", "\\frac{1}{2}", "\\hat{y}", "\\pi r^2"] {
                let view = shown("The area is $\(formula)$ here")
                #expect(rooms(view).count == 1 && view.frame.height == words, "\(formula)")
            }
            #expect(shown("So $\\begin{pmatrix} a \\\\ b \\\\ c \\end{pmatrix}$ here").frame.height > words + 15)
        }

        @Test func `a formula stays the same while words follow it`() throws {
            let view = shown("With $x^2$ and", isComplete: false)
            let before = try #require(rooms(view).first)
            _ = shown("With $x^2$ and more words", in: view, isComplete: false)
            #expect(rooms(view).first === before)
            _ = shown("With $x^2$ and more words, $\\begin{pmatrix} a \\\\ b \\\\ c \\end{pmatrix}$", in: view)
            #expect(rooms(view).count == 2 && rooms(view).first === before)
            #expect(
                view.frame.height
                    == shown("With $x^2$ and more words, $\\begin{pmatrix} a \\\\ b \\\\ c \\end{pmatrix}$").frame.height)
        }

        @Test func `formulas are copied as they were written`() {
            let view = shown("With $x^2$ and\n$$\na = b\n$$\nDone")
            view.selectAll(nil)
            #expect(view.selectedWords == "With $x^2$ and\n$$\na = b\n$$\nDone\n")
        }

        @Test func `a formula alone has a box and what cannot be read stays text`() throws {
            let view = shown("$$\n\\frac{a}{b}\n$$")
            let box = try #require(view.boxes[0] as? FormulaBox)
            #expect(box.accessibilityValue() as? String == "a over b" && box.frame.height > 40)
            #expect(shown("$$\n\\nothing{a}\n$$").boxes[0] is CodeBox)
            let text = shown("With $\\nothing{a}$ here")
            #expect(rooms(text).isEmpty && text.string.hasPrefix("With $\\nothing{a}$ here"))
        }

        @Test func `a formula wider than its line gets smaller and one alone moves sideways`() {
            let long = (1...60).map { "x_{\($0)}" }.joined(separator: " + ")
            let view = shown("$\(long.prefix(380))$")
            #expect(view.frame.width == 500)
            #expect(shown("$$\n\(long)\n$$").boxes[0]?.frame.width == 500)
        }

        @Test func `the font of macOS has what grows`() throws {
            let font = try #require(MathFont.shared)
            for sign in ["(", ")", "[", "{", "|", "√", "⌊", "⟨"] {
                for height in [30.0, 80, 300] {
                    let tall = try #require(font.stretch(sign, to: height, isWide: false, size: 17), "\(sign)")
                    let found = tall.measure.ascent + tall.measure.descent
                    // Angles do not grow without end.
                    #expect(sign == "⟨" || abs(found - height) < 17, "\(sign) \(height): \(found)")
                }
            }
            #expect(try #require(font.large("∑", size: 17)).measure.ascent > font.measure("∑", .signs, size: 17).ascent)
        }
    }
}
