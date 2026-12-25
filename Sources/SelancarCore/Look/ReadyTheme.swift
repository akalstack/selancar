import os

/// The themes that come with Selancar. Few, and each one with a light and a dark side that belong together.
public enum ReadyTheme: String, CaseIterable, Identifiable, Sendable, Codable {
    case selancar, graphite, teal, forest, sand, copper, rose, violet

    public var id: Self { self }
    public var name: String {
        switch self {
        case .selancar: say("Selancar")
        case .graphite: say("Graphite")
        case .teal: say("Teal")
        case .forest: say("Forest")
        case .sand: say("Sand")
        case .copper: say("Copper")
        case .rose: say("Rose")
        case .violet: say("Violet")
        }
    }

    /// What it is made from. The standard look is made by hand.
    public var blend: Blend? {
        switch self {
        case .selancar: nil
        case .graphite: Blend(Shade(0x5E6672))
        case .teal: Blend([Shade(0x0F7C78), Shade(0x2A6FB0)])
        case .forest: Blend([Shade(0x2C6E49), Shade(0x6A7F3C)])
        case .sand: Blend([Shade(0x86692F), Shade(0x9A8466)])
        case .copper: Blend([Shade(0xAE5226), Shade(0xB98232)])
        case .rose: Blend([Shade(0xB83A6B), Shade(0xB25C86)])
        case .violet: Blend([Shade(0x6B4BC4), Shade(0x8A5FC8), Shade(0x3F62D0)])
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
