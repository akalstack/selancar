import SelancarCore
import SwiftUI

/// Every color in Selancar by what it is for. Views never write one themselves. The values are in `Palette` and `Tone`.
///
/// Navy tints the frame. The accent is only for what is active and for the main action.
enum Theme {
    static let chrome = ThemeColor(.chrome)
    /// Every sheet: the page with its toolbar, a new tab, a chat, the AI panel.
    static let surface = ThemeColor(.lifted(.surface, 0.03))
    static let ink = ThemeColor(.ink)
    static let quiet = ThemeColor(.quiet)
    /// Symbols that only name something, or that can be pressed. Those that warn keep their own color.
    static let symbol = ThemeColor(.symbol)
    static let accent = ThemeColor(.accent)
    /// Text and symbols on the accent color.
    static let onAccent = ThemeColor(.onAccent)
    /// Switches keep these colors also while the window is not in front.
    static let switchOn = ThemeColor(.switchOn)
    static let switchOff = ThemeColor(.switchOff)
    static let switchKnobOff = ThemeColor(.knobOff)
    static let switchKnobOn = fixed(0xFFFFFF, 0xFFFFFF)
    /// Warnings, groups, charts and code mean something. They are the same in every theme.
    static let warning = ThemeColor(.fixed(.warning))

    /// The sidebar and the side panel.
    static let panel = ThemeColor(.lifted(.panel, 0.03))
    /// The same where they lie on the ground of the window, and the sheets there. In a theme with colors they are layers
    /// over its gradient. `seen(in:)` says which color that is at some place.
    static let panelLayer = ThemeColor(.lifted(.panelLayer, 0.03))
    static let pageLayer = ThemeColor(.lifted(.pageLayer, 0.03))
    /// Behind the icon of a site that would vanish: light for a dark mark, dark for a light one.
    static let iconTile = ThemeColor(.iconTile)
    /// Behind the icon of a service. The makers draw their icons for white or for near black.
    static let serviceTile = fixed(0xFFFFFF, 0x20242D)
    /// The input lies on the page color and has to stand out from it.
    static let input = ThemeColor(.lifted(.input, 0.02))
    /// Behind the active tab.
    static let highlight = ThemeColor(.raised)
    /// Behind tabs that are selected together.
    static let selected = ThemeColor(.selected)
    static let hover = ThemeColor(.hover)
    static let field = ThemeColor(ThemeColor.Source.field)
    /// The address bar while nobody uses it, on the frame of the window.
    static let bar = ThemeColor(.bar)
    static let barHover = ThemeColor(.barHover)
    static let hairline = ThemeColor(.hairline)
    /// Around every surface with Increase Contrast.
    static let strongEdge = ThemeColor(.strongEdge)
    /// Around a sheet. In the light its shadow and its color set it apart.
    static let sheetEdge = floatingEdge
    /// Around a panel that floats. Soft enough not to read as a border.
    static let floatingEdge = ThemeColor(.floatingEdge)
    /// Behind selected text.
    static let selection = ThemeColor(.selection)
    /// What the person said in a chat.
    static let bubble = ThemeColor(.bubble)
    /// The quiet light under the input.
    static let glow = ThemeColor(.glow)
    static let shadow = ThemeColor(.shadow)

    /// Near black and near white on the glass of the sidebar, so its text can be read over any page.
    static let glassTint = ThemeColor(.glassTint)
    static let glassCover = ThemeColor(.glassCover)

    /// The two drops of the logo, each from its thin tail to its round head. From design/logo/README.md.
    static let logoLower = [ThemeColor(.logoLowerTail), ThemeColor(.logoLowerHead)]
    static let logoUpper = [ThemeColor(.logoUpperTail), ThemeColor(.logoUpperHead)]
    /// Too small for a gradient.
    static let logoLowerFlat = ThemeColor(.logoLower)
    static let logoUpperFlat = ThemeColor(.logoUpper)

    /// The window buttons in the small picture of setup, in the colors macOS gives them.
    static let windowButtons = [
        fixed(0xFF5F57, 0xFF5F57), fixed(0xFEBC2E, 0xFEBC2E),
        fixed(0x28C840, 0x28C840),
    ]

