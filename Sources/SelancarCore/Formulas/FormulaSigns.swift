import Foundation

/// The names of signs, and the letters of each kind of writing.
enum FormulaSigns {
    enum Face { case italic, upright, bold, boldItalic, double, script, fraktur, sans, mono }

    private static func table(_ kind: Formula.Kind, _ text: String) -> [(String, (String, Formula.Kind))] {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        return stride(from: 0, to: words.count - 1, by: 2).map { (words[$0], (words[$0 + 1], kind)) }
    }

    static let signs: [String: (String, Formula.Kind)] = Dictionary(
        table(
            .ordinary,
            """
            alpha α beta β gamma γ delta δ epsilon ϵ varepsilon ε zeta ζ eta η theta θ vartheta ϑ iota ι kappa κ varkappa ϰ lambda λ
            mu μ nu ν xi ξ omicron ο pi π varpi ϖ rho ρ varrho ϱ sigma σ varsigma ς tau τ upsilon υ phi ϕ varphi φ chi χ psi ψ
            omega ω Gamma Γ Delta Δ Theta Θ Lambda Λ Xi Ξ Pi Π Sigma Σ Upsilon Υ Phi Φ Psi Ψ Omega Ω
            infty ∞ partial ∂ nabla ∇ forall ∀ exists ∃ nexists ∄ emptyset ∅ varnothing ∅ neg ¬ lnot ¬ ell ℓ hbar ℏ hslash ℏ
            Re ℜ Im ℑ wp ℘ aleph ℵ beth ℶ imath ı jmath ȷ angle ∠ measuredangle ∡ triangle △ square □ Box □ blacksquare ■
            top ⊤ bot ⊥ prime ′ dots … ldots … cdots ⋯ vdots ⋮ ddots ⋱ dotsc … dotsb ⋯ dotsm ⋯ dotso …
            clubsuit ♣ diamondsuit ♢ heartsuit ♡ spadesuit ♠ sharp ♯ flat ♭ natural ♮ checkmark ✓ degree ° complement ∁ mho ℧
            S § P ¶ pounds £ euro € copyright © dag † therefore ∴ because ∵ surd √ vert | Vert ‖ backslash \\ lbrace { rbrace } diagup ╱
            """)
            + table(
                .binary,
                """
                pm ± mp ∓ times × div ÷ cdot ⋅ ast ∗ star ⋆ circ ∘ bullet ∙ cup ∪ cap ∩ uplus ⊎ sqcup ⊔ sqcap ⊓ vee ∨ lor ∨ wedge ∧
                land ∧ setminus ∖ smallsetminus ∖ oplus ⊕ ominus ⊖ otimes ⊗ oslash ⊘ odot ⊙ dagger † ddagger ‡ wr ≀ amalg ⨿ diamond ⋄
                bigtriangleup △ bigtriangledown ▽ triangleleft ◁ triangleright ▷ ltimes ⋉ rtimes ⋊ boxplus ⊞ boxtimes ⊠ boxdot ⊡
                bigcirc ◯ centerdot ⋅
                """)
            + table(
                .relation,
                """
                leq ≤ le ≤ leqslant ⩽ geq ≥ ge ≥ geqslant ⩾ neq ≠ ne ≠ lt < gt > ll ≪ gg ≫ lll ⋘ ggg ⋙ equiv ≡ sim ∼ simeq ≃ approx ≈
                approxeq ≊ cong ≅ propto ∝ asymp ≍ doteq ≐ triangleq ≜ coloneqq ≔ coloneq ≔ eqqcolon ≕ prec ≺ succ ≻ preceq ⪯ succeq ⪰
                subset ⊂ supset ⊃ subseteq ⊆ supseteq ⊇ subsetneq ⊊ supsetneq ⊋ nsubseteq ⊈ sqsubseteq ⊑ sqsupseteq ⊒ in ∈ notin ∉ ni ∋
                mid ∣ nmid ∤ parallel ∥ nparallel ∦ perp ⟂ vdash ⊢ dashv ⊣ models ⊨ vDash ⊨ Vdash ⊩ smile ⌣ frown ⌢ bowtie ⋈
                to → rightarrow → gets ← leftarrow ← leftrightarrow ↔ Rightarrow ⇒ Leftarrow ⇐ Leftrightarrow ⇔ uparrow ↑ downarrow ↓
                updownarrow ↕ Uparrow ⇑ Downarrow ⇓ mapsto ↦ longmapsto ⟼ longrightarrow ⟶ longleftarrow ⟵ longleftrightarrow ⟷
                Longrightarrow ⟹ Longleftarrow ⟸ Longleftrightarrow ⟺ implies ⟹ impliedby ⟸ iff ⟺ hookrightarrow ↪ hookleftarrow ↩
                rightharpoonup ⇀ rightharpoondown ⇁ leftharpoonup ↼ leftharpoondown ↽ rightleftharpoons ⇌ leftrightharpoons ⇋
                nearrow ↗ searrow ↘ swarrow ↙ nwarrow ↖ rightsquigarrow ⇝ leadsto ⇝ twoheadrightarrow ↠ rightrightarrows ⇉
                lesssim ≲ gtrsim ≳ nleq ≰ ngeq ≱ nless ≮ ngtr ≯ colon : rightleftarrows ⇄ circlearrowright ↻ circlearrowleft ↺
                """)
            + table(.open, "langle ⟨ lfloor ⌊ lceil ⌈ lvert | lVert ‖ lbrack [ llbracket ⟦ lgroup ⟮")
            + table(.close, "rangle ⟩ rfloor ⌋ rceil ⌉ rvert | rVert ‖ rbrack ] rrbracket ⟧ rgroup ⟯"),
        uniquingKeysWith: { first, _ in first })

