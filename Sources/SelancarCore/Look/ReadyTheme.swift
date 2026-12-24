import os

/// The themes that come with Selancar. Few, and each one with a light and a dark side that belong together.
public enum ReadyTheme: String, CaseIterable, Identifiable, Sendable, Codable {
    case selancar, graphite, teal, forest, sand, copper, rose, violet

    public var id: Self { self }
    public var name: String { rawValue.capitalized }

    /// What it is made from. The standard look is made by hand.
    public var blend: Blend? {
        switch self {
        case .selancar: nil
        case .graphite: Blend(Shade(0x5E6672))
        case .teal: Blend([Shade(0x0F7C78), Shade(0x2A6FB0)])
        case .forest: Blend([Shade(0x2F7A45), Shade(0x6E8A2C)])
        case .sand: Blend([Shade(0x8C6A2F), Shade(0xB07A4A)])
        case .copper: Blend([Shade(0xB0532A), Shade(0xA83A5E)])
        case .rose: Blend([Shade(0xB83A6B), Shade(0xC2653A)])
        case .violet: Blend([Shade(0x6B4BC4), Shade(0xB04A9A), Shade(0x3F62D0)])
        }
    }

    /// As it begins.
    public var palette: Palette { made(PaletteMaker.usualAmount).palette }

    public func made(_ amount: Double) -> PaletteMaker.Made {
        guard let blend else { return .init(palette: .selancar) }
        guard amount == PaletteMaker.usualAmount else { return PaletteMaker.make(from: blend, amount: amount) }
        return Self.known.withLock { known in
            if let made = known[self] { return made }
            let made = PaletteMaker.make(from: blend)
            known[self] = made
            return made
        }
    }

    /// Each is worked out when it is first seen, and not while the app starts.
    private static let known = OSAllocatedUnfairLock(initialState: [ReadyTheme: PaletteMaker.Made]())
}
