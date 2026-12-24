import Foundation

/// The colors a theme is made from. Several run into each other over the whole window.
public struct Blend: Hashable, Sendable {
    public private(set) var colors: [Shade]
    /// Where the last color lies, in degrees as on a clock: 0 is the top, 90 the right, 180 the bottom.
    public var direction: Double {
        didSet { direction = Self.checked(direction) }
    }

    public static let most = 5
    public static let usualDirection = 135.0
    /// The ones to choose from.
    public static let directions = stride(from: 0.0, to: 360, by: 45).map { $0 }

    /// Never empty: the accent of the standard look stands in.
    public init(_ colors: [Shade], direction: Double = usualDirection) {
        let colors = colors.prefix(Self.most).map { Shade($0.hex) }
        self.colors = colors.isEmpty ? [Palette.selancar[.accent].light] : Array(colors)
        self.direction = Self.checked(direction)
    }
    public init(_ color: Shade) { self.init([color]) }

    private static func checked(_ direction: Double) -> Double {
        guard direction.isFinite else { return usualDirection }
        let rest = direction.truncatingRemainder(dividingBy: 360)
        return rest < 0 ? rest + 360 : rest
    }

    public var first: Shade { colors[0] }
    public var canAdd: Bool { colors.count < Self.most }

    /// One more, a step around the circle from the last, so that both can be told apart.
    public mutating func add(_ color: Shade? = nil) {
        guard canAdd, let last = colors.last else { return }
        var next = SeenColor(last)
        next.hue = (next.hue + 0.14).truncatingRemainder(dividingBy: 1)
        next.strength = max(next.strength, 0.09)
        colors.append(Shade((color ?? next.shade()).hex))
    }

    public mutating func set(_ color: Shade, at index: Int) {
        if colors.indices.contains(index) { colors[index] = Shade(color.hex) }
    }

    /// The last one stays.
    public mutating func remove(at index: Int) {
        if colors.count > 1, colors.indices.contains(index) { colors.remove(at: index) }
    }

    /// - Parameter new: Its place among the others afterwards.
    public mutating func move(_ index: Int, to new: Int) {
        guard colors.indices.contains(index) else { return }
        let color = colors.remove(at: index)
        colors.insert(color, at: min(max(new, 0), colors.count))
    }

    /// Where a gradient begins and ends in a square of one. Its corners always have the outer colors.
    public static func ends(_ direction: Double) -> (start: CGPoint, end: CGPoint) {
        let turn = direction * .pi / 180, x = sin(turn), y = -cos(turn), half = (abs(x) + abs(y)) / 2
        return (CGPoint(x: 0.5 - x * half, y: 0.5 - y * half), CGPoint(x: 0.5 + x * half, y: 0.5 + y * half))
    }
}

/// The colors behind the whole window.
extension Palette {
    /// A theme with colors of its own has the frame of the window as one gradient, and the sidebar, the page and the chat
    /// as layers over it.
    public var isColored: Bool { !stops.isEmpty }

    /// The frame at a point of the window, which is a square of one here.
    public func frame(at point: CGPoint, _ side: Side) -> Shade {
        guard stops.count > 1 else { return stops.first?[side] ?? self[.chrome][side] }
        let (start, end) = Blend.ends(direction)
        let way = CGPoint(x: end.x - start.x, y: end.y - start.y)
        let part = ((point.x - start.x) * way.x + (point.y - start.y) * way.y) / (way.x * way.x + way.y * way.y)
        let place = min(max(part, 0), 1) * Double(stops.count - 1), index = min(Int(place), stops.count - 2)
        return stops[index][side].blended(place - Double(index), with: stops[index + 1][side])
    }

    /// A layer over the frame as it is seen at that point, as one solid color.
    public func seen(_ role: Role, at point: CGPoint, _ side: Side) -> Shade {
        self[role][side].over(frame(at: point, side))
    }

    /// The colors of the gradient under a layer, from one end of the window to the other. Nil is the frame alone.
    public func gradient(under role: Role?, _ side: Side) -> [Shade] {
        stops.map { stop in role.map { self[$0][side].over(stop[side]) } ?? stop[side] }
    }

    /// For Reduce Transparency: the same colors, and nothing shines through.
    public func solid() -> Palette {
        var palette = self
        palette[.panelLayer] = self[.panel]
        palette[.pageLayer] = self[.surface]
        return palette
    }

    /// The frame where it is brightest and where it is darkest. Colors of the same brightness get a little darker where
    /// they meet.
    func ends(_ side: Side) -> [Shade] {
        guard stops.count > 1 else { return [] }
        let shades = stops.map { $0[side] }
        let all = shades + zip(shades, shades.dropFirst()).map { $0.blended(0.5, with: $1) }
        let sorted = all.sorted { $0.luminance < $1.luminance }
        return [sorted[0], sorted[sorted.count - 1]]
    }
}
