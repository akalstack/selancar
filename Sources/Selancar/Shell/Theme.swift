import SwiftUI

enum Theme {
    static let chrome = dynamic(light: 0xE3EAE8, dark: 0x141B1C)
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x1F292A)
    static let ink = dynamic(light: 0x13211F, dark: 0xE4EDEB)
    static let quiet = dynamic(light: 0x56666A, dark: 0x93A3A2)
    static let accent = dynamic(light: 0x0B7A75, dark: 0x52C7B8)
    static let warning = dynamic(light: 0xC2492B, dark: 0xF08A6C)
    /// Behind the active tab.
    static let highlight = dynamic(light: 0xFFFFFF, dark: 0x4D6064)
    static let hover = dynamic(light: 0x13211F, dark: 0xE4EDEB, alpha: 0.07)
    static let field = dynamic(light: 0x13211F, dark: 0xE4EDEB, alpha: 0.07)
    static let hairline = dynamic(light: 0x13211F, dark: 0xE4EDEB, alpha: 0.12)

    /// Laid over glass so text stays readable above a bright or busy page.
    static let glassTint = dynamic(light: 0xF4F8F7, dark: 0x18211F, alpha: 0.55)
    /// Laid over the blur behind text, so it lets less through.
    static let readingTint = dynamic(light: 0xF4F8F7, dark: 0x18211F, alpha: 0.84)

    static let sidebarRadius: CGFloat = 14
    static let pageRadius: CGFloat = 10
    static let tabRadius: CGFloat = 9

    private static func dynamic(light: UInt32, dark: UInt32, alpha: CGFloat = 1) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
                return NSColor(
                    srgbRed: CGFloat(hex >> 16 & 0xFF) / 255,
                    green: CGFloat(hex >> 8 & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255,
                    alpha: alpha
                )
            })
    }
}

extension CGFloat {
    /// 0 before `start`, 1 after `end`, smooth in between.
    func eased(from start: CGFloat, to end: CGFloat) -> CGFloat {
        let t = Swift.min(Swift.max((self - start) / (end - start), 0), 1)
        return t * t * (3 - 2 * t)
    }
}
