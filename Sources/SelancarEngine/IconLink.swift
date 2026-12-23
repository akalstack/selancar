import Foundation

/// One icon a page offers for itself: a `<link rel="icon">` as the page wrote it.
public struct IconLink: Equatable, Sendable {
    public var address: String
    /// "32x32 16x16", or "any" for one that is drawn at every size.
    public var sizes: String
    public var type: String
    /// Whether it is for how the page looks now, light or dark. Nil when it does not say.
    public var fits: Bool?
    /// Made for the home screen of a phone: with a ground of its own and wide margins.
    public var isForPhone: Bool

    public init(address: String, sizes: String = "", type: String = "", fits: Bool? = nil, isForPhone: Bool = false) {
        self.address = address
        self.sizes = sizes
        self.type = type
        self.fits = fits
        self.isForPhone = isForPhone
    }

    /// 16 points on a Retina screen.
    static let wanted = 32

    /// The best first. The others stay, for when one cannot be loaded.
    public static func best(_ links: [IconLink]) -> [IconLink] {
        let fitting = links.filter { $0.fits != false }
        // One that says it is for this look comes before one that says nothing.
        return (fitting.isEmpty ? links : fitting).enumerated()
            .sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.map(\.element)
    }

    private var rank: Int {
        (isForPhone ? 100_000 : 0) + (fits == true ? 0 : 10_000) + sizeRank
    }

    private var sizeRank: Int {
        let isDrawn = type.contains("svg") || address.lowercased().contains(".svg") || address.hasPrefix("data:image/svg")
        let known = sizes.lowercased().split(separator: " ").compactMap { Int($0.prefix { $0.isNumber }) }
        if known.contains(where: { (Self.wanted...Self.wanted * 2).contains($0) }) { return 0 }
        if isDrawn || sizes.lowercased().contains("any") { return 1 }
        // Too large is only made smaller. Too small gets blurred, the smaller the worse.
        if let large = known.filter({ $0 > Self.wanted }).min() { return 2 + min(large, 4000) }
        if let small = known.max() { return 6000 - min(small, 4000) }
        return 5000
    }
}
