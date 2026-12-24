import Foundation

/// What has to be known of a picture so that text can stand on it: its darkest and its brightest color. And which colors
/// a theme could take from it.
public struct PictureReading: Equatable, Sendable {
    public let darkest, brightest: Shade
    /// The most common first. Empty for a grey picture.
    public let colors: [Shade]

    /// - Parameter pixels: Red, green, blue and one unused byte for each, in sRGB.
    public init(pixels: [UInt8]) {
        var linear = [Double](repeating: 0, count: 256)
        for value in 0..<256 { linear[value] = Shade(UInt32(value) << 16).luminance }
        let green = 0.7152 / 0.2126, blue = 0.0722 / 0.2126
        var (low, high) = ((Double.infinity, 0), (-Double.infinity, 0))
        // Colors that look alike count together.
        var buckets: [Int: (count: Double, red: Double, green: Double, blue: Double)] = [:]
        let count = pixels.count / 4
        let step = max(1, count / 20_000)
        for pixel in 0..<count {
            let (r, g, b) = (Int(pixels[pixel * 4]), Int(pixels[pixel * 4 + 1]), Int(pixels[pixel * 4 + 2]))
            let light = linear[r] + linear[g] * green + linear[b] * blue
            if light < low.0 { low = (light, pixel) }
            if light > high.0 { high = (light, pixel) }
            guard pixel % step == 0 else { continue }
            let seen = SeenColor(Shade(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255))
            guard seen.strength > 0.035, (0.2...0.95).contains(seen.lightness) else { continue }
            let part = buckets[Int(seen.hue * 18) % 18] ?? (0, 0, 0, 0)
            // A small strong spot says more about a picture than a large pale area.
            let weight = seen.strength
            buckets[Int(seen.hue * 18) % 18] = (
                part.count + weight, part.red + Double(r) * weight, part.green + Double(g) * weight,
                part.blue + Double(b) * weight
            )
        }
        func shade(_ pixel: Int) -> Shade {
            guard count > 0 else { return .black }
            return Shade(
                red: Double(pixels[pixel * 4]) / 255, green: Double(pixels[pixel * 4 + 1]) / 255,
                blue: Double(pixels[pixel * 4 + 2]) / 255)
        }
        (darkest, brightest) = (shade(low.1), shade(high.1))
        let all = buckets.values.reduce(0) { $0 + $1.count }
        colors = buckets.sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }
            .filter { $0.value.count > all * 0.08 }.prefix(3)
            .map {
                Shade(
                    red: $0.value.red / $0.value.count / 255, green: $0.value.green / $0.value.count / 255,
                    blue: $0.value.blue / $0.value.count / 255)
            }
    }
}

extension Palette {
    /// How much of the page color lies over a picture, so that text on it can be read. Not more than it needs.
    public func veil(over picture: PlacedPicture, _ side: Side) -> Double {
        let ground = side.isDark ? picture.brightest : picture.darkest
        // A color and a grey of the same brightness do not mix the same way with the page color. The rest is for that.
        let grey = SeenColor(lightness: 0, strength: 0, hue: 0).shade(luminance: ground.luminance)
        let least = side.isStrong ? 7.0 : 4.6
        let need =
            [ground, grey].map { ground in
                share(from: 0, to: 1) {
                    self[.surface][side].opacity($0).over(ground)
                } reaches: { ground in
                    self[.ink][side].contrast(to: ground) >= least
                }
            }.max() ?? 1
        return need == 0 ? 0 : min(1, need + 0.02)
    }

    /// How much of the accent the drawn backgrounds may lay over the page, all of their shapes together.
    public func mostColor(_ side: Side) -> Double {
        let most = side.isStrong ? 0.1 : side.isDark ? 0.24 : 0.2
        return most
            - share(from: 0, to: most) {
                self[.accent][side].opacity(most - $0).over(self[.surface][side])
            } reaches: {
                canBeRead(on: $0, side)
            }
    }

    private func canBeRead(on ground: Shade, _ side: Side) -> Bool {
        [Role.ink, .quiet].allSatisfy { self[$0][side].contrast(to: ground) >= (side.isStrong ? 5.5 : 4.5) }
    }

    /// The smallest share that is enough, or `to` when none is.
    private func share(from: Double, to: Double, _ ground: (Double) -> Shade, reaches: (Shade) -> Bool) -> Double {
        if reaches(ground(from)) { return from }
        var (low, high) = (from, to)
        for _ in 0..<14 {
            let middle = (low + high) / 2
            if reaches(ground(middle)) { high = middle } else { low = middle }
        }
        return high
    }
}
