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

    /// - Parameters:
    ///   - amount: From 0, a breath of color, to 1, all of it.
    ///   - isCalm: No large area is colored. The look of a private window.
    public static func make(from blend: Blend, amount: Double = usualAmount, isCalm: Bool = false) -> Made {
        let colors = blend.colors.map(SeenColor.init), amount = min(max(amount, 0), 1)
        var made = Made(palette: .selancar)
        if !isCalm {
            made.palette.stops = colors.map { _ in made.palette[.chrome] }
            made.palette.direction = blend.direction
        }
        for side in Side.allCases {
            var maker = PaletteMaker(palette: made.palette, side: side, colors: colors, amount: amount, isCalm: isCalm)
            var distance = maker.build(1)
            // Warnings and groups never move. When they could not be read, the large areas give way.
            var depth = 0.9
            while !isCalm, depth > -0.05, !maker.palette.needs(side).allSatisfy(\.isMet) {
                maker.palette = made.palette
                distance = maker.build(max(depth, 0))
                depth -= 0.1
            }
            made.palette = maker.palette
            guard !side.isStrong else { continue }
            if side.isDark { made.isMovedInDark = distance > 0.05 } else { made.isMovedInLight = distance > 0.05 }
        }
        return made
    }

    private var palette: Palette
    private let side: Side
    private let colors: [SeenColor]
    private let amount: Double
    private let isCalm: Bool
    /// The first one says what is active. The others are only seen in the frame and the mark.
    private var color: SeenColor { colors[0] }

    private init(palette: Palette, side: Side, colors: [SeenColor], amount: Double, isCalm: Bool) {
        (self.palette, self.side, self.colors, self.amount, self.isCalm) = (palette, side, colors, amount, isCalm)
    }

    private mutating func build(_ depth: Double) -> Double {
        tint()
        if !isCalm { fill(depth) }
        let distance = placeAccent()
        settle()
        return distance
    }

    /// How colorful a color is, next to the accent of the standard look.
    private func richness(_ color: SeenColor) -> Double { min(color.strength / 0.157, 1.3) }

    private func strength(of role: Palette.Role, as before: Double, _ color: SeenColor) -> Double {
        let clear = amount < 0.5 ? 0.15 + 1.7 * amount : 1 + 1.6 * (amount - 0.5), richness = richness(color)
        switch role {
        case .chrome, .surface, .panel, .input, .glassTint, .glassCover, .panelLayer, .pageLayer:
            return min(before * richness * clear, side.isDark ? 0.026 : 0.014)
        case .highlight, .bubble: return min(before * richness * clear, side.isDark ? 0.075 : 0.035)
        case .symbol where !isCalm: return min(color.strength, 0.13) * (0.5 + 0.5 * amount)
        case .ink, .quiet, .symbol, .switchOff, .knobOff, .iconTile, .onAccent, .strongEdge:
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
            let isUpper = [Palette.Role.logoUpper, .logoUpperTail, .logoUpperHead].contains(role)
            let color = isUpper && colors.count > 1 ? colors[1] : color
            seen.hue = color.hue
            seen.strength = strength(of: role, as: seen.strength, color)
            palette[role][side] = seen.shade(luminance: before.luminance, alpha: before.alpha)
        }
    }

    /// The large areas. Every color of the frame is equally bright, so what can be read at one end can be read at the other.
    /// - Parameter depth: From 1, as asked, down to 0, when something could not be read.
    private mutating func fill(_ depth: Double) {
        let part = amount * depth * (side.isStrong ? 0.4 : 1)
        // In the middle it is clear already.
        let share = part * (1.5 - 0.5 * part)
        func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * share }
        let light = side.isDark ? between(0.003, 0.034) : between(0.86, 0.71)
        func tone(_ color: SeenColor, _ luminance: Double) -> Shade {
            var color = color
            // Near white and near black a screen has less room, so the hue is what counts there. Large areas are calmer than
            // the color itself. Only with the slider at its end they have all of it.
            color.strength *= (0.12 + 0.88 * share) * (0.4 + 0.6 * part * part)
            return color.shade(luminance: luminance)
        }
        let stops = colors.map { tone($0, light) }
        for (index, stop) in stops.enumerated() { palette.stops[index][side] = stop }
        /// What floats has no place in the gradient. It gets the middle of all of it.
        func middle(_ luminance: Double) -> Shade {
            let all = colors.map { tone($0, luminance) }, count = Double(all.count)
            return Shade(
                red: all.map(\.red).reduce(0, +) / count, green: all.map(\.green).reduce(0, +) / count,
                blue: all.map(\.blue).reduce(0, +) / count)
        }
        let frame = middle(light), cover = side.isDark ? Shade.black : .white
        let panel = cover.opacity(side.isDark ? 0.26 : 0.42), page = cover.opacity(side.isDark ? 0.42 : 0.66)
        palette[.chrome][side] = frame
        palette[.panel][side] = panel.over(frame)
        palette[.surface][side] = page.over(frame)
        palette[.panelLayer][side] = side.isStrong ? palette[.panel][side] : panel
        palette[.pageLayer][side] = side.isStrong ? palette[.surface][side] : page
        let onPanel = palette[.panel][side].luminance, onPage = palette[.surface][side].luminance
        if side.isDark {
            palette[.input][side] = middle(onPage * 1.5 + 0.007)
            // The chosen tab lies on the panel, and with tabs on top on the frame, which is lighter. A warning can still be
            // read on it.
            var onFrame = SeenColor(frame)
            onFrame.lightness += 0.04
            palette[.highlight][side] = middle(max(onPanel * 1.4 + 0.01, min(onFrame.shade().luminance, 0.044)))
            palette[.bubble][side] = middle(onPage * 1.8 + 0.01)
        } else {
            palette[.input][side] = Shade.white.opacity(0.8).over(palette[.surface][side])
            palette[.bubble][side] = middle(onPage * 0.86)
        }
        for role in [Palette.Role.glassTint, .glassCover] {
            palette[role][side] = palette[.panel][side].opacity(palette[role][side].alpha)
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
        for role in [Palette.Role.ink, .quiet, .symbol, .switchOn, .switchOff, .logoLower] {
            var seen = SeenColor(palette[role][side])
            while !reads(role), move(&seen) { palette[role][side] = seen.shade() }
        }
        palette.shareOnPicture[side] = shareOnPicture()
        // Warnings and groups never move. What lies behind them gives way instead, and only that: a card can be seen as well
        // when it is the selected tabs that are too strong.
        for _ in 0..<60 {
            let missed = palette.needs(side) { $0 == nil }.filter { !$0.isMet }
            // Over a page the glass of the sidebar gets more solid first. Else every row in the app would pay for that one place.
            if missed.contains(where: { $0.isOnGlass && $0.wash != nil }), palette[.glassCover][side].alpha < 0.98 {
                palette[.glassCover][side].alpha += (1 - palette[.glassCover][side].alpha) * 0.2
                continue
            }
            let washes = Set(missed.compactMap(\.wash))
            guard !washes.isEmpty else { return }
            for role in washes { palette[role][side].alpha *= 0.95 }
        }
    }

    private func shareOnPicture() -> Double {
        var maker = self, share = 1.0
        for _ in 0..<30 where !maker.reads(nil) {
            share *= 0.95
            for role in Palette.washes { maker.palette[role][side].alpha *= 0.95 }
            if side.isDark, !isCalm { maker.palette[.barHover][side].alpha *= 0.95 }
        }
        return share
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
        /// What lies on the ground there and can become fainter.
        let wash: Role?
        let what, ground: String
        var isOnGlass: Bool { ground.hasSuffix("over white") || ground.hasSuffix("over black") }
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
                needs.append(
                    Need(role: role, wash: ground.wash, what: name, ground: ground.name, contrast: ratio, least: least))
            }
            let isSelected = ground.name.hasPrefix("selected")
            need("text", .ink, self[.ink][side], side.isStrong ? 7 : 4.5)
            // A sleeping tab.
            if !side.isStrong { need("text that steps back", .ink, self[.ink][side], opacity: 0.66, 4.5) }
            need("quiet text", .quiet, self[.quiet][side], side.isStrong && !isSelected ? 5.5 : 4.5)
            need("a symbol", .symbol, self[.symbol][side], side.isStrong && !isSelected ? 5.5 : 4.5)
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
            needs.append(
                Need(role: .accent, wash: nil, what: "text", ground: "the main button", contrast: ratio, least: 4.5))
        }
        return needs
    }
}
