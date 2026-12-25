import CoreGraphics

/// The wheel of a mouse with Shift as steps: one turn is one step, however many notches and events it has, and a short rest
/// comes before the next.
public struct WheelSteps: Sendable {
    /// In seconds. A turn of the finger takes about a quarter of one.
    static let rest = 0.3
    /// Mice with a driver of their own send many small distances instead of notches, in points.
    static let least: CGFloat = 8

    private var lastStep = -Double.infinity
    private var lastEvent = -Double.infinity
    private var way: CGFloat = 0

    public init() {}

    /// macOS turns the wheel sideways while Shift is held, but not for every mouse. So the axis that moved counts.
    /// - Returns: 1 for the next, -1 for the one before. The signs are those of a list that scrolls.
    public mutating func take(_ delta: CGVector, isPrecise: Bool, at time: Double) -> Int? {
        let distance = abs(delta.dx) >= abs(delta.dy) ? delta.dx : delta.dy
        if time - lastEvent > Self.rest || way * distance < 0 { way = 0 }
        lastEvent = time
        way += distance
        guard abs(way) >= (isPrecise ? Self.least : 0.01), time - lastStep >= Self.rest else { return nil }
        defer { (lastStep, way) = (time, 0) }
        return way < 0 ? 1 : -1
    }
}