    static let large: [String: (String, Bool)] = [
        "sum": ("∑", true), "prod": ("∏", true), "coprod": ("∐", true), "int": ("∫", false), "iint": ("∬", false),
        "iiint": ("∭", false), "oint": ("∮", false), "oiint": ("∯", false), "bigcup": ("⋃", true), "bigcap": ("⋂", true),
        "bigvee": ("⋁", true), "bigwedge": ("⋀", true), "bigoplus": ("⨁", true), "bigotimes": ("⨂", true),
        "bigodot": ("⨀", true), "biguplus": ("⨄", true), "bigsqcup": ("⨆", true),
    ]

    static let names: Set<String> = [
        "sin", "cos", "tan", "cot", "sec", "csc", "sinh", "cosh", "tanh", "coth", "arcsin", "arccos", "arctan", "log", "ln",
        "lg", "exp", "arg", "deg", "dim", "ker", "hom",
    ]
    static let namesWithLimits: [String: String] = [
        "lim": "lim", "max": "max", "min": "min", "sup": "sup", "inf": "inf", "limsup": "lim sup", "liminf": "lim inf",
        "det": "det", "gcd": "gcd", "Pr": "Pr", "argmax": "arg max", "argmin": "arg min",
    ]

    static let accents: [String: (String, Bool)] = [
        "hat": ("\u{302}", false), "widehat": ("\u{302}", true), "tilde": ("\u{303}", false), "widetilde": ("\u{303}", true),
        "bar": ("\u{304}", false), "dot": ("\u{307}", false), "ddot": ("\u{308}", false), "vec": ("\u{20D7}", false),
        "check": ("\u{30C}", false), "breve": ("\u{306}", false), "acute": ("\u{301}", false), "grave": ("\u{300}", false),
        "mathring": ("\u{30A}", false),
    ]
    static let lines: [String: (String, Bool)] = [
        "overline": ("\u{305}", true), "underline": ("\u{332}", false), "overbrace": ("⏞", true), "underbrace": ("⏟", false),
        "overrightarrow": ("→", true), "overleftarrow": ("←", true), "overleftrightarrow": ("↔", true),
    ]
    static let arrows: [String: String] = [
        "xrightarrow": "→", "xleftarrow": "←", "xRightarrow": "⇒", "xLeftarrow": "⇐", "xleftrightarrow": "↔", "xmapsto": "↦",
        "xrightleftharpoons": "⇌",
    ]
    static let faces: [String: Face] = [
        "mathrm": .upright, "mathbf": .bold, "mathit": .italic, "mathbb": .double, "mathcal": .script, "mathscr": .script,
        "mathfrak": .fraktur, "mathsf": .sans, "mathtt": .mono, "boldsymbol": .boldItalic, "bm": .boldItalic,
        "mathnormal": .italic,
        "Bbb": .double, "bf": .bold, "rm": .upright,
    ]
    static let spaces: [String: Double] = [
        ",": 3 / 18, "thinspace": 3 / 18, ":": 4 / 18, ">": 4 / 18, "medspace": 4 / 18, ";": 5 / 18, "thickspace": 5 / 18,
        "!": -3 / 18, "negthinspace": -3 / 18, " ": 0.25, "\n": 0.25, "quad": 1, "qquad": 2, "enspace": 0.5, "hfill": 1,
    ]
    /// They change nothing that is seen here.
    static let ignored: Set<String> = [
        "nonumber", "notag", "hline", "mathstrut", "strut", "allowbreak", "nobreak", "null", "relax", "centering", "/",
    ]
    static let texts: Set<String> = [
        "text", "textrm", "textnormal", "mbox", "hbox", "textit", "textbf", "textsf", "texttt", "textup",
    ]

