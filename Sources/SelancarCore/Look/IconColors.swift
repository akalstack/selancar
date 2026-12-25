/// The colors of the app's icon in the Dock. The shape is always the same.
public struct IconColors: Hashable, Sendable {
    /// Behind the drops, from top to bottom.
    public var top, bottom: Shade
    /// Each drop from its thin tail to its round head.
    public var lowerTail, lowerHead, upperTail, upperHead: Shade

    public init(top: Shade, bottom: Shade, lowerTail: Shade, lowerHead: Shade, upperTail: Shade, upperHead: Shade) {
        // As exact as they are saved.
        func exact(_ shade: Shade) -> Shade { Shade(shade.hex) }
        (self.top, self.bottom) = (exact(top), exact(bottom))
        (self.lowerTail, self.lowerHead) = (exact(lowerTail), exact(lowerHead))
        (self.upperTail, self.upperHead) = (exact(upperTail), exact(upperHead))
    }

    /// From design/logo/README.md.
    public static let selancar = IconColors(
        top: Shade(0x24508F), bottom: Shade(0x0F2A57), lowerTail: Shade(0x3C95FF), lowerHead: Shade(0x97D1FF),
        upperTail: Shade(0x9CC4F5), upperHead: Shade(0xFFFFFF))
    public static let night = IconColors(
        top: Shade(0x12294F), bottom: Shade(0x070F22), lowerTail: Shade(0x3C95FF), lowerHead: Shade(0x97D1FF),
        upperTail: Shade(0x9CC4F5), upperHead: Shade(0xFFFFFF))
    public static let paper = IconColors(
        top: Shade(0xFFFFFF), bottom: Shade(0xF1F5FB), lowerTail: Shade(0x2268D6), lowerHead: Shade(0x4B94F0),
        upperTail: Shade(0x33599B), upperHead: Shade(0x122850))

    /// In the colors of a theme. Each part is as bright as in the usual icon, so the drops can be seen as well.
    ///
    /// It takes the colors themselves and not the large areas of the window, which are calmer: an icon is small.
    /// - Parameter amount: The slider **Color**. Like the accent, it has all of the color from the middle on.
    public init(_ blend: Blend, amount: Double = PaletteMaker.usualAmount) {
        let usual = Self.selancar, colors = blend.colors, share = min(max(0.35 + 1.3 * amount, 0.35), 1)
        func like(_ part: Shade, _ color: Shade) -> Shade {
            var seen = SeenColor(color)
            // A grey theme has a grey icon, and no color is louder than the blue of the usual one.
            seen.strength = min(seen.strength * 1.3, SeenColor(part).strength * 1.1) * share
            return seen.shade(luminance: part.luminance)
        }
        let first = colors[0], last = colors[colors.count - 1]
        self.init(
            top: like(usual.top, first), bottom: like(usual.bottom, last), lowerTail: like(usual.lowerTail, first),
            lowerHead: like(usual.lowerHead, first), upperTail: like(usual.upperTail, last), upperHead: usual.upperHead)
    }
}

extension IconColors: Codable {
    public init(from decoder: any Decoder) throws {
        var list = try decoder.unkeyedContainer()
        func next() throws -> Shade { Shade(try list.decode(UInt32.self) & 0xFFFFFF) }
        self.init(
            top: try next(), bottom: try next(), lowerTail: try next(), lowerHead: try next(), upperTail: try next(),
            upperHead: try next())
    }

    public func encode(to encoder: any Encoder) throws {
        var list = encoder.unkeyedContainer()
        for shade in [top, bottom, lowerTail, lowerHead, upperTail, upperHead] { try list.encode(shade.hex) }
    }
}

/// Which icon the app has while it runs. The one in Finder never changes.
public enum IconChoice: String, CaseIterable, Identifiable, Sendable, Codable {
    case selancar, theme, night, paper, forest, sunset, violet

    public var id: Self { self }
    public var name: String {
        switch self {
        case .selancar: say("Selancar")
        case .theme: say("Match the Theme")
        case .night: say("Night")
        case .paper: say("Paper")
        case .forest: say("Forest")
        case .sunset: say("Sunset")
        case .violet: say("Violet")
        }
    }

    /// - Parameter look: Of the profile in the front window.
    /// - Returns: Nil for the icon the app comes with.
    public func colors(_ look: Look) -> IconColors? {
        switch self {
        case .selancar: nil
        case .theme: look.colors.blend.map { IconColors($0, amount: look.amount) }
        case .night: .night
        case .paper: .paper
        case .forest: IconColors(Blend(Shade(0x2F7A45)))
        case .sunset: IconColors(Blend([Shade(0xC2572B), Shade(0x8A2F6B)]))
        case .violet: IconColors(Blend(Shade(0x6B4BC4)))
        }
    }
}
