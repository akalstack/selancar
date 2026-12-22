import SelancarCore
import SwiftUI

/// Every color in Selancar, for light and dark. Views never write one themselves.
///
/// Navy tints the frame. The accent is only for what is active and for the main action.
enum Theme {
    static let chrome = dynamic(light: 0xE9EDF4, dark: 0x040609)
    static let surface = dynamic(light: 0xFCFDFF, dark: 0x070A10)
    static let ink = dynamic(light: 0x0E1729, dark: 0xEDF2FB)
    static let quiet = dynamic(light: 0x5A667C, dark: 0x8C99B0)
    static let accent = dynamic(light: 0x1F57B8, dark: 0x6DB3FF)
    /// The greeting: a quiet first part, then a second part that goes from one color to the other.
    static let hello = dynamic(light: 0x56647D, dark: 0x93A3BF)
    static let questionStart = dynamic(light: 0x0E1F45, dark: 0xFFFFFF)
    static let questionEnd = dynamic(light: 0x1F57B8, dark: 0x9CCBFF)
    /// Text and symbols on the accent color.
    static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x05101F)
    /// Switches keep these colors also while the window is not in front.
    static let switchOn = dynamic(light: 0x1F57B8, dark: 0x2F7BE0)
    static let switchOff = dynamic(light: 0xC3CBD9, dark: 0x3A455C)
    static let switchKnobOff = dynamic(light: 0xFFFFFF, dark: 0xB9C3D5)
    static let warning = dynamic(light: 0xB8401F, dark: 0xF08A6C)

    /// The sidebar and the side panel.
    static let panel = dynamic(light: 0xF3F6FA, dark: 0x080B12)
    /// The input lies on the page color and has to stand out from it.
    static let input = dynamic(light: 0xFFFFFF, dark: 0x111723)
    /// Behind the active tab.
    static let highlight = dynamic(light: 0xFFFFFF, dark: 0x14213D)
    /// Behind tabs that are selected together.
    static let selected = dynamic(light: 0x1F57B8, dark: 0x6DB3FF, lightAlpha: 0.13, darkAlpha: 0.18)
    static let hover = dynamic(light: 0x102A60, dark: 0x96B9FF, lightAlpha: 0.08, darkAlpha: 0.11)
    static let field = dynamic(light: 0x102A60, dark: 0x96B9FF, lightAlpha: 0.06, darkAlpha: 0.08)
    /// The address bar while nobody uses it, on the frame of the window.
    static let bar = dynamic(light: 0x102A60, dark: 0x96B9FF, lightAlpha: 0.055, darkAlpha: 0.075)
    static let barHover = dynamic(light: 0xFFFFFF, dark: 0x96B9FF, lightAlpha: 0.75, darkAlpha: 0.13)
    static let hairline = dynamic(light: 0x102248, dark: 0x96B9FF, alpha: 0.11)
    /// Around a panel that floats. Soft enough not to read as a border.
    static let floatingEdge = dynamic(light: 0x102248, dark: 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.09)
    /// Behind selected text.
    static let selection = dynamic(light: 0x1F57B8, dark: 0x6DB3FF, lightAlpha: 0.24, darkAlpha: 0.34)
    /// What the person said in a chat.
    static let bubble = dynamic(light: 0xE4ECF8, dark: 0x14213D)
    /// The quiet light under the input.
    static let glow = dynamic(light: 0x5A96F0, dark: 0x2E6CD6, lightAlpha: 0.38, darkAlpha: 0.55)
    static let shadow = dynamic(light: 0x14326E, dark: 0x000000)

    /// Near black and near white on the glass of the sidebar, so its text can be read over any page.
    static let glassTint = dynamic(light: 0xF6F9FD, dark: 0x05070C, lightAlpha: 0.6, darkAlpha: 0.6)
    static let glassCover = dynamic(light: 0xF8FBFF, dark: 0x05070C, lightAlpha: 0.85, darkAlpha: 0.78)

    /// The two drops of the logo, each from its thin tail to its round head. From design/logo/README.md.
    static let logoLower = [dynamic(light: 0x2268D6, dark: 0x3C95FF), dynamic(light: 0x4B94F0, dark: 0x97D1FF)]
    static let logoUpper = [dynamic(light: 0x33599B, dark: 0x9CC4F5), dynamic(light: 0x122850, dark: 0xFFFFFF)]
    /// Too small for a gradient.
    static let logoLowerFlat = dynamic(light: 0x2F7BE0, dark: 0x6DB3FF)
    static let logoUpperFlat = dynamic(light: 0x16305F, dark: 0xFFFFFF)

    /// The window buttons in the small picture of setup, in the colors macOS gives them.
    static let windowButtons = [
        dynamic(light: 0xFF5F57, dark: 0xFF5F57), dynamic(light: 0xFEBC2E, dark: 0xFEBC2E),
        dynamic(light: 0x28C840, dark: 0x28C840),
    ]

    static func group(_ color: TabGroup.Color) -> Color {
        switch color {
        case .blue: dynamic(light: 0x2F6FD6, dark: 0x78B4FF)
        case .teal: dynamic(light: 0x13857F, dark: 0x5CCFC5)
        case .green: dynamic(light: 0x3B8A46, dark: 0x82CF8B)
        case .yellow: dynamic(light: 0xA9790A, dark: 0xE6C25F)
        case .orange: dynamic(light: 0xC0621B, dark: 0xF2A56B)
        case .pink: dynamic(light: 0xC04680, dark: 0xF295BF)
        case .purple: dynamic(light: 0x7553C4, dark: 0xB69DF5)
        case .grey: dynamic(light: 0x667288, dark: 0x9AA6BB)
        }
    }

    static let sidebarRadius: CGFloat = 14
    /// Toolbar buttons follow the corners of the sidebar and the side panel.
    static let buttonRadius = Corner.radius(in: sidebarRadius)
    static let pageRadius: CGFloat = 10
    static let tabRadius: CGFloat = 9
    static let inputRadius: CGFloat = 18

    /// The font of the logo, for the greeting and the titles of setup. All other text is in the system's font.
    private static func titleFont(_ size: CGFloat) -> Font {
        hasTitleFont ? .custom(titleFontName, fixedSize: size) : .system(size: size, weight: .medium)
    }
    /// Its letters stand closer together than the font has them, its words do not.
    static func title(_ text: String, size: CGFloat) -> Text {
        var title = AttributedString(text)
        title.font = titleFont(size)
        title.tracking = size * -0.035
        for index in title.characters.indices where title.characters[index] == " " {
            title[index..<title.index(afterCharacter: index)].tracking = size * 0.02
        }
        return Text(title)
    }
    private static let titleFontName = "PlusJakartaSans-Medium"
    private static let hasTitleFont = NSFont(name: titleFontName, size: 12) != nil

    private static func dynamic(light: UInt32, dark: UInt32, alpha: CGFloat = 1) -> Color {
        dynamic(light: light, dark: dark, lightAlpha: alpha, darkAlpha: alpha)
    }

    private static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat, darkAlpha: CGFloat) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                let hex = isDark ? dark : light
                return NSColor(
                    srgbRed: CGFloat(hex >> 16 & 0xFF) / 255,
                    green: CGFloat(hex >> 8 & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255,
                    alpha: isDark ? darkAlpha : lightAlpha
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
