import AppKit
import SelancarCore
import SwiftUI
import os

/// The letters of the browser itself, in the font of the theme. The only place that turns a theme's font into one that
/// draws. Code keeps letters of equal width, and symbols keep the size they have.
nonisolated enum Typeface {
    private struct Key: Hashable { let face: ThemeFont, size: CGFloat, weight: NSFont.Weight.RawValue }
    private static let known = OSAllocatedUnfairLock(uncheckedState: [Key: NSFont]())
    private static let scales = OSAllocatedUnfairLock(initialState: [String: CGFloat]())

    /// Never higher and never wider than the font of the system in this size, so nothing is cut off.
    static func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular, in face: ThemeFont) -> NSFont {
        let plain = NSFont.systemFont(ofSize: size, weight: weight)
        guard face != .system else { return plain }
        let key = Key(face: face, size: size, weight: weight.rawValue)
        if let font = known.withLockUnchecked({ $0[key] }) { return font }
        let font = make(plain, size, weight, face)
        known.withLockUnchecked { $0[key] = font }
        return font
    }

    private static func make(_ plain: NSFont, _ size: CGFloat, _ weight: NSFont.Weight, _ face: ThemeFont) -> NSFont {
        func design(_ design: NSFontDescriptor.SystemDesign) -> NSFont? {
            plain.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: size) }
        }
        let own: NSFont? =
            switch face {
            case .system: plain
            case .rounded: design(.rounded)
            case .serif: design(.serif)
            case .typewriter: design(.monospaced)
            case .family(let name): member(of: name, size, weight)
            }
        guard let own else { return plain }
        let scale = scale(of: own, name: "\(face.name) \(weight.rawValue)", beside: weight)
        // Small sizes are rounded, each font in its own way.
        var fitting = own.withSize(size * scale)
        let most = line(plain).height + 1
        for _ in 0..<12 where line(fitting).height > most { fitting = own.withSize(fitting.pointSize * 0.97) }
        return fitting
    }

    private static func member(of family: String, _ size: CGFloat, _ weight: NSFont.Weight) -> NSFont? {
        let traits = [NSFontDescriptor.TraitKey.weight: weight.rawValue]
        let found = NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: family, .traits: traits]), size: size)
        // macOS gives another family where this one is missing.
        let any = NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: family]), size: size)
        // One without letters of its own would show those of others, in any size.
        return [found, any].compactMap(\.self).first { $0.familyName == family && hasLetters($0) }
    }

    private static func hasLetters(_ font: NSFont) -> Bool {
        // Ornaments stand where the letters are.
        guard font.fontDescriptor.symbolicTraits.intersection(.classSymbolic) != .classSymbolic,
            !["Ornaments", "Dingbats", "Webdings", "Wingdings"].contains(where: { font.familyName?.contains($0) == true })
        else { return false }
        var letters = Array("AZaz09,?".utf16), glyphs = [CGGlyph](repeating: 0, count: letters.count)
        return CTFontGetGlyphsForCharacters(font, &letters, &glyphs, letters.count)
    }

    private static let sample = "Handgloves, New Tab 0123 Search or ask anything"

    private static func line(_ font: NSFont) -> CGSize { NSAttributedString(string: sample, attributes: [.font: font]).size() }

    private static func scale(of font: NSFont, name: String, beside weight: NSFont.Weight) -> CGFloat {
        if let scale = scales.withLock({ $0[name] }) { return scale }
        func facts(_ font: NSFont) -> (height: CGFloat, width: CGFloat) {
            // As macOS lays it out. What a font says of itself is often less.
            let line = line(font)
            return (max(line.height, font.ascender - font.descender + font.leading) / font.pointSize, line.width / font.pointSize)
        }
        let own = facts(font.withSize(40)), plain = facts(.systemFont(ofSize: 40, weight: weight))
        let scale =
            own.width > 0 && own.height > 0 ? min(1.12, plain.height / own.height, plain.width / own.width) : 1
        scales.withLock { $0[name] = scale }
        return scale
    }
}

nonisolated extension Font.Weight {
    fileprivate var forAppKit: NSFont.Weight {
        switch self {
        case .ultraLight: .ultraLight
        case .thin: .thin
        case .light: .light
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        case .black: .black
        default: .regular
        }
    }
}

extension View {
    /// The letters and symbols Selancar comes with, whatever the theme says. For what a person has to trust: questions,
    /// warnings, passwords, the name of the site.
    func keepingPeopleSafe() -> some View { environment(\.style, .standard) }