    static let negated: [String: String] = [
        "=": "≠", "∈": "∉", "∋": "∌", "∃": "∄", "⊂": "⊄", "⊃": "⊅", "⊆": "⊈", "⊇": "⊉", "≡": "≢", "≤": "≰", "≥": "≱", "<": "≮",
        ">": "≯", "∼": "≁", "≈": "≉", "≅": "≇", "∣": "∤", "∥": "∦", "→": "↛", "⇒": "⇏",
    ]

    // MARK: Letters

    /// The first capital, small letter and digit of each kind among the signs for mathematics.
    private static func starts(_ face: Face) -> (upper: UInt32, lower: UInt32, digit: UInt32?) {
        switch face {
        case .upright: (0x41, 0x61, nil)
        case .bold: (0x1D400, 0x1D41A, 0x1D7CE)
        case .italic: (0x1D434, 0x1D44E, nil)
        case .boldItalic: (0x1D468, 0x1D482, 0x1D7CE)
        case .script: (0x1D49C, 0x1D4B6, nil)
        case .fraktur: (0x1D504, 0x1D51E, nil)
        case .double: (0x1D538, 0x1D552, 0x1D7D8)
        case .sans: (0x1D5A0, 0x1D5BA, 0x1D7E2)
        case .mono: (0x1D670, 0x1D68A, 0x1D7F6)
        }
    }

    /// Some had a place of their own before the others came.
    private static let elsewhere: [UInt32: UInt32] = [
        0x1D455: 0x210E, 0x1D49D: 0x212C, 0x1D4A0: 0x2130, 0x1D4A1: 0x2131, 0x1D4A3: 0x210B, 0x1D4A4: 0x2110, 0x1D4A7: 0x2112,
        0x1D4A8: 0x2133, 0x1D4AD: 0x211B, 0x1D4BA: 0x212F, 0x1D4BC: 0x210A, 0x1D4C4: 0x2134, 0x1D506: 0x212D, 0x1D50B: 0x210C,
        0x1D50C: 0x2111, 0x1D515: 0x211C, 0x1D51D: 0x2128, 0x1D53A: 0x2102, 0x1D53F: 0x210D, 0x1D545: 0x2115, 0x1D547: 0x2119,
        0x1D548: 0x211A, 0x1D549: 0x211D, 0x1D551: 0x2124,
    ]
    /// Greek letters that stand apart from the row, with their place in it.
    private static let greekEnds: [UInt32: UInt32] = [0x3F5: 27, 0x3D1: 28, 0x3F0: 29, 0x3D5: 30, 0x3F1: 31, 0x3D6: 32]

    static func letter(_ character: Character, _ face: Face) -> String {
        guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1 else { return String(character) }
        let value = scalar.value
        let (upper, lower, digit) = starts(face)
        var found: UInt32?
        switch value {
        case 0x41...0x5A: found = upper + value - 0x41
        case 0x61...0x7A: found = lower + value - 0x61
        case 0x30...0x39: found = digit.map { $0 + value - 0x30 }
        case 0x3B1...0x3C9, 0x3F5, 0x3D1, 0x3F0, 0x3D5, 0x3F1, 0x3D6:
            let place = greekEnds[value] ?? value - 0x3B1
            if face == .italic || face == .sans { found = 0x1D6FC + place }
            if face == .bold { found = 0x1D6C2 + place }
            if face == .boldItalic { found = 0x1D736 + place }
        case 0x391...0x3A9:
            if face == .bold { found = 0x1D6A8 + value - 0x391 }
            if face == .boldItalic { found = 0x1D71C + value - 0x391 }
        default: break
        }
        guard let found, let sign = Unicode.Scalar(elsewhere[found] ?? found) else { return String(character) }
        return String(Character(sign))
    }

    /// The plain letter again, for the ear.
    static func plain(_ sign: String) -> String { sign.precomposedStringWithCompatibilityMapping }
}