    /// How much of the ink a word gets that steps back a little. With Increase Contrast nothing steps back.
    static func presence(_ opacity: Double) -> Double { DisplayNeeds.shared.increasesContrast ? 1 : opacity }

    /// Code is mostly ink. Few colors, each dark or light enough for text on the box it stands in.
    static func code(_ tint: CodeReader.Tint) -> ThemeColor {
        switch tint {
        case .keyword: accent
        case .text, .added: ThemeColor(.fixed(.codeText))
        case .number: ThemeColor(.fixed(.codeNumber))
        case .name: ThemeColor(.fixed(.codeName))
        case .comment: quiet
        case .removed: warning
        }
    }

    /// The series of a chart, in this order. Neighbors can be told apart also by people who see fewer colors. Whoever
    /// changes one has to check all of them again.
    static func chart(_ series: Int) -> ThemeColor {
        switch series {
        case 0: fixed(0x2F6FD6, 0x4F8FF0)
        case 1: fixed(0xC2601A, 0xD9762A)
        case 2: fixed(0x0B8F80, 0x1FA58F)
        case 3: fixed(0x7553C4, 0x9478E6)
        case 4: fixed(0x9A7000, 0xB08A20)
        default: fixed(0xC04680, 0xDB5C96)
        }
    }

    /// Something works, or may happen by itself.
    static let fine = ThemeColor(.fixed(.fine))

    /// Each category of the Gallery has a calm color of its own.
    static func category(_ name: String) -> ThemeColor {
        switch name {
        case "Writing": group(.purple)
        case "Shopping": group(.green)
        case "Learning": group(.yellow)
        case "Daily life": group(.orange)
        case "Work": group(.teal)
        default: group(.blue)
        }
    }

    static func group(_ color: TabGroup.Color) -> ThemeColor { ThemeColor(.fixed(.group(color))) }

    /// The middle of the glow of a profile.
    static func glow(of color: TabGroup.Color) -> ThemeColor { ThemeColor(.glow(.group(color))) }

    /// Behind the active tab. In the dark theme it has the color of its profile when there are several.
    static func highlight(of profile: TabGroup.Color?) -> ThemeColor {
        profile.map { ThemeColor(.openTab(.group($0))) } ?? highlight
    }

    /// Behind a tab the pointer is on.
    static func hover(of profile: TabGroup.Color?) -> ThemeColor {
        profile.map { ThemeColor(.pointedTab(.group($0))) } ?? hover
    }

    /// The sheets on the ground of the window: the sidebar, the page with its toolbar, the AI panel.
    static let sheetRadius = Corner.sheet
    /// What lies in a sheet with the same space around it follows its corners: buttons, tabs, the address, cards.
    static let buttonRadius = Corner.radius(in: sheetRadius)
    /// Of a page side by side with another one, in the sheet that both lie on.
    static let paneRadius = Corner.radius(in: sheetRadius, gap: SplitLayout.gap / 2)
    /// Where macOS lets the cards of a form begin. What stands below a form begins and ends there too.
    static let formEdge: CGFloat = 20
    static let tabRadius = buttonRadius
    /// Over the page while the command window is open. The page can still be read.
    static let veil = ThemeColor(.veil)
    /// The round button that sends, and the space between it and the two edges beside it.
    static let sendButton: (size: CGFloat, gap: CGFloat) = (30, 8)
    /// The same where the input is one line.
    static let lineButton: (size: CGFloat, gap: CGFloat) = (36, Corner.gap(of: 36, in: ShellLayout.plainInputHeight))
    /// The box follows its button.
    static let inputRadius = Corner.radius(around: sendButton.size, gap: sendButton.gap)
    /// The command window, and the input without AI.
    static let lineRadius = Corner.radius(around: lineButton.size, gap: lineButton.gap)
    /// Rows that belong together, on a sheet.
    static let cardRadius: CGFloat = 12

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

    private static func fixed(_ light: UInt32, _ dark: UInt32) -> ThemeColor { ThemeColor(.fixed(Tone(light, dark))) }
}

extension CGFloat {
    /// 0 before `start`, 1 after `end`, smooth in between.
    func eased(from start: CGFloat, to end: CGFloat) -> CGFloat {
        let t = Swift.min(Swift.max((self - start) / (end - start), 0), 1)
        return t * t * (3 - 2 * t)
    }
}
