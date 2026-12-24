import SelancarCore
import SwiftUI

/// Every color in Selancar, for light and dark. Views never write one themselves.
///
/// Navy tints the frame. The accent is only for what is active and for the main action.
enum Theme {
    static let chrome = dynamic(light: 0xE9EDF4, dark: 0x040609)
    static let surface = dynamic(light: 0xFCFDFF, dark: 0x070A10)
    static let ink = dynamic(light: 0x0E1729, dark: 0xEDF2FB)
    static let quiet = dynamic(light: 0x4E5A70, dark: 0x96A3BA, strong: (0x36425A, 0xC5CFE0))
    static let accent = dynamic(light: 0x1F57B8, dark: 0x6DB3FF, strong: (0x103C86, 0xA9D2FF))
    /// Text and symbols on the accent color.
    static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x05101F)
    /// Switches keep these colors also while the window is not in front.
    static let switchOn = dynamic(light: 0x1F57B8, dark: 0x2F7BE0, strong: (0x103C86, 0x6DB3FF))
    static let switchOff = dynamic(light: 0x78849A, dark: 0x66738E, strong: (0x5F6B80, 0x8C99B0))
    static let switchKnobOff = dynamic(light: 0xFFFFFF, dark: 0xEDF2FB)
    static let warning = dynamic(light: 0xA8381A, dark: 0xF08A6C, strong: (0x8A2A10, 0xFFB9A3))

    /// The sidebar and the side panel.
    static let panel = dynamic(light: 0xF3F6FA, dark: 0x080B12)
    /// Behind the icon of a site that would vanish: light for a dark mark, dark for a light one.
    static let iconTile = dynamic(light: 0x5B6679, dark: 0xD9DFEA)
    /// Behind the icon of a service. The makers draw their icons for white or for near black.
    static let serviceTile = dynamic(light: 0xFFFFFF, dark: 0x111827)
    /// The input lies on the page color and has to stand out from it.
    static let input = dynamic(light: 0xFFFFFF, dark: 0x111723)
    /// Behind the active tab.
    static let highlight = dynamic(light: 0xFFFFFF, dark: 0x14213D)
    /// Behind tabs that are selected together.
    static let selected = dynamic(light: 0x1F57B8, dark: 0x6DB3FF, lightAlpha: 0.13, darkAlpha: 0.18, strongAlpha: 0.2)
    static let hover = dynamic(light: 0x102A60, dark: 0x96B9FF, lightAlpha: 0.08, darkAlpha: 0.11, strongAlpha: 0.2)
    static let field = dynamic(light: 0x102A60, dark: 0x96B9FF, lightAlpha: 0.06, darkAlpha: 0.08, strongAlpha: 0.14)
    /// The address bar while nobody uses it, on the frame of the window.
    static let bar = dynamic(light: 0x102A60, dark: 0x96B9FF, lightAlpha: 0.035, darkAlpha: 0.075, strongAlpha: 0.12)
    static let barHover = dynamic(light: 0xFFFFFF, dark: 0x96B9FF, lightAlpha: 0.75, darkAlpha: 0.13)
    static let hairline = dynamic(light: 0x102248, dark: 0x96B9FF, alpha: 0.11, strongAlpha: 0.55)
    /// Around every surface with Increase Contrast.
    static let strongEdge = dynamic(light: 0x0E1729, dark: 0xEDF2FB, alpha: 0.6)
    /// Around a panel that floats. Soft enough not to read as a border.
    static let floatingEdge = dynamic(light: 0x102248, dark: 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.09, strongAlpha: 0.55)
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

    /// How much of the ink a word gets that steps back a little. With Increase Contrast nothing steps back.
    static func presence(_ opacity: Double) -> Double { DisplayNeeds.shared.increasesContrast ? 1 : opacity }

    /// Code is mostly ink. Few colors, each dark or light enough for text on the box it stands in.
    static func code(_ tint: CodeReader.Tint) -> Color {
        switch tint {
        case .keyword: accent
        case .text, .added: dynamic(light: 0x2A6632, dark: 0x8CCB94, strong: (0x1D4B24, 0xB4E4BA))
        case .number: dynamic(light: 0x8A4310, dark: 0xE8AD7C, strong: (0x66300A, 0xFFD0AC))
        case .name: dynamic(light: 0x0D615C, dark: 0x79CEC6, strong: (0x084743, 0xA9E8E2))
        case .comment: quiet
        case .removed: warning
        }
    }

    /// The series of a chart, in this order. Neighbors can be told apart also by people who see fewer colors. Whoever
    /// changes one has to check all of them again.
    static func chart(_ series: Int) -> Color {
        switch series {
        case 0: dynamic(light: 0x2F6FD6, dark: 0x4F8FF0)
        case 1: dynamic(light: 0xC2601A, dark: 0xD9762A)
        case 2: dynamic(light: 0x0B8F80, dark: 0x1FA58F)
        case 3: dynamic(light: 0x7553C4, dark: 0x9478E6)
        case 4: dynamic(light: 0x9A7000, dark: 0xB08A20)
        default: dynamic(light: 0xC04680, dark: 0xDB5C96)
        }
    }

    /// Something works, or may happen by itself.
    static let fine = dynamic(light: 0x1C7A4B, dark: 0x7FD6A6, strong: (0x105A35, 0xA9E8C6))

    /// Each category of the Gallery has a calm color of its own.
    static func category(_ name: String) -> Color {
        switch name {
        case "Writing": group(.purple)
        case "Shopping": group(.green)
        case "Learning": group(.yellow)
        case "Daily life": group(.orange)
        case "Work": group(.teal)
        default: group(.blue)
        }
    }

    static func group(_ color: TabGroup.Color) -> Color {
        switch color {
        case .blue: dynamic(light: 0x2F6FD6, dark: 0x78B4FF, strong: (0x1F55AD, 0x78B4FF))
        case .teal: dynamic(light: 0x13857F, dark: 0x5CCFC5, strong: (0x0C625D, 0x5CCFC5))
        case .green: dynamic(light: 0x37833F, dark: 0x82CF8B, strong: (0x285F31, 0x82CF8B))
        case .yellow: dynamic(light: 0x986C06, dark: 0xE6C25F, strong: (0x735204, 0xE6C25F))
        case .orange: dynamic(light: 0xB45A17, dark: 0xF2A56B, strong: (0x8A420E, 0xF2A56B))
        case .pink: dynamic(light: 0xC04680, dark: 0xF295BF, strong: (0x96305F, 0xF295BF))
        case .purple: dynamic(light: 0x7553C4, dark: 0xB69DF5, strong: (0x54379C, 0xB69DF5))
        case .grey: dynamic(light: 0x667288, dark: 0x9AA6BB, strong: (0x485266, 0x9AA6BB))
        }
    }

    /// The middle of the glow of a profile. In the dark theme it is a deeper color, so it shows without making the ground
    /// lighter than text can bear.
    static func glow(of color: TabGroup.Color) -> Color {
        let color = NSColor(group(color))
        return Color(
            nsColor: NSColor(name: nil) { appearance in
                guard appearance.isDark else { return color.withAlphaComponent(0.19) }
                return (color.blended(withFraction: 0.4, of: .black) ?? color).withAlphaComponent(0.43)
            })
    }

    /// Behind the active tab. In the dark theme it has the color of its profile when there are several.
    static func highlight(of profile: TabGroup.Color?) -> Color {
        guard let profile else { return highlight }
        let color = NSColor(group(profile)), plain = NSColor(highlight)
        return Color(
            nsColor: NSColor(name: nil) { appearance in
                guard appearance.isDark else { return plain }
                let ground = NSColor(srgbRed: 0x0C / 255, green: 0x11 / 255, blue: 0x19 / 255, alpha: 1)
                return ground.blended(withFraction: 0.18, of: color) ?? plain
            })
    }

    /// Behind a tab the pointer is on.
    static func hover(of profile: TabGroup.Color?) -> Color {
        guard let profile else { return hover }
        let color = NSColor(group(profile)), plain = NSColor(hover)
        return Color(
            nsColor: NSColor(name: nil) { appearance in
                var ground = plain
                appearance.performAsCurrentDrawingAppearance { ground = plain.usingColorSpace(.sRGB) ?? plain }
                return appearance.isDark ? color.withAlphaComponent(ground.alphaComponent) : plain
            })
    }

    static let sidebarRadius: CGFloat = 14
    /// Toolbar buttons follow the corners of the sidebar and the side panel.
    static let buttonRadius = Corner.radius(in: sidebarRadius)
    static let pageRadius: CGFloat = 10
    /// Where macOS lets the cards of a form begin. What stands below a form begins and ends there too.
    static let formEdge: CGFloat = 20
    static let tabRadius: CGFloat = 9
    /// Over the page while the command window is open. The page can still be read.
    static let veil = dynamic(light: 0x14326E, dark: 0x000000, lightAlpha: 0.12, darkAlpha: 0.32)
    static let inputRadius: CGFloat = 18

    /// The font of the logo, for the titles of setup. All other text is in the system's font.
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

    /// - Parameters:
    ///   - strong: The color with Increase Contrast, light and dark.
    ///   - strongAlpha: How much of it is seen then.
    private static func dynamic(
        light: UInt32, dark: UInt32, alpha: CGFloat = 1, strong: (light: UInt32, dark: UInt32)? = nil, strongAlpha: CGFloat? = nil
    ) -> Color {
        dynamic(light: light, dark: dark, lightAlpha: alpha, darkAlpha: alpha, strong: strong, strongAlpha: strongAlpha)
    }

    private static func dynamic(
        light: UInt32, dark: UInt32, lightAlpha: CGFloat, darkAlpha: CGFloat, strong: (light: UInt32, dark: UInt32)? = nil,
        strongAlpha: CGFloat? = nil
    ) -> Color {
        // Before the first color is asked for, the contrast it depends on has to be known.
        _ = DisplayNeeds.shared
        return Color(
            // AppKit and SwiftUI ask for it on any thread while they draw.
            nsColor: NSColor(name: nil) { @Sendable appearance in
                // A switch in macOS can reach the appearance before the app is told about it.
                let isDark = appearance.isDark, isStrong = DisplayNeeds.contrast.isIncreased || appearance.isStrong
                let hex = isStrong ? (isDark ? strong?.dark ?? dark : strong?.light ?? light) : isDark ? dark : light
                return NSColor(
                    srgbRed: CGFloat(hex >> 16 & 0xFF) / 255,
                    green: CGFloat(hex >> 8 & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255,
                    alpha: isStrong ? strongAlpha ?? (isDark ? darkAlpha : lightAlpha) : isDark ? darkAlpha : lightAlpha
                )
            })
    }
}

extension NSAppearance {
    nonisolated var isStrong: Bool { name == .accessibilityHighContrastAqua || name == .accessibilityHighContrastDarkAqua }
    nonisolated var isDark: Bool {
        let all: [Name] = [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]
        return [.darkAqua, .accessibilityHighContrastDarkAqua].contains(bestMatch(from: all))
    }
}

extension CGFloat {
    /// 0 before `start`, 1 after `end`, smooth in between.
    func eased(from start: CGFloat, to end: CGFloat) -> CGFloat {
        let t = Swift.min(Swift.max((self - start) / (end - start), 0), 1)
        return t * t * (3 - 2 * t)
    }
}
