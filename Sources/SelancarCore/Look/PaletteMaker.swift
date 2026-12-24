/// Makes a whole palette from one color. The dark side stays near black and the light side almost white: the color is
/// only in the light, in what is selected, and as a breath in the surfaces.
///
/// It starts from the standard look. Every color there gets the new hue and stays as bright as it was, so what could be
/// read can still be read. Then everything is measured, and what falls short is moved.
public struct PaletteMaker: Sendable {
    public struct Made: Equatable, Sendable {
        public var palette: Palette
        /// The color had to become darker on the light side, or lighter on the dark one, by more than an eye forgives.
        public var isMovedInLight = false, isMovedInDark = false

        public init(palette: Palette) { self.palette = palette }
    }

    /// The slider **Color** in the middle.
    public static let usualAmount = 0.5

    /// - Parameter amount: From 0, hardly any color, to 1, clear.
    public static func make(from color: Shade, amount: Double = usualAmount) -> Made {
        let seen = SeenColor(color), amount = min(max(amount, 0), 1)
        var made = Made(palette: .selancar)
        for side in Side.allCases {
            var maker = PaletteMaker(palette: made.palette, side: side, color: seen, amount: amount)
            maker.tint()
            let distance = maker.placeAccent()
            maker.settle()
            made.palette = maker.palette
            guard !side.isStrong else { continue }
            if side.isDark { made.isMovedInDark = distance > 0.05 } else { made.isMovedInLight = distance > 0.05 }
        }
        return made
    }

    private var palette: Palette
    private let side: Side
    private let color: SeenColor
    private let amount: Double

    private init(palette: Palette, side: Side, color: SeenColor, amount: Double) {
        (self.palette, self.side, self.color, self.amount) = (palette, side, color, amount)
    }

    /// How colorful the color is, next to the accent of the standard look.
    private var richness: Double { min(color.strength / 0.157, 1.3) }

    private func strength(of role: Palette.Role, as before: Double) -> Double {
        let clear = amount < 0.5 ? 0.15 + 1.7 * amount : 1 + 1.6 * (amount - 0.5)
        switch role {
        case .chrome, .surface, .panel, .input, .glassTint, .glassCover:
            // Large areas never read as colored.
            return min(before * richness * clear, side.isDark ? 0.026 : 0.014)
        case .highlight, .bubble: return min(before * richness * clear, side.isDark ? 0.075 : 0.035)
        case .ink, .quiet, .switchOff, .knobOff, .iconTile, .onAccent, .strongEdge:
            return min(before * richness * clear, 0.05)
        default: return before * richness * (amount < 0.5 ? 0.35 + 1.3 * amount : 1)
        }
    }

    private mutating func tint() {
        for role in Palette.Role.allCases {
            let before = palette[role][side]
            var seen = SeenColor(before)
            // White and black have no hue to change.
            guard seen.strength > 0.002 else { continue }
            seen.hue = color.hue
            seen.strength = strength(of: role, as: seen.strength)
            palette[role][side] = seen.shade(luminance: before.luminance, alpha: before.alpha)
        }
    }

    /// The accent is the color itself, as near as it can be read. Gives how far it had to move.
    private mutating func placeAccent() -> Double {
        var accent = color
        accent.strength *= amount < 0.5 ? 0.35 + 1.3 * amount : 1
        let start = accent.lightness
        put(accent)
        while !reads(.accent), move(&accent) { put(accent) }
        return abs(accent.lightness - start)
    }

    private mutating func put(_ accent: SeenColor) {
        let shade = accent.shade()
        palette[.accent][side] = shade
        for role in [Palette.Role.selected, .selection] {
            palette[role][side] = shade.opacity(palette[role][side].alpha)
        }
        // On a light accent stands near black, on a dark one white.
        let dark = SeenColor(lightness: 0.17, strength: min(accent.strength, 0.03), hue: accent.hue).shade()
        palette[.onAccent][side] = shade.contrast(to: .white) >= 4.5 ? .white : dark
    }

    /// Away from the ground. False when there is nothing left.
    private func move(_ seen: inout SeenColor) -> Bool {
        guard side.isDark ? seen.lightness < 1 : seen.lightness > 0 else { return false }
        seen.lightness += side.isDark ? 0.005 : -0.005
        // Near the end colors have little room, so the color gives way after the lightness.
        if side.isDark ? seen.lightness > 0.9 : seen.lightness < 0.25 { seen.strength *= 0.97 }
        return true
    }

    private mutating func settle() {
        for role in [Palette.Role.ink, .quiet, .switchOn, .switchOff, .logoLower] {
            var seen = SeenColor(palette[role][side])
            while !reads(role), move(&seen) { palette[role][side] = seen.shade() }
        }
        // Warnings and groups never move. What lies behind them gives way instead.
        for _ in 0..<30 where !reads(nil) {
            for role in [Palette.Role.selected, .hover, .field, .bar] { palette[role][side].alpha *= 0.95 }
        }
    }

    private func reads(_ role: Palette.Role?) -> Bool {
        palette.needs(side) { $0 == role }.allSatisfy(\.isMet)
    }
}

extension Palette {
    /// One thing that has to be read on one ground.
    public struct Need: Sendable {
        /// Nil for a color that no theme changes.
        public let role: Role?
        let what, ground: String
        public let contrast, least: Double
        public var name: String { "\(what) on \(ground)" }
        public var isMet: Bool { contrast >= least }
    }

    /// Text needs 4.5 to 1 against what is behind it, controls and marks 3 to 1. With Increase Contrast more.
    public func needs(_ side: Side) -> [Need] { needs(side) { _ in true } }

    fileprivate func needs(_ side: Side, of isAsked: (Role?) -> Bool) -> [Need] {
        var needs: [Need] = []
        for ground in grounds(side) {
            func need(_ name: String, _ role: Role?, _ shade: Shade, opacity: Double = 1, _ least: Double) {
                guard isAsked(role) else { return }
                let ratio = shade.opacity(opacity).over(ground.shade).contrast(to: ground.shade)
                needs.append(Need(role: role, what: name, ground: ground.name, contrast: ratio, least: least))
            }
            let isSelected = ground.name.hasPrefix("selected")
            need("text", .ink, self[.ink][side], side.isStrong ? 7 : 4.5)
            // A sleeping tab.
            if !side.isStrong { need("text that steps back", .ink, self[.ink][side], opacity: 0.66, 4.5) }
            need("quiet text", .quiet, self[.quiet][side], side.isStrong && !isSelected ? 5.5 : 4.5)
            need("accent text", .accent, self[.accent][side], 4.5)
            need("a warning", nil, Tone.warning[side], 4.5)
            if ["field on a panel", "field on a page"].contains(ground.name) {
                for tone in [Tone.codeText, .codeName, .codeNumber] { need("code", nil, tone[side], 4.5) }
            }
            if ["page", "panel", "input", "field on a panel", "field on the input"].contains(ground.name) {
                need("a switch that is on", .switchOn, self[.switchOn][side], 3)
                need("a switch that is off", .switchOff, self[.switchOff][side], 3)
            }
            for color in TabGroup.Color.allCases { need("a group", nil, Tone.group(color)[side], 3) }
            if ["page", "glass over white"].contains(ground.name) {
                need("the mark of the app", .logoLower, self[.logoLower][side], 3)
            }
        }
        let accent = self[.accent][side]
        if isAsked(.accent) {
            let ratio = self[.onAccent][side].contrast(to: accent)
            needs.append(Need(role: .accent, what: "text", ground: "the main button", contrast: ratio, least: 4.5))
        }
        return needs
    }
}
