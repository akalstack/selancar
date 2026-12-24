import Foundation

/// One color with how much of it is seen. A plain value, safe on every thread.
public struct Shade: Hashable, Sendable {
    public var red, green, blue, alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        (self.red, self.green, self.blue, self.alpha) = (red, green, blue, alpha)
    }

    public init(_ hex: UInt32, alpha: Double = 1) {
        self.init(
            red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255,
            alpha: alpha)
    }

    /// Without how much of it is seen.
    public var hex: UInt32 {
        [red, green, blue].reduce(0) { $0 << 8 | UInt32((min(max($1, 0), 1) * 255).rounded()) }
    }

    public static let white = Shade(0xFFFFFF), black = Shade(0x000000), clear = Shade(0x000000, alpha: 0)

    public func opacity(_ opacity: Double) -> Shade {
        var shade = self
        shade.alpha *= opacity
        return shade
    }

    /// This one lying on another, mixed as the screen does it.
    public func over(_ ground: Shade) -> Shade {
        func mix(_ a: Double, _ b: Double) -> Double { a * alpha + b * (1 - alpha) }
        return Shade(red: mix(red, ground.red), green: mix(green, ground.green), blue: mix(blue, ground.blue), alpha: 1)
    }

    /// A step from this color to another.
    public func blended(_ part: Double, with other: Shade) -> Shade {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * part }
        return Shade(red: mix(red, other.red), green: mix(green, other.green), blue: mix(blue, other.blue), alpha: alpha)
    }

    /// How bright it is to the eye, as WCAG measures it.
    public var luminance: Double {
        0.2126 * Self.linear(red) + 0.7152 * Self.linear(green) + 0.0722 * Self.linear(blue)
    }

    /// From 1, the same, to 21, black on white. Both have to be solid.
    public func contrast(to other: Shade) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    fileprivate static func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    fileprivate static func curved(_ c: Double) -> Double { c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055 }
}

/// A color as people see it: how light, how colorful, and which color. Steps of the same size look the same size.
/// After Björn Ottosson's OKLab.
public struct SeenColor: Equatable, Sendable {
    /// From 0, black, to 1, white.
    public var lightness: Double
    /// 0 is grey. The strongest colors of a screen have about 0.3.
    public var strength: Double
    /// In turns: 0 to 1.
    public var hue: Double

    public init(lightness: Double, strength: Double, hue: Double) {
        (self.lightness, self.strength, self.hue) = (lightness, strength, hue)
    }

    public init(_ shade: Shade) {
        let r = Shade.linear(shade.red), g = Shade.linear(shade.green), b = Shade.linear(shade.blue)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let x = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let y = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        strength = (x * x + y * y).squareRoot()
        let turn = atan2(y, x) / (2 * .pi)
        hue = turn < 0 ? turn + 1 : turn
    }

    private var linear: (Double, Double, Double) {
        let x = strength * cos(hue * 2 * .pi), y = strength * sin(hue * 2 * .pi)
        func cube(_ value: Double) -> Double { value * value * value }
        let l = cube(lightness + 0.3963377774 * x + 0.2158037573 * y)
        let m = cube(lightness - 0.1055613458 * x - 0.0638541728 * y)
        let s = cube(lightness - 0.0894841775 * x - 1.2914855480 * y)
        return (
            4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s, -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
        )
    }

    private var fits: Bool {
        let (r, g, b) = linear
        return [r, g, b].allSatisfy { (-0.0005...1.0005).contains($0) }
    }

    /// The nearest color a screen can show: as light and of the same hue, less colorful when it has to be.
    public func shade(alpha: Double = 1) -> Shade {
        var color = self
        color.lightness = min(max(lightness, 0), 1)
        if !color.fits {
            var (low, high) = (0.0, strength)
            for _ in 0..<20 {
                color.strength = (low + high) / 2
                if color.fits { low = color.strength } else { high = color.strength }
            }
            color.strength = low
        }
        let (r, g, b) = color.linear
        func curved(_ c: Double) -> Double { Shade.curved(min(max(c, 0), 1)) }
        return Shade(red: curved(r), green: curved(g), blue: curved(b), alpha: alpha)
    }

    /// As bright as asked, measured as contrast measures it. So another hue keeps the contrast of the first one.
    public func shade(luminance: Double, alpha: Double = 1) -> Shade {
        var (low, high) = (0.0, 1.0)
        var color = self
        for _ in 0..<24 {
            color.lightness = (low + high) / 2
            if color.shade().luminance < luminance { low = color.lightness } else { high = color.lightness }
        }
        return color.shade(alpha: alpha)
    }
}
