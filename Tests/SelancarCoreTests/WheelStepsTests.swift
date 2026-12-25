import CoreGraphics
import Testing

@testable import SelancarCore

/// Shift and the wheel of a mouse, from one profile to the next.
struct WheelStepsTests {
    /// - Returns: The steps that these turns make, with their time.
    private func steps(_ events: [(dx: CGFloat, dy: CGFloat, time: Double)], isPrecise: Bool = false) -> [Int] {
        var wheel = WheelSteps()
        return events.compactMap { wheel.take(CGVector(dx: $0.dx, dy: $0.dy), isPrecise: isPrecise, at: $0.time) }
    }

    @Test func `one turn is one step, on whichever axis the mouse reports it`() {
        #expect(steps([(-1, 0, 1), (-3, 0, 1.05), (-2, 0, 1.12)]) == [1])
        #expect(steps([(0, -1, 1), (0, -4, 1.05), (0, -1, 1.2)]) == [1])
        #expect(steps([(0, 1, 1)]) == [-1])
    }

    @Test func `after a short rest the next turn counts, also back`() {
        #expect(steps([(-1, 0, 1), (-1, 0, 1.5), (1, 0, 2)]) == [1, 1, -1])
    }

    @Test func `a wheel that goes on turning does not run through all profiles`() {
        let events = (0..<100).map { (dx: CGFloat(-1), dy: CGFloat(0), time: Double($0) * 0.01) }
        #expect(steps(events).count == 4)
    }

    @Test func `many small distances of a mouse with its own driver are one turn`() {
        #expect(steps((0..<10).map { (dx: 0, dy: -2, time: 1 + Double($0) * 0.016) }, isPrecise: true) == [1])
        #expect(steps([(0, -1, 1), (0, -1, 3)], isPrecise: true).isEmpty, "a touch is no turn")
    }
}
