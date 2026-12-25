/// A color for the light and the dark side, and for both with Increase Contrast.
public struct Tone: Hashable, Sendable {
    public var light, dark, strongLight, strongDark: Shade

    public init(light: Shade, dark: Shade, strongLight: Shade? = nil, strongDark: Shade? = nil) {
        (self.light, self.dark) = (light, dark)
        (self.strongLight, self.strongDark) = (strongLight ?? light, strongDark ?? dark)
    }

    /// - Parameters:
    ///   - strong: The color with Increase Contrast, light and dark.
    ///   - strongAlpha: How much of it is seen then.
    public init(
        _ light: UInt32, _ dark: UInt32, alpha: (Double, Double) = (1, 1), strong: (UInt32, UInt32)? = nil,
        strongAlpha: Double? = nil
    ) {
        self.init(
            light: Shade(light, alpha: alpha.0), dark: Shade(dark, alpha: alpha.1),
            strongLight: Shade(strong?.0 ?? light, alpha: strongAlpha ?? alpha.0),
            strongDark: Shade(strong?.1 ?? dark, alpha: strongAlpha ?? alpha.1))
    }

    public subscript(side: Side) -> Shade {
        get {
            switch (side.isDark, side.isStrong) {
            case (false, false): light
            case (true, false): dark
            case (false, true): strongLight
            case (true, true): strongDark
            }
        }
        set {
            switch (side.isDark, side.isStrong) {
            case (false, false): light = newValue
            case (true, false): dark = newValue
            case (false, true): strongLight = newValue
            case (true, true): strongDark = newValue
            }
        }
    }
}

/// Light or dark, usual or with Increase Contrast.
public struct Side: Hashable, Sendable, CaseIterable {
    public var isDark, isStrong: Bool
    public init(isDark: Bool, isStrong: Bool = false) { (self.isDark, self.isStrong) = (isDark, isStrong) }
    public static let allCases = [false, true].flatMap { dark in [false, true].map { Side(isDark: dark, isStrong: $0) } }
}

/// The colors of a theme, by what they are for. Which one is used where stands in `Theme` of the app.
///
/// Warnings, groups, charts and code are not in here: they mean something and are the same in every theme.
public struct Palette: Hashable, Sendable {
    public enum Role: Int, CaseIterable, Sendable {
        case chrome, surface, panel, input, highlight, bubble, glassTint, glassCover
        case ink, quiet, accent, onAccent, switchOn, switchOff, knobOff, iconTile
        case selected, hover, field, bar, barHover, hairline, strongEdge, floatingEdge, selection
        case glow, shadow, veil
        /// Over the frame of the window: the sidebar and the side panel, then the page. In the standard look they are solid.
        case panelLayer, pageLayer
        case symbol
        case logoLowerTail, logoLowerHead, logoUpperTail, logoUpperHead, logoLower, logoUpper
    }

    private var tones: [Tone]
    /// What means something and is the same in every theme is then as strong as with Increase Contrast.
    public internal(set) var isOnPicture = false
    /// The color of the page, for what stands on a bar that has it.
    public internal(set) var pageGround: Shade?
    /// How much of a card, or of the row below the pointer, is left on a picture. There all of them step back together, so
    /// that less of the picture has to be covered. A side that is missing keeps all of it.
    var shareOnPicture: [Side: Double] = [:]
    /// How strong the line around a selected tab is. A tab below the pointer has none, and the open one the hairline: three
    /// washes alone are too close to each other in many themes.
    public static let selectedLine = 0.45
    static let washes = [Role.selected, .hover, .field, .bar]
    /// The colors of the frame, from one end of the window to the other. None in the standard look.
    public internal(set) var stops: [Tone] = []
    public internal(set) var direction = Blend.usualDirection

    public subscript(role: Role) -> Tone {
        get { tones[role.rawValue] }
        set { tones[role.rawValue] = newValue }
    }

    private init(_ tone: (Role) -> Tone) { tones = Role.allCases.map(tone) }

    /// The look Selancar comes with: navy tints the frame, and the accent is only for what is active.
    public static let selancar = Palette { role in
        switch role {
        case .chrome: Tone(0xE9EDF4, 0x040609)
        case .surface, .pageLayer: Tone(0xFCFDFF, 0x070A10)
        case .panel, .panelLayer: Tone(0xF3F6FA, 0x080B12)
        case .input: Tone(0xFFFFFF, 0x111723)
        case .highlight: Tone(0xFFFFFF, 0x14213D)
        case .bubble: Tone(0xE4ECF8, 0x14213D)
        case .glassTint: Tone(0xF6F9FD, 0x05070C, alpha: (0.6, 0.6))
        case .glassCover: Tone(0xF8FBFF, 0x05070C, alpha: (0.85, 0.78))
        case .ink: Tone(0x0E1729, 0xEDF2FB)
        case .quiet, .symbol: Tone(0x4E5A70, 0x96A3BA, strong: (0x36425A, 0xC5CFE0))
        case .accent: Tone(0x1F57B8, 0x6DB3FF, strong: (0x103C86, 0xA9D2FF))
        case .onAccent: Tone(0xFFFFFF, 0x05101F)
        case .switchOn: Tone(0x1F57B8, 0x2F7BE0, strong: (0x103C86, 0x6DB3FF))
        case .switchOff: Tone(0x78849A, 0x66738E, strong: (0x5F6B80, 0x8C99B0))
        case .knobOff: Tone(0xFFFFFF, 0xEDF2FB)
        case .iconTile: Tone(0x5B6679, 0xD9DFEA)
        case .selected: Tone(0x1F57B8, 0x6DB3FF, alpha: (0.13, 0.18), strongAlpha: 0.2)
        case .hover: Tone(0x102A60, 0x96B9FF, alpha: (0.08, 0.11), strongAlpha: 0.2)
        case .field: Tone(0x102A60, 0x96B9FF, alpha: (0.06, 0.08), strongAlpha: 0.14)
        case .bar: Tone(0x102A60, 0x96B9FF, alpha: (0.035, 0.075), strongAlpha: 0.12)
        case .barHover: Tone(0xFFFFFF, 0x96B9FF, alpha: (0.75, 0.13))
        case .hairline: Tone(0x102248, 0x96B9FF, alpha: (0.11, 0.11), strongAlpha: 0.55)
        case .strongEdge: Tone(0x0E1729, 0xEDF2FB, alpha: (0.6, 0.6))
        case .floatingEdge: Tone(0x102248, 0xFFFFFF, alpha: (0.05, 0.09), strongAlpha: 0.55)
        case .selection: Tone(0x1F57B8, 0x6DB3FF, alpha: (0.24, 0.34))
        case .glow: Tone(0x5A96F0, 0x2E6CD6, alpha: (0.38, 0.55))
        case .shadow: Tone(0x14326E, 0x000000)
        case .veil: Tone(0x14326E, 0x000000, alpha: (0.12, 0.32))
        case .logoLowerTail: Tone(0x2268D6, 0x3C95FF)
        case .logoLowerHead: Tone(0x4B94F0, 0x97D1FF)
        case .logoUpperTail: Tone(0x33599B, 0x9CC4F5)
        case .logoUpperHead: Tone(0x122850, 0xFFFFFF)
        case .logoLower: Tone(0x2F7BE0, 0x6DB3FF)
        case .logoUpper: Tone(0x16305F, 0xFFFFFF)
        }
    }

