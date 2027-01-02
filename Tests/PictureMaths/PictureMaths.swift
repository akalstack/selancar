import CoreGraphics

/// The arithmetic over all squares of a film, for `Film` in the tests of the window. It is on its own because this folder is
/// always optimized: a film has a million squares, and without that the tests would count longer than they film.
public struct PictureMaths: Sendable {
    public let columns: Int, rows: Int
    /// The edge of a square, in points.
    public let square: CGFloat

    public init(columns: Int, rows: Int, square: CGFloat) {
        (self.columns, self.rows, self.square) = (columns, rows, square)
    }

    /// Four bytes for each square, as 0 to 1.
    public static func squares(of bytes: [UInt8]) -> [SIMD4<Float>] {
        (0..<bytes.count / 4).map { square -> SIMD4<Float> in
            let at = square * 4
            return SIMD4<Float>(SIMD4<UInt8>(bytes[at], bytes[at + 1], bytes[at + 2], bytes[at + 3])) / 255
        }
    }

    public static func difference(_ one: SIMD4<Float>, _ two: SIMD4<Float>) -> Float {
        let far = one - two
        return max(abs(far.x), abs(far.y), abs(far.z), abs(far.w))
    }

    /// The window reaches all four edges of its picture. When somebody moves it by hand or changes to another space, macOS
    /// may take a picture of where it no longer is, and what is missing there is clear.
    public func isWhole(_ squares: [SIMD4<Float>]) -> Bool {
        [rows / 2 * columns, rows / 2 * columns + columns - 1, columns / 2, (rows - 1) * columns + columns / 2]
            .allSatisfy { squares[$0].w > 0.5 }
    }

    /// Now and then macOS hands out a picture of which a part is not drawn yet, while nothing in the window changed. As the last
    /// one of a film it would be how everything ended. It is such a one when a picture taken after it is again as the one
    /// before it. What really changed late is still there later, and counts.
    public func endsWithBadPicture(_ pictures: [[SIMD4<Float>]], later: [SIMD4<Float>]) -> Bool {
        guard let last = pictures.last, let before = pictures.dropLast().last else { return false }
        return !isSame(last, before) && isSame(later, before)
    }

    private func isSame(_ one: [SIMD4<Float>], _ two: [SIMD4<Float>]) -> Bool {
        zip(one, two).allSatisfy { Self.difference($0, $1) < 0.004 }
    }

    /// Larger squares, each the middle of all it covers.
    public func coarse(_ squares: [SIMD4<Float>], _ factor: Int) -> [SIMD4<Float>] {
        let wide = columns / factor, high = rows / factor
        return (0..<wide * high).map { index in
            var sum = SIMD4<Float>.zero
            for x in 0..<factor {
                for y in 0..<factor {
                    sum += squares[(index / wide * factor + y) * columns + index % wide * factor + x]
                }
            }
            return sum / Float(factor * factor)
        }
    }

    /// Squares for which something holds, as the rectangle around them, and how many.
    public func area(
        in part: CGRect? = nil, without hidden: [CGRect] = [], where holds: (Int) -> Bool
    ) -> (frame: CGRect, count: Int) {
        var frame = CGRect.null, count = 0
        for index in 0..<columns * rows {
            let place = CGRect(
                x: CGFloat(index % columns) * square, y: CGFloat(index / columns) * square, width: square,
                height: square)
            if let part, !part.contains(place) { continue }
            if hidden.contains(where: { $0.intersects(place) }) || !holds(index) { continue }
            frame = frame.union(place)
            count += 1
        }
        return (frame, count)
    }

    /// Where two pictures are further apart than this.
    public func apart(
        _ one: [SIMD4<Float>], _ two: [SIMD4<Float>], by tolerance: Float, in part: CGRect?, without hidden: [CGRect]
    ) -> (frame: CGRect, count: Int) {
        area(in: part, without: hidden) { Self.difference(one[$0], two[$0]) > tolerance }
    }

    /// Where a picture is lighter or darker than both the one before and the one after.
    /// - Parameter ground: A sheet that covers what was before, until what comes after stands on it.
    public func outside(
        _ now: [SIMD4<Float>], before: [SIMD4<Float>], after: [SIMD4<Float>], by tolerance: Float,
        over ground: SIMD4<Float>? = nil, in part: CGRect?, without hidden: [CGRect]
    ) -> (frame: CGRect, count: Int) {
        area(in: part, without: hidden) { index in
            var low = pointwiseMin(before[index], after[index]), high = pointwiseMax(before[index], after[index])
            if let ground { (low, high) = (pointwiseMin(low, ground), pointwiseMax(high, ground)) }
            (low, high) = (low - tolerance, high + tolerance)
            return any(now[index] .< low) || any(now[index] .> high)
        }
    }
}
