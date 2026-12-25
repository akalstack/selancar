/// The color at the upper edge of a page, for the bar above it.
public enum PageEdge {
    /// How many places are looked at: across the page, and from its edge down.
    public static let columns = 96, rows = 4
    /// So much of the edge has to have one color. A line or a letter in it is no reason to have none.
    private static let share = 0.9
    /// How far a place may be from that color, of 255.
    private static let near = 9

    /// Nil when the edge has no clear color, such as a picture or several fields beside each other.
    /// - Parameter pixels: Red, green, blue and one more for each place.
    public static func color(of pixels: [UInt8]) -> Shade? {
        let places = stride(from: 0, to: pixels.count - pixels.count % 4, by: 4).map { start in
            (0..<3).map { Int(pixels[start + $0]) }
        }
        guard !places.isEmpty else { return nil }
        let middle = (0..<3).map { part in places.map { $0[part] }.sorted()[places.count / 2] }
        let alike = places.filter { place in zip(place, middle).allSatisfy { abs($0 - $1) <= near } }
        guard Double(alike.count) >= Double(places.count) * share else { return nil }
        return Shade(red: Double(middle[0]) / 255, green: Double(middle[1]) / 255, blue: Double(middle[2]) / 255)
    }
}

/// What stands on a bar in the color of a page. The page only gives the ground. All the rest follows from it, so words and
/// signs can be read on every one.
extension Palette {
    /// Text needs this much, and more with Increase Contrast.
    private static func least(_ isStrong: Bool) -> Double { isStrong ? 7 : 4.5 }

    private static func ink(on ground: Shade) -> Shade {
        // White comes first: people are used to it on blue and red, where black would be a little stronger.
        if Shade.white.contrast(to: ground) >= 4.5 { return .white }
        let soft = Shade(0x0E1729)
        return soft.contrast(to: ground) >= 9 ? soft : .black
    }

    /// Between light and dark there are colors on which nothing is strong enough for Increase Contrast.
    public static func isReadable(onPage ground: Shade, isStrong: Bool) -> Bool {
        max(Shade.white.contrast(to: ground), Shade.black.contrast(to: ground)) >= least(isStrong)
    }

    /// The colors on a page's color. The same in the light and in the dark look, because the page decides which it is.
    public static func on(page ground: Shade) -> Palette {
        var palette = Palette.selancar
        palette.pageGround = ground
        for side in Side.allCases {
            let least = least(side.isStrong)
            var ink = ink(on: ground)
            if ink.contrast(to: ground) < least { ink = Shade.white.contrast(to: ground) >= least ? .white : .black }
            // Below the pointer the ground comes a little nearer to the ink. Where that takes too much, it goes the other way.
            let other: Shade = ink.luminance > 0.5 ? .black : .white
            let washes: [(role: Role, share: Double)] = [
                (.selected, 0.16), (.hover, 0.1), (.barHover, 0.08), (.field, 0.07), (.bar, 0.05),
            ]
            let strongest = ink.opacity(0.16).over(ground)
            let wash = ink.contrast(to: strongest) >= least ? ink : other
            for (role, share) in washes { palette[role][side] = wash.opacity(share) }
            let grounds = [ground] + washes.map { wash.opacity($0.share).over(ground) }
            let quiet =
                stride(from: 0.36, through: 0, by: -0.03).lazy.map { ink.blended($0, with: ground) }
                .first { shade in grounds.allSatisfy { shade.contrast(to: $0) >= least } } ?? ink
            for role in [Role.ink, .accent, .switchOn, .strongEdge, .iconTile] { palette[role][side] = ink }
            for role in [Role.quiet, .symbol] { palette[role][side] = quiet }
            for role in [Role.chrome, .surface, .panel, .panelLayer, .pageLayer, .onAccent] { palette[role][side] = ground }
            palette[.highlight][side] = other.opacity(0.3).over(ground)
            palette[.hairline][side] = ink.opacity(side.isStrong ? 0.55 : 0.16)
            palette[.floatingEdge][side] = ink.opacity(side.isStrong ? 0.55 : 0.09)
            palette[.selection][side] = ink.opacity(0.24)
        }
        return palette
    }

    /// What means something keeps its color as far as it can be seen on the page's.
    public func meaning(_ tone: Tone, _ side: Side) -> Shade {
        guard let pageGround else { return tone[side] }
        let ink = self[.ink][side], shade = tone[Side(isDark: ink.luminance > 0.5, isStrong: true)]
        return stride(from: 0.0, to: 1, by: 0.1).lazy.map { shade.blended($0, with: ink) }
            .first { $0.contrast(to: pageGround) >= 4.5 } ?? ink
    }
}