    /// Words of the browser, in the font of the theme.
    func words(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View { modifier(Words(size: size, weight: weight)) }
}

private struct Words: ViewModifier {
    @Environment(\.style) private var style
    let size: CGFloat
    let weight: Font.Weight

    func body(content: Content) -> some View {
        content.font(
            style.font == .system
                ? .system(size: size, weight: weight)
                : Font(Typeface.font(size, weight.forAppKit, in: style.font) as CTFont)
        )
        .modifier(CutOffMeter())
    }
}

extension Text {
    /// The same for a part of a longer text, which has no place of its own in the window.
    func words(_ size: CGFloat, _ weight: Font.Weight = .regular, in style: LookStyle) -> Text {
        font(
            style.font == .system
                ? .system(size: size, weight: weight) : Font(Typeface.font(size, weight.forAppKit, in: style.font) as CTFont))
    }
}

/// A symbol of the browser, as the theme draws it. What a set does not have is the standard one.
struct Sign: View {
    private let name: String
    @Environment(\.style) private var style

    init(_ name: String) { self.name = name }

    var body: some View {
        switch style.icons {
        case .standard: Image(systemName: name)
        case .thin: Image(systemName: name).fontWeight(.light)
        case .bold: Image(systemName: name).fontWeight(.bold)
        case .filled: Image(systemName: name).symbolVariant(.fill)
        case .pixel:
            if let drawing = PixelSign.all[name] {
                // The standard one keeps the place, so nothing moves with the set.
                Image(systemName: name).hidden().overlay {
                    PixelShape(rows: drawing).aspectRatio(1, contentMode: .fit).scaleEffect(1.15)
                }
            } else {
                Image(systemName: name)
            }
        }
    }
}

extension Label where Title == Text, Icon == Sign {
    /// A word with a symbol of the chosen set.
    init(_ title: String, sign: String) {
        self.init {
            Text(title)
        } icon: {
            Sign(sign)
        }
    }
}

/// Main symbols on a grid of 9 by 9, drawn for Selancar.
nonisolated enum PixelSign {
    static let all: [String: [String]] = [
        "xmark": ["", " x     x", "  x   x", "   x x", "    x", "   x x", "  x   x", " x     x"],
        "plus": ["", "    x", "    x", "    x", " xxxxxxx", "    x", "    x", "    x"],
        "checkmark": ["", "", "       x", "      x", " x   x", "  x x", "   x"],
        "chevron.left": ["", "     x", "    x", "   x", "  x", "   x", "    x", "     x"],
        "chevron.right": ["", "   x", "    x", "     x", "      x", "     x", "    x", "   x"],
        "chevron.down": ["", "", "", " x     x", "  x   x", "   x x", "    x"],
        "chevron.up": ["", "", "    x", "   x x", "  x   x", " x     x"],
        "arrow.up": ["    x", "   xxx", "  x x x", " x  x  x", "    x", "    x", "    x", "    x"],
        "arrow.clockwise": ["  xxxx x", " x    xx", "x    xxx", "x", "x       x", "x       x", " x     x", "  xxxxx"],
        "magnifyingglass": ["  xxx", " x   x", "x     x", "x     x", "x     x", " x   x", "  xxxx", "      xx", "       xx"],
        "ellipsis": ["", "", "", "", "xx xx xx", "xx xx xx"],
        "sidebar.left": ["", "xxxxxxxxx", "x  x    x", "x  x    x", "x  x    x", "x  x    x", "x  x    x", "xxxxxxxxx"],
        "sidebar.right": ["", "xxxxxxxxx", "x    x  x", "x    x  x", "x    x  x", "x    x  x", "x    x  x", "xxxxxxxxx"],
        "gearshape": ["   xxx", " x xxx x", "  xxxxx", "xxx   xxx", "xxx   xxx", "xxx   xxx", "  xxxxx", " x xxx x", "   xxx"],
        "bookmark": ["  xxxxx", "  x   x", "  x   x", "  x   x", "  x   x", "  x x x", "  xx xx", "  x   x"],
        "bubble.left": ["", " xxxxxxx", "x       x", "x       x", "x       x", " xxxxxxx", "  xx", "  x"],
        "pencil": ["      xx", "     x  x", "    x  x", "   x  x", "  x  x", " x  x", " x x", " xx"],
        "folder": ["", " xxx", "x   xxxx", "x       x", "x       x", "x       x", "x       x", " xxxxxxx"],
        "clock": ["  xxxxx", " x     x", "x   x   x", "x   x   x", "x   xxx x", "x       x", "x       x", " x     x", "  xxxxx"],
        "trash": ["   xxx", " xxxxxxx", "  x   x", "  x x x", "  x x x", "  x x x", "  x x x", "  xxxxx"],
        "star": ["    x", "    x", "   x x", "xxx   xxx", " x     x", "  x   x", "  x x x", " xx   xx"],
        "paintpalette": ["  xxxxx", " x     x", "x x x   x", "x       x", "x x   xx", "x    x", " x   x", "  xxx"],
        "puzzlepiece.extension": ["   xx", "   xx", "xxxxxxx", "x     x", "x     xxx", "x     xxx", "x     x", "xxxxxxx"],
        "square.and.pencil": ["xxxxx  x", "x     x x", "x    x x", "x   x x", "x   xx x", "x      x", "x      x", "xxxxxxxx"],
        "arrow.down.circle": [
            "  xxxxx", " x     x", "x   x   x", "x   x   x", "x x x x x", "x  xxx  x", "x   x   x", " x     x", "  xxxxx",
        ],
    ]
}

private nonisolated struct PixelShape: Shape {
    let rows: [String]

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height) / 9
        return Path { path in
            for (y, row) in rows.enumerated() {
                for (x, sign) in row.enumerated() where sign == "x" {
                    // A little larger, so no line shows between two of them.
                    path.addRect(
                        CGRect(
                            x: rect.midX + (CGFloat(x) - 4.5) * side, y: rect.midY + (CGFloat(y) - 4.5) * side,
                            width: side * 1.04,
                            height: side * 1.04))
                }
            }
        }
    }
}

