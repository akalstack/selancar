/// What a theme changes beside its colors: the letters, the symbols and the corners of the browser itself. Websites never
/// see it, and what keeps people safe keeps the standard one.
public struct LookStyle: Hashable, Sendable {
    public var font = ThemeFont.system
    public var icons = IconSet.standard
    /// How round: 0 is square, 1 the standard, 1.6 as round as it gets.
    public private(set) var corners = 1.0

    public static let cornerRange = 0.0...1.6
    public static let standard = LookStyle()

    public init(font: ThemeFont = .system, icons: IconSet = .standard, corners: Double = 1) {
        (self.font, self.icons) = (font, icons)
        setCorners(corners)
    }

    public mutating func setCorners(_ corners: Double) {
        self.corners = corners.isFinite ? min(max(corners, Self.cornerRange.lowerBound), Self.cornerRange.upperBound) : 1
    }
}

/// The letters of the browser.
public enum ThemeFont: Hashable, Sendable {
    /// They come with macOS.
    case system, rounded, serif, typewriter
    /// A family of this Mac, or one that ships with Selancar. Where it is missing, the one of the system takes its place.
    case family(String)

    public static let ofSystem: [ThemeFont] = [.system, .rounded, .serif, .typewriter]

    /// For the file of a theme. A family is only named, never copied.
    public var name: String {
        switch self {
        case .system: say("System")
        case .rounded: say("Rounded")
        case .serif: say("Serif")
        case .typewriter: say("Typewriter")
        case .family(let name): name
        }
    }

    public init?(name: String) {
        if let own = Self.ofSystem.first(where: { $0.name == name }) { self = own; return }
        guard !name.isEmpty, name.count <= 80, !name.hasPrefix("."),
            name.unicodeScalars.allSatisfy({
                $0.properties.isAlphabetic || $0.properties.numericType != nil || " -_&'+.".unicodeScalars.contains($0)
            })
        else { return nil }
        self = .family(name)
    }
}

/// How the symbols of the browser are drawn.
public enum IconSet: String, CaseIterable, Identifiable, Sendable, Codable {
    case standard, thin, bold, filled, pixel
    public var id: Self { self }
    public var name: String {
        switch self {
        case .standard: say("Standard")
        case .thin: say("Thin")
        case .bold: say("Bold")
        case .filled: say("Filled")
        case .pixel: say("Pixel")
        }
    }
}
