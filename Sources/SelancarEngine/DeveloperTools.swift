import AppKit

/// Where the tools for people who build sites stand.
public enum ToolsPlace: String, CaseIterable, Sendable {
    case right, bottom, left
    case window = "undocked"

    var isBeside: Bool { self == .right || self == .left }
}

/// What they open with.
public enum ToolsEntry: String, Sendable {
    /// Closes them again when they are open.
    case toggle = ""
    case console, element
}

/// Beside a page there has to be room for them. Where there is none they stand below it, and go back when there is room
/// again. What the person chose stays the same all the time.
public struct ToolsRoom: Equatable, Sendable {
    /// A little apart, so that they do not jump while somebody holds the edge of the window there.
    public static let narrow = 700.0, wide = 760.0

    /// Nil until they are open.
    public private(set) var chosen: ToolsPlace?
    public private(set) var isFolded = false
    /// The person put them beside the page although it is narrow.
    private var insists = false
    private var width: Double?

    public init() {}

    public var place: ToolsPlace? { isFolded ? .bottom : chosen }

    public mutating func choose(_ place: ToolsPlace) {
        guard chosen != nil else { return }
        (chosen, isFolded, insists) = (place, false, place.isBeside && (width ?? 0) < Self.wide)
    }

    /// Where they say that they are. The person can also choose in the menu of the tools.
    public mutating func found(_ place: ToolsPlace) {
        guard chosen != nil else { return chosen = place }
        if place != chosen, !(isFolded && place == .bottom) { choose(place) }
    }

    /// - Returns: Whether they have to move now.
    public mutating func resize(to width: Double) -> Bool {
        if width > 0 { self.width = width }
        guard let chosen, chosen.isBeside, width > 0 else { return false }
        if width >= Self.wide {
            insists = false
            guard isFolded else { return false }
            isFolded = false
            return true
        }
        guard width < Self.narrow, !isFolded, !insists else { return false }
        isFolded = true
        return true
    }

    public mutating func close() { self = ToolsRoom() }
}

/// The handle that comes when the pointer stays at an edge that can be dragged. The shell has the one of the whole window.
public protocol EdgeHandle: NSView {
    func pointer(isOver: Bool)
    func press()
    func release(isOver: Bool)
    func center(in gap: CGRect, isVertical: Bool)
}

public enum EdgeHandles {
    public static var make: (() -> any EdgeHandle)?
}