/// A rounded rectangle with the corners of the theme. Used as `RoundedRectangle` is.
struct Rounded: View {
    @Environment(\.style) private var style
    private let radius: CGFloat
    private var edge: CGFloat = 0
    private var curve = RoundedCornerStyle.continuous

    init(_ radius: CGFloat) { self.radius = radius }
    /// A circle, except in a theme with square corners.
    static func circle(_ size: CGFloat) -> Rounded {
        var shape = Rounded(size / 2)
        shape.curve = .circular
        return shape
    }

    var body: some View { shape(in: style) }

    func inset(by edge: CGFloat) -> Rounded {
        var shape = self
        shape.edge += edge
        return shape
    }

    func shape(in style: LookStyle) -> some InsettableShape {
        RoundedRectangle(cornerRadius: style.radius(radius), style: curve).inset(by: edge)
    }

    func fill<Style: ShapeStyle>(_ fill: Style) -> RoundedFill<Style> { RoundedFill(shape: self, fill: fill) }

    func strokeBorder<Style: ShapeStyle>(_ line: Style, lineWidth: CGFloat = 1) -> some View {
        RoundedLine(shape: self, line: line, stroke: StrokeStyle(lineWidth: lineWidth))
    }
    func strokeBorder<Style: ShapeStyle>(_ line: Style, style: StrokeStyle) -> some View {
        RoundedLine(shape: self, line: line, stroke: style)
    }
}

struct RoundedFill<Fill: ShapeStyle>: View {
    @Environment(\.style) private var style
    let shape: Rounded
    let fill: Fill

    var body: some View { shape.shape(in: style).fill(fill) }

    func strokeBorder<Line: ShapeStyle>(_ line: Line, lineWidth: CGFloat = 1) -> some View {
        overlay { shape.strokeBorder(line, lineWidth: lineWidth) }
    }
}

private struct RoundedLine<Line: ShapeStyle>: View {
    @Environment(\.style) private var style
    let shape: Rounded
    let line: Line
    let stroke: StrokeStyle

    var body: some View { shape.shape(in: style).strokeBorder(line, style: stroke) }
}

private struct RoundedClip: ViewModifier {
    @Environment(\.style) private var style
    let shape: Rounded
    func body(content: Content) -> some View { content.clipShape(shape.shape(in: style)) }
}

private struct RoundedReach: ViewModifier {
    @Environment(\.style) private var style
    let kinds: ContentShapeKinds
    let shape: Rounded
    func body(content: Content) -> some View { content.contentShape(kinds, shape.shape(in: style)) }
}

extension View {
    func clipShape(_ shape: Rounded) -> some View { modifier(RoundedClip(shape: shape)) }
    func contentShape(_ shape: Rounded) -> some View { modifier(RoundedReach(kinds: .interaction, shape: shape)) }
    func contentShape(_ kinds: ContentShapeKinds, _ shape: Rounded) -> some View {
        modifier(RoundedReach(kinds: kinds, shape: shape))
    }
}

nonisolated extension LookStyle {
    func radius(_ standard: CGFloat) -> CGFloat { standard * corners }
}

nonisolated extension EnvironmentValues {
    @Entry var style = LookStyle.standard
}
