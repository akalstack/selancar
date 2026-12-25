import Foundation

/// Where the buttons at the foot of a card stand. In one row when they fit. Otherwise the main one has the whole width, and
/// the others share the rows below it in equal halves. One whose words are too long for its half has a row of its own.
public enum ButtonFoot {
    public static let gap: CGFloat = 8

    public struct Place: Equatable, Sendable {
        public var index: Int
        public var row: Int
        public var x: CGFloat
        public var width: CGFloat
    }

    /// - Parameters:
    ///   - widths: What each button needs, in their order.
    ///   - main: The one that is the next thing to do.
    /// - Returns: In the order of the buttons.
    public static func places(_ widths: [CGFloat], main: Int?, in room: CGFloat) -> [Place] {
        let needed = widths.reduce(0, +) + gap * CGFloat(max(0, widths.count - 1))
        if needed <= room {
            var x: CGFloat = 0
            return widths.enumerated().map { index, width in
                defer { x += width + gap }
                return Place(index: index, row: 0, x: x, width: width)
            }
        }
        let half = (room - gap) / 2
        var result: [Place] = [], row = 0
        func alone(_ index: Int) {
            result.append(Place(index: index, row: row, x: 0, width: room))
            row += 1
        }
        if let main { alone(main) }
        var others = widths.indices.filter { $0 != main }[...]
        while let first = others.popFirst() {
            guard let second = others.first, widths[first] <= half, widths[second] <= half else {
                alone(first)
                continue
            }
            others.removeFirst()
            result.append(Place(index: first, row: row, x: 0, width: half))
            result.append(Place(index: second, row: row, x: half + gap, width: half))
            row += 1
        }
        return result.sorted { $0.index < $1.index }
    }
}
