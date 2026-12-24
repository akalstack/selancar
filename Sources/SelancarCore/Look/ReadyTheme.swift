/// The themes that come with Selancar. Few, and each one with a light and a dark side that belong together.
public enum ReadyTheme: String, CaseIterable, Identifiable, Sendable, Codable {
    case selancar, graphite, teal, forest, sand, copper, rose, violet

    public var id: Self { self }
    public var name: String { rawValue.capitalized }

    /// What it is made from. The standard look is made by hand.
    private var source: (color: UInt32, amount: Double)? {
        switch self {
        case .selancar: nil
        case .graphite: (0x5E6672, 0.5)
        case .teal: (0x0F7C78, 0.5)
        case .forest: (0x2F7A45, 0.5)
        case .sand: (0x8C6A2F, 0.5)
        case .copper: (0xB0532A, 0.5)
        case .rose: (0xB83A6B, 0.5)
        case .violet: (0x6B4BC4, 0.5)
        }
    }

    public var palette: Palette { Self.palettes[self] ?? .selancar }

    private static let palettes = Dictionary(
        uniqueKeysWithValues: allCases.map { theme in
            (theme, theme.source.map { PaletteMaker.make(from: Shade($0.color), amount: $0.amount).palette } ?? .selancar)
        })
}
