import Foundation
import Testing

@testable import SelancarCore

/// Every letter is half as wide as its size, so distances can be counted.
private struct PlainRuler: FormulaPicture.Ruler {
    func measure(_ text: String, _ face: FormulaPicture.Face, size: CGFloat) -> FormulaPicture.Measure {
        .init(
            width: CGFloat(text.count) * size / 2, ascent: text.isEmpty ? 0 : size * 0.7, descent: text.isEmpty ? 0 : size * 0.2)
    }
    func stretch(_ sign: String, to length: CGFloat, isWide: Bool, size: CGFloat) -> FormulaPicture.Stretched? {
        .init(
            pieces: [.init(sign: 1, offset: .zero)],
            measure: isWide
                ? .init(width: length, ascent: size * 0.7, descent: 0) : .init(width: size / 2, ascent: length, descent: 0))
    }
    func large(_ sign: String, size: CGFloat) -> FormulaPicture.Stretched? {
        stretch(sign, to: size * 1.4, isWide: false, size: size)
    }
}

struct FormulaTests {
    private func picture(_ source: String, isAlone: Bool = true) throws -> FormulaPicture {
        try FormulaPicture(Formula(reading: source), size: 10, isAlone: isAlone, ruler: PlainRuler())
    }

    /// The signs with the height of their line and their size.
    private func texts(_ source: String, isAlone: Bool = true) throws -> [(String, CGPoint, CGFloat)] {
        try picture(source, isAlone: isAlone).marks.compactMap {
            if case .text(let text, _, let size, let at) = $0 { (FormulaSigns.plain(text), at, size) } else { nil }
        }
    }

    // MARK: In an answer

    @Test func `formulas between words are found and money is not`() {
        func formulas(_ text: String) -> [String] { AnswerDocument(text).blocks.flatMap(\.runs).compactMap(\.formula) }
        #expect(formulas("Then $x^2$ is \\(y + 1\\), and $n$.") == ["x^2", "y + 1", "n"])
        #expect(formulas("**Energy:** $E = mc^2$") == ["E = mc^2"])
        guard case .row(let cells, _, _)? = AnswerDocument("| a | $|x|$ |").blocks.first?.kind else {
            Issue.record("no row"); return
        }
        #expect(cells.count == 2 && cells.last?.first?.formula == "|x|")
        for text in [
            "It costs $5 and $10 more.", "Between $5-$10 or US$5", "$1,000 per person, or $20 less", "Set $HOME/$PATH now",
            "`$x$` in code", "A price of \\$5 and \\$6", "From 5$ to 10$", "Only $", "$ x $", "See \\[1\\]",
        ] {
            #expect(formulas(text).isEmpty, "\(text)")
            #expect(!AnswerDocument(text).blocks[0].text.isEmpty)
        }
        #expect(AnswerDocument("It costs $5 and $10 more.").blocks[0].text == "It costs $5 and $10 more.")
        #expect(AnswerDocument("Then $x^2$ here").blocks[0].text == "Then $x^2$ here")
    }

    @Test func `formulas alone on their lines are blocks`() {
        for text in ["$$x = 1$$", "$$\nx = 1\n$$", "\\[ x = 1 \\]", "\\[\nx = 1\n\\]", "  $$x = 1$$.", "```math\nx = 1\n```"] {
            let blocks = AnswerDocument(text).blocks
            #expect(blocks.count == 1, "\(text)")
            guard case .code(let code)? = blocks.first?.kind else { Issue.record("\(text)"); continue }
            #expect(code.language == AnswerDocument.formula && code.isClosed)
            #expect(code.lines.joined().trimmingCharacters(in: .whitespaces) == "x = 1")
        }
        let aligned = AnswerDocument("Look:\n\\begin{align*}\na &= b \\\\\nc &= d\n\\end{align*}\nDone").blocks
        #expect(aligned.count == 3 && aligned[1].text.hasPrefix("\\begin{align*}") && aligned[1].text.hasSuffix("\\end{align*}"))
        #expect(AnswerDocument("$$x$$ is what we want").blocks.first?.runs.first?.formula == "x")
    }

