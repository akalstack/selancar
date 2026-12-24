import Foundation

/// The soft color behind the player, from the cover of what plays.
public enum MediaColor {
    /// The color that says most about a picture: strong ones count more than grey, black and white.
    /// - Parameter pixels: Red, green, blue and alpha, each from 0 to 255.
    public static func of(_ pixels: [UInt8]) -> Shade? {
        var red = 0.0, green = 0.0, blue = 0.0, all = 0.0
        for start in stride(from: 0, to: pixels.count - 3, by: 4) {
            let r = Double(pixels[start]) / 255, g = Double(pixels[start + 1]) / 255, b = Double(pixels[start + 2]) / 255
            let most = max(r, g, b), least = min(r, g, b)
            let weight = (most > 0 ? (most - least) / most * most : 0) * Double(pixels[start + 3]) / 255
            (red, green, blue, all) = (red + r * weight, green + g * weight, blue + b * weight, all + weight)
        }
        // A picture without color has none to give.
        guard all > Double(pixels.count / 4) * 0.02 else { return nil }
        return Shade(red: red / all, green: green / all, blue: blue / all)
    }

    private static let strongest = 0.22

    /// How much of the color may lie on the ground, so that every text on it stays easy to read.
    public static func strength(of color: Shade, on ground: Shade, below texts: [Shade], least: Double = 4.5) -> Double {
        var strength = strongest
        while strength > 0.01 {
            let mixed = color.opacity(strength).over(ground)
            if texts.allSatisfy({ $0.over(mixed).contrast(to: mixed) >= least }) { return strength }
            strength -= 0.02
        }
        return 0
    }

    /// As people read a time: 3:07, or 1:02:45.
    public static func time(_ seconds: Double) -> String {
        let all = Int(max(0, seconds.isFinite ? seconds : 0)), rest = String(format: "%02d", all % 60)
        return all < 3600 ? "\(all / 60):\(rest)" : "\(all / 3600):\(String(format: "%02d", all / 60 % 60)):\(rest)"
    }
}
