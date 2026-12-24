import Foundation

/// How much of the ground of a place has to lie over a color of a picture there, so that all text on it can be read.
///
/// It is worked out for each color and not for the picture as a whole: a moon in a night sky gets as dark as it has to, and
/// the sky stays as it was made.
public struct Veils: Equatable, Sendable {
    public let side: Side
    private let ground: Shade
    private let steps: [Double]

    public init(_ palette: Palette, at place: PicturePlace, _ side: Side) {
        let count = 64, own = palette.onPicture(), ground = palette[place.ground][side]
        (self.side, self.ground) = (side, ground)
        let grey = SeenColor(lightness: 0.5, strength: 0, hue: 0)
        /// How bright a step is, from the ground outwards. Always the harder end of it.
        func light(_ step: Int) -> Double {
            let light = Double(side.isDark ? step + 1 : count - 1 - step) / Double(count)
            return light * light
        }
        var needs: [Double] = []
        for step in 0..<count {
            // Colors of the same brightness do not mix the same way with the ground.
            let colors = [grey.shade(luminance: light(step))] + Self.pure.map { Self.color($0, luminance: light(step)) }
            let need =
                colors.map { shade in
                    palette.share(from: 0, to: 1) {
                        ground.opacity($0).over(shade)
                    } reaches: {
                        own.canStand(on: $0, at: place, side)
                    }
                }.max() ?? 1
            needs.append(max(needs.last ?? 0, need == 0 ? 0 : min(1, need + 0.02)))
        }
        // All that is too bright would end as one flat color. So it already begins a little earlier, and keeps its shape.
        let free = needs.firstIndex { $0 > 0 } ?? count
        if free > 0, free < count {
            let first = free * 3 / 5, edge = light(free - 1).squareRoot(), start = light(first).squareRoot()
            for step in first..<count {
                let part = Double(step - first) / Double(max(1, count - 1 - first))
                let wanted = start + (edge - start) * (1 - (1 - part) * (1 - part)), shade = grey.shade(luminance: light(step))
                let knee = palette.share(from: 0, to: 1) {
                    ground.opacity($0).over(shade)
                } reaches: {
                    side.isDark ? $0.luminance <= wanted * wanted : $0.luminance >= wanted * wanted
                }
                needs[step] = max(needs[step], knee)
            }
            for step in first + 1..<count { needs[step] = max(needs[step], needs[step - 1]) }
        }
        steps = needs
    }

    /// The strongest colors of a screen, in linear light. A channel that is empty makes the most trouble.
    private static let pure: [(Double, Double, Double)] = [
        (1, 0, 0), (0, 1, 0), (0, 0, 1), (1, 1, 0), (1, 0, 1), (0, 1, 1), (1, 0, 0.25), (0.25, 0, 1), (1, 0.25, 0), (0, 0.25, 1),
    ]

    /// Darker towards black and brighter towards white, until it is as bright as asked.
    private static func color(_ pure: (Double, Double, Double), luminance: Double) -> Shade {
        let own = 0.2126 * pure.0 + 0.7152 * pure.1 + 0.0722 * pure.2
        func channel(_ value: Double) -> Double {
            Shade.curved(luminance <= own ? value * luminance / own : value + (1 - value) * (luminance - own) / (1 - own))
        }
        return Shade(red: channel(pure.0), green: channel(pure.1), blue: channel(pure.2))
    }

    /// The color as it is seen.
    public func over(_ shade: Shade) -> Shade {
        let light = max(shade.luminance, 0).squareRoot() * Double(steps.count)
        let place = side.isDark ? light : Double(steps.count) - light
        return ground.opacity(steps[min(max(Int(place), 0), steps.count - 1)]).over(shade)
    }

    /// The same as a table for the graphics card: red goes first, then green, then blue.
    public func table(_ size: Int) -> [Float] {
        var table: [Float] = []
        table.reserveCapacity(size * size * size * 4)
        let last = Double(size - 1)
        for blue in 0..<size {
            for green in 0..<size {
                for red in 0..<size {
                    let seen = over(Shade(red: Double(red) / last, green: Double(green) / last, blue: Double(blue) / last))
                    table += [Float(seen.red), Float(seen.green), Float(seen.blue), 1]
                }
            }
        }
        return table
    }
}