    @Test func `no sign of a formula shows while it arrives and nothing before it changes`() {
        let text = """
            The area is $\\pi r^2$ and costs $5 for each \\(m^2\\), so:
            $$
            A = \\frac{1}{2} b h
            $$
            and \\[ x \\]
            \\begin{cases} a \\\\ b \\end{cases}
            Then $a_1 + a_2 = 3$ ends it, **and $x$ too**.
            """
        var growing = AnswerDocument(""), before: [AnswerDocument.Block] = []
        for end in text.indices {
            growing.update(to: String(text[...end]), isComplete: false)
            let runs = growing.blocks.flatMap(\.runs)
            for run in runs where run.formula == nil {
                #expect(!run.text.contains("\\") && !run.text.contains("^"), "\(run.text)")
            }
            // All blocks but the last are as they were.
            for (index, block) in before.dropLast().enumerated() where index < growing.blocks.count {
                #expect(growing.blocks[index] == block)
            }
            // Runs only get longer.
            if before.count == growing.blocks.count, let old = before.last, let new = growing.blocks.last, old.kind == .paragraph
            {
                #expect(new.text.hasPrefix(old.text), "\(old.text) | \(new.text)")
            }
            before = growing.blocks
        }
        growing.update(to: text, isComplete: true)
        #expect(growing == AnswerDocument(text))
    }

    // MARK: Reading

    @Test func `the usual formulas are read`() throws {
        for source in Self.usual { #expect(throws: Never.self, "\(source)") { try picture(source) } }
    }

    @Test func `what cannot be read is no formula`() {
        for source in [
            "", "\\frac{1}", "x^", "{x", "x}", "\\unknown{x}", "\\left( x", "\\begin{cases} x", "x^2^3", "$", "\\sqrt[3",
            "a & \\end{b}",
        ] {
            #expect(throws: Formula.Problem.self, "\(source)") { try Formula(reading: source) }
        }
        #expect(throws: Formula.Problem.tooLarge) { try Formula(reading: String(repeating: "{", count: 500)) }
        #expect(throws: Formula.Problem.tooLarge) { try Formula(reading: String(repeating: "x", count: 3_000)) }
    }

    @Test func `nonsense never crashes`() {
        let parts =
            Self.usual.flatMap { $0.map(String.init) } + [
                "\\", "{", "}", "^", "_", "&", "\\\\", "\\left", "\\right", "\\begin{", "\\end{", "é", "👩‍👩‍👧",
            ]
        var random = SystemRandomNumberGenerator()
        for _ in 0..<4_000 {
            let source = (0..<Int.random(in: 1...30, using: &random)).map { _ in parts.randomElement(using: &random)! }.joined()
            _ = try? picture(source)
            _ = (try? Formula(reading: source))?.words
            _ = AnswerDocument("$\(source)$ and $$\(source)")
        }
    }

    // MARK: Where things stand

    @Test func `a power stands higher and is smaller, and an index lower`() throws {
        let signs = try texts("x^2_i")
        #expect(signs.map(\.0) == ["x", "2", "i"])
        #expect(signs[1].1.y > 0 && signs[2].1.y < 0 && signs[1].2 == 7 && signs[2].2 == 7)
        #expect(signs[1].1.x >= 5)
    }

    @Test func `a fraction has a line between its parts`() throws {
        let picture = try picture("\\frac{a+b}{c}")
        guard case .bar(let bar)? = picture.marks.last else { Issue.record("no line"); return }
        let signs = try texts("\\frac{a+b}{c}")
        #expect(signs[0].1.y > bar.maxY && (signs.last?.1.y ?? 0) + 7 < bar.minY + 0.01)
        #expect(bar.width >= 15 && picture.width >= bar.maxX)
    }

    @Test func `the limits of a sum are above and below it, but beside it within a line`() throws {
        let alone = try texts("\\sum_{i}^{n} x"), beside = try texts("\\sum_{i}^{n} x", isAlone: false)
        #expect(alone[0].1.y > 10 || alone[1].1.y > 10)
        #expect(beside.allSatisfy { $0.1.y < 10 })
    }

    @Test func `a minus before a number has no room and one between has`() throws {
        let sign = try texts("-1"), between = try texts("a-1")
        #expect(sign[1].1.x - sign[0].1.x == 5)
        #expect(between[2].1.x - between[1].1.x > 6)
    }

    @Test func `lines meet at their sign`() throws {
        let signs = try texts("\\begin{aligned} a + b &= c \\\\ d &= e \\end{aligned}").filter { $0.0 == "=" }
        #expect(signs.count == 2 && abs(signs[0].1.x - signs[1].1.x) < 0.001 && signs[0].1.y - signs[1].1.y > 9)
    }

    @Test func `a formula is said in words`() throws {
        #expect(
            try Formula(reading: "a^2 + b^2 = c^2").words
                == "a squared + b squared = c squared".replacing("+", with: "plus").replacing("=", with: "equals"))
        #expect(try Formula(reading: "\\frac{1}{2}").words == "1 over 2")
        #expect(try Formula(reading: "\\sqrt{x+1}").words == "square root of x plus 1 end of root")
        #expect(try Formula(reading: "\\sum_{i=1}^{n} i").words == "sum from i equals 1 to n of i")
    }