    /// What text lies on, by name. Glass is worked out over a white and over a black page.
    ///
    /// The wash is what lies there half clear, as a card or below the pointer.
    public func grounds(_ side: Side) -> [(name: String, shade: Shade, wash: Role?)] {
        func over(_ base: Shade, _ roles: Role...) -> Shade { roles.reduce(base) { self[$1][side].over($0) } }
        let page = over(.black, .surface), panel = over(.black, .panel), frame = over(.black, .chrome)
        let input = over(.black, .input)
        let bright = over(.white, .glassTint, .glassCover), dark = over(.black, .glassTint, .glassCover)
        let ends = ends(side).flatMap { end -> [(name: String, shade: Shade, wash: Role?)] in
            let panel = over(end, .panelLayer), page = over(end, .pageLayer)
            return [
                ("frame at an end", end, nil), ("panel at an end", panel, nil), ("page at an end", page, nil),
                ("address bar at an end", over(end, .bar), .bar),
                ("address bar at an end, pointed at", over(end, .barHover), .barHover),
                ("field on a panel at an end", over(panel, .field), .field),
                ("row pointed at, at an end", over(panel, .hover), .hover),
                ("field on a page at an end", over(page, .field), .field),
                ("pointed at on a page at an end", over(page, .hover), .hover),
                ("selected row at an end", over(panel, .selected), .selected),
            ]
        }
        return ends + [
            ("page", page, nil), ("panel", panel, nil), ("frame", frame, nil), ("input", input, nil),
            ("glass over white", bright, nil), ("glass over black", dark, nil),
            ("open tab", over(bright, .highlight), nil), ("bubble", over(page, .bubble), nil),
            ("address bar", over(frame, .bar), .bar), ("address bar, pointed at", over(frame, .barHover), .barHover),
            ("field on a panel", over(panel, .field), .field), ("field on a page", over(page, .field), .field),
            ("field on the input", over(input, .field), .field), ("row pointed at", over(input, .hover), .hover),
            ("tab pointed at over white", over(bright, .hover), .hover),
            ("tab pointed at over black", over(dark, .hover), .hover),
            ("selected tab over white", over(bright, .selected), .selected),
            ("selected tab over black", over(dark, .selected), .selected),
        ]
    }
}

/// Colors that mean something. No theme changes them.
extension Tone {
    public static let warning = Tone(0xA8381A, 0xF08A6C, strong: (0x8A2A10, 0xFFB9A3))
    /// Something works, or may happen by itself.
    public static let fine = Tone(0x1C7A4B, 0x7FD6A6, strong: (0x105A35, 0xA9E8C6))
    /// In code: text and what was added, numbers, names.
    public static let codeText = Tone(0x2A6632, 0x8CCB94, strong: (0x1D4B24, 0xB4E4BA))
    public static let codeNumber = Tone(0x8A4310, 0xE8AD7C, strong: (0x66300A, 0xFFD0AC))
    public static let codeName = Tone(0x0D615C, 0x79CEC6, strong: (0x084743, 0xA9E8E2))

    public static func group(_ color: TabGroup.Color) -> Tone {
        switch color {
        case .blue: Tone(0x2F6FD6, 0x78B4FF, strong: (0x1F55AD, 0x78B4FF))
        case .teal: Tone(0x13857F, 0x5CCFC5, strong: (0x0C625D, 0x5CCFC5))
        case .green: Tone(0x37833F, 0x82CF8B, strong: (0x285F31, 0x82CF8B))
        case .yellow: Tone(0x986C06, 0xE6C25F, strong: (0x735204, 0xE6C25F))
        case .orange: Tone(0xB45A17, 0xF2A56B, strong: (0x8A420E, 0xF2A56B))
        case .pink: Tone(0xC04680, 0xF295BF, strong: (0x96305F, 0xF295BF))
        case .purple: Tone(0x7553C4, 0xB69DF5, strong: (0x54379C, 0xB69DF5))
        case .grey: Tone(0x667288, 0x9AA6BB, strong: (0x485266, 0x9AA6BB))
        }
    }
}
