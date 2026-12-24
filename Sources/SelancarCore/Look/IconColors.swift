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
    public init(_ blend: Blend) {
        self.init(blend.colors)
    }

    /// The same for a palette, which does not know what it was made from.
    public init(_ palette: Palette) {
        self = palette.isColored ? IconColors(palette.gradient(under: nil, Side(isDark: true))) : .selancar
    }

    private init(_ colors: [Shade]) {
        let usual = Self.selancar
        func like(_ part: Shade, _ color: Shade) -> Shade {
            var seen = SeenColor(color)
            // A grey theme has a grey icon, and a faint one no loud one.
            seen.strength = min(seen.strength * 1.6, SeenColor(part).strength * 1.25)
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
    public var name: String { self == .theme ? "Match the Theme" : rawValue.capitalized }

    /// - Parameter palette: Of the profile in the front window.
    /// - Returns: Nil for the icon the app comes with.
    public func colors(_ palette: Palette) -> IconColors? {
        switch self {
        case .selancar: nil
        case .theme: palette.isColored ? IconColors(palette) : nil
        case .night: .night
        case .paper: .paper
        case .forest: IconColors(Blend(Shade(0x2F7A45)))
        case .sunset: IconColors(Blend([Shade(0xC2572B), Shade(0x8A2F6B)]))
        case .violet: IconColors(Blend(Shade(0x6B4BC4)))
        }
    }
}