    static let usual = [
        "E = mc^2", "a^2 + b^2 = c^2", "x = \\frac{-b \\pm \\sqrt{b^2 - 4ac}}{2a}", "\\sum_{i=1}^{n} i = \\frac{n(n+1)}{2}",
        "\\int_0^\\infty e^{-x^2}\\,dx = \\frac{\\sqrt{\\pi}}{2}", "\\lim_{x \\to 0} \\frac{\\sin x}{x} = 1",
        "f'(x) = 2x, \\quad f''(x) = 2",
        "\\begin{pmatrix} a & b \\\\ c & d \\end{pmatrix}^{-1}", "\\begin{bmatrix} 1 & 0 \\\\ 0 & 1 \\\\ \\end{bmatrix}",
        "|x| = \\begin{cases} x & \\text{if } x \\ge 0 \\\\ -x & \\text{otherwise} \\end{cases}",
        "\\begin{align*} (a+b)^2 &= a^2 + 2ab + b^2 \\\\[4pt] &= c \\end{align*}", "a &= b \\\\ c &= d",
        "\\left( \\frac{a}{b} \\right)^{n}", "\\left\\{ x \\in \\mathbb{R} \\,\\middle|\\, x > 0 \\right\\}",
        "\\hat{y} = \\hat\\beta_0 + \\beta_1 x",
        "\\vec{F} = m\\vec{a}", "\\overline{AB}", "\\widehat{ABC} = 90^\\circ", "\\underbrace{a + \\dots + a}_{n \\text{ times}}",
        "\\binom{n}{k} = \\frac{n!}{k!(n-k)!}", "P(A \\mid B) = \\frac{P(B \\mid A)\\,P(A)}{P(B)}",
        "\\nabla \\cdot \\mathbf{E} = \\frac{\\rho}{\\varepsilon_0}",
        "i\\hbar\\frac{\\partial}{\\partial t}\\Psi = \\hat{H}\\Psi", "e^{i\\pi} + 1 = 0", "\\sqrt[3]{27} = 3",
        "x_1, x_2, \\ldots, x_n",
        "A \\subseteq B \\iff \\forall x\\,(x \\in A \\Rightarrow x \\in B)",
        "\\operatorname{softmax}(z)_i = \\frac{e^{z_i}}{\\sum_{j} e^{z_j}}",
        "\\underset{\\theta}{\\operatorname{argmin}}\\; L(\\theta)", "a \\not= b", "\\text{H}_2\\text{O}",
        "2{,}500 \\times 1.19 = 2{,}975 \\text{ €}",
        "\\xrightarrow{k_1}", "\\boxed{x = 42}", "\\displaystyle \\prod_{k=1}^{n} k", "\\mathcal{O}(n \\log n)",
        "x \\equiv 3 \\pmod{7}",
        "\\big( \\Big[ \\bigg\\{ x \\bigg\\} \\Big] \\big)", "\\frac{d}{dx}\\left[ \\ln(x) \\right]_{x=1}",
        "\\begin{array}{c|c} a & b \\\\ \\hline 1 & 2 \\end{array}",
        "\\cancel{x}", "\\sum_{\\substack{i \\\\ j}} a_{ij}", "50\\%", "\\{1, 2\\}", "\\therefore x \\approx 3.14",
        "{n \\over k}".replacing("\\over", with: "/"),
        "\\iint_D f\\,dA", "\\| x \\|_2", "x^{\\prime}", "\\overset{!}{=}", "\\tag{1} x", "x'^2",
    ]
}
