import CoreGraphics

/// Which profiles stand in the row at the bottom of the sidebar, and how wide each place is.
public struct ProfileRow: Equatable, Sendable {
    /// Six fit in the narrowest sidebar.
    private static let always = 6
    private static let widest: CGFloat = 32

    public private(set) var shown: [Profile.ID]
    /// What is behind the last place, when not all of them fit.
    public private(set) var rest: [Profile.ID] = []
    public let slot: CGFloat

    public init(_ all: [Profile.ID], current: Profile.ID, width: CGFloat) {
        slot = min(Self.widest, (width / CGFloat(Self.always) * 2).rounded(.down) / 2)
        shown = all
        let places = max(Self.always, Int(width / max(slot, 1)))
        guard all.count > places else { return }
        shown = Array(all.prefix(places - 1))
        // The one in view is always there. The others keep their places.
        if !shown.contains(current), all.contains(current) { shown[shown.count - 1] = current }
        rest = all.filter { !shown.contains($0) }
    }
}
