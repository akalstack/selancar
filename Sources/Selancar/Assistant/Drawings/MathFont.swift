import AppKit
import SelancarCore

/// The font for formulas that comes with macOS. Its table for mathematics has the large forms of its signs and the pieces
/// of those that grow.
nonisolated struct MathFont: FormulaPicture.Ruler {
    /// Nil on a Mac where somebody took the font away. Formulas are text there.
    static let shared = MathFont()

    private static let name = "STIXTwoMath-Regular"
    private static let words = "STIXTwoText"
    private static let units: CGFloat = 1000

    private struct Growing: Sendable {
        /// From small to large, with how long each is.
        var forms: [(sign: UInt16, length: Int)] = []
        var pieces: [(sign: UInt16, start: Int, end: Int, length: Int, repeats: Bool)] = []
    }

    private var tall: [UInt16: Growing] = [:]
    private var wide: [UInt16: Growing] = [:]
    private var leans: [UInt16: Int] = [:]
    private var tops: [UInt16: Int] = [:]
    private var overlap = 0
    /// How high a sum is at least when it stands alone.
    private var large = 0

    static func font(_ face: FormulaPicture.Face, size: CGFloat) -> CTFont {
        CTFontCreateWithName((face == .signs ? name : words) as CFString, size, nil)
    }

    // MARK: Measuring

    static func line(_ text: String, _ face: FormulaPicture.Face, size: CGFloat) -> CTLine {
        let attributes: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): font(face, size: size),
            .init(kCTForegroundColorFromContextAttributeName as String): true,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    func measure(_ text: String, _ face: FormulaPicture.Face, size: CGFloat) -> FormulaPicture.Measure {
        guard !text.isEmpty else { return .init(width: 0, ascent: 0, descent: 0) }
        let line = Self.line(text, face, size: size)
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        var ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        if ink.isNull || ink.isInfinite { ink = .zero }
        var lean = 0, top: Int?
        if face == .signs, let sign = Self.sign(of: line) {
            lean = leans[sign] ?? 0
            if text.unicodeScalars.count == 1 { top = tops[sign] }
        }
        let scale = size / Self.units
        return .init(
            width: width, ascent: ink.maxY, descent: -ink.minY, lean: CGFloat(lean) * scale, top: top.map { CGFloat($0) * scale },
            ink: ink.minX...max(ink.minX, ink.maxX))
    }

    /// The last sign of a line, when it is one of this font.
    private static func sign(of line: CTLine) -> UInt16? {
        guard let run = (CTLineGetGlyphRuns(line) as? [CTRun])?.last, CTRunGetGlyphCount(run) > 0 else { return nil }
        let attributes = CTRunGetAttributes(run) as NSDictionary
        guard let font = attributes[kCTFontAttributeName] as? NSFont, font.fontName == name else { return nil }
        var sign: UInt16 = 0
        CTRunGetGlyphs(run, CFRange(location: CTRunGetGlyphCount(run) - 1, length: 1), &sign)
        return sign
    }

    private static func sign(for text: String) -> UInt16? {
        let units = Array(text.utf16)
        var signs = [UInt16](repeating: 0, count: units.count)
        guard CTFontGetGlyphsForCharacters(font(.signs, size: units.isEmpty ? 1 : Self.units), units, &signs, units.count) else {
            return nil
        }
        return signs.first
    }

    // MARK: Growing

    func large(_ sign: String, size: CGFloat) -> FormulaPicture.Stretched? {
        guard let sign = Self.sign(for: sign), let growing = tall[sign] else { return nil }
        guard let form = growing.forms.first(where: { $0.length >= large }) ?? growing.forms.last else { return nil }
        return stretched([.init(sign: form.sign, offset: .zero)], width: nil, size: size)
    }

    func stretch(_ sign: String, to length: CGFloat, isWide: Bool, size: CGFloat) -> FormulaPicture.Stretched? {
        guard let sign = Self.sign(for: sign), let growing = (isWide ? wide : tall)[sign] else { return nil }
        let scale = size / Self.units, needed = Int((length / scale).rounded(.up))
        // An accent stays within its letter, everything else reaches around it.
        if let form = growing.forms.first(where: { $0.length >= needed }) {
            return stretched([.init(sign: form.sign, offset: .zero)], width: nil, size: size)
        }
        guard !growing.pieces.isEmpty else {
            return growing.forms.last.flatMap { stretched([.init(sign: $0.sign, offset: .zero)], width: nil, size: size) }
        }
        // As few pieces as reach that far, and all of them overlap by the same.
        let fixed = growing.pieces.filter { !$0.repeats }, repeated = growing.pieces.filter(\.repeats)
        guard !repeated.isEmpty || !fixed.isEmpty else { return nil }
        let fixedLength = fixed.reduce(0) { $0 + $1.length }, step = repeated.reduce(0) { $0 + $1.length }
        var times = repeated.isEmpty ? 0 : 1
        func longest(_ times: Int) -> Int {
            fixedLength + step * times - overlap * max(0, fixed.count + repeated.count * times - 1)
        }
        if step > overlap * repeated.count { while longest(times) < needed, times < 400 { times += 1 } }
        let all = growing.pieces.flatMap { Array(repeating: $0, count: $0.repeats ? times : 1) }
        let joints = max(1, all.count - 1)
        var most = Int.max
        for (left, right) in zip(all, all.dropFirst()) { most = min(most, left.end, right.start, left.length, right.length) }
        let share = min(max(overlap, overlap + (longest(times) - needed) / joints), max(overlap, most))
        var pieces: [FormulaPicture.Piece] = [], place = 0
        for piece in all {
            let offset = CGFloat(place) * scale
            // Pieces of a tall sign stand on their lower edge.
            pieces.append(.init(sign: piece.sign, offset: isWide ? CGPoint(x: offset, y: 0) : CGPoint(x: 0, y: offset)))
            place += piece.length - share
        }
        if !isWide {
            // Where its own line is within the piece does not matter: its ink begins at the edge.
            for index in pieces.indices { pieces[index].offset.y -= ink(pieces[index].sign, size: size).minY }
        }
        return stretched(pieces, width: isWide ? CGFloat(place + share) * scale : nil, size: size)
    }

    private func ink(_ sign: UInt16, size: CGFloat) -> CGRect {
        var sign = sign
        let box = CTFontGetBoundingRectsForGlyphs(Self.font(.signs, size: size), .horizontal, &sign, nil, 1)
        return box.isNull ? .zero : box
    }

    private func stretched(_ pieces: [FormulaPicture.Piece], width: CGFloat?, size: CGFloat) -> FormulaPicture.Stretched {
        var ink = CGRect.null, widest: CGFloat = 0
        for piece in pieces {
            var sign = piece.sign, advance = CGSize.zero
            CTFontGetAdvancesForGlyphs(Self.font(.signs, size: size), .horizontal, &sign, &advance, 1)
            ink = ink.union(self.ink(sign, size: size).offsetBy(dx: piece.offset.x, dy: piece.offset.y))
            widest = max(widest, advance.width)
        }
        if ink.isNull { ink = .zero }
        let scale = size / Self.units, only = pieces.count == 1 ? pieces[0].sign : nil
        return .init(
            pieces: pieces,
            measure: .init(
                width: width ?? widest, ascent: ink.maxY, descent: -ink.minY,
                lean: CGFloat(only.flatMap { leans[$0] } ?? 0) * scale,
                top: only.flatMap { tops[$0] }.map { CGFloat($0) * scale },
                ink: ink.minX...ink.maxX))
    }

    // MARK: Reading its table

    /// A table of numbers, two bytes each. What lies outside is 0, so a damaged font is only a poor one.
    private struct Table {
        let bytes: [UInt8]
        func number(_ place: Int) -> Int {
            place >= 0 && place + 1 < bytes.count ? Int(bytes[place]) << 8 | Int(bytes[place + 1]) : 0
        }
        func signed(_ place: Int) -> Int { Int(Int16(truncatingIfNeeded: number(place))) }

        /// The signs a list is about, in its order.
        func covered(_ place: Int) -> [UInt16] {
            let count = number(place + 2)
            if number(place) == 1 { return (0..<count).map { UInt16(number(place + 4 + $0 * 2)) } }
            var signs: [UInt16] = []
            for index in 0..<count {
                let range = place + 4 + index * 6, first = number(range), last = number(range + 2)
                if first <= last { signs += (first...last).map { UInt16($0) } }
            }
            return signs
        }

        func growing(_ place: Int) -> Growing {
            var growing = Growing()
            growing.forms = (0..<number(place + 2)).map { index in
                (UInt16(number(place + 4 + index * 4)), number(place + 6 + index * 4))
            }
            let pieces = number(place)
            guard pieces > 0 else { return growing }
            growing.pieces = (0..<number(place + pieces + 4)).map { index in
                let piece = place + pieces + 6 + index * 10
                return (
                    UInt16(number(piece)), number(piece + 2), number(piece + 4), number(piece + 6), number(piece + 8) & 1 == 1
                )
            }
            return growing
        }
    }

    private init?() {
        let font = Self.font(.signs, size: Self.units)
        guard CTFontCopyPostScriptName(font) as String == Self.name,
            let data = CTFontCopyTable(font, CTFontTableTag(kCTFontTableMATH), []) as Data?
        else { return nil }
        let table = Table(bytes: Array(data))
        large = table.number(table.number(4) + 6)
        let signs = table.number(6), values = [table.number(signs), table.number(signs + 2)]
        for (index, offset) in values.enumerated() where offset > 0 {
            let list = signs + offset
            for (place, sign) in table.covered(list + table.number(list)).enumerated() {
                let value = table.signed(list + 4 + place * 4)
                if index == 0 { leans[sign] = value } else { tops[sign] = value }
            }
        }
        let variants = table.number(8)
        overlap = table.number(variants)
        let tallCount = table.number(variants + 6), wideCount = table.number(variants + 8)
        for (place, sign) in table.covered(variants + table.number(variants + 2)).prefix(tallCount).enumerated() {
            tall[sign] = table.growing(variants + table.number(variants + 10 + place * 2))
        }
        for (place, sign) in table.covered(variants + table.number(variants + 4)).prefix(wideCount).enumerated() {
            wide[sign] = table.growing(variants + table.number(variants + 10 + (tallCount + place) * 2))
        }
    }
}

extension FormulaPicture {
    /// Draws it with its line at a point, in the color of the context. Up is up in it.
    nonisolated func draw(in context: CGContext, at origin: CGPoint) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: origin.x, y: origin.y)
        context.textMatrix = .identity
        for mark in marks {
            switch mark {
            case .text(let text, let face, let size, let at):
                context.textPosition = at
                CTLineDraw(MathFont.line(text, face, size: size), context)
            case .pieces(let pieces, let size, let at):
                context.textPosition = .zero
                CTFontDrawGlyphs(
                    MathFont.font(.signs, size: size), pieces.map(\.sign),
                    pieces.map { CGPoint(x: at.x + $0.offset.x, y: at.y + $0.offset.y) }, pieces.count, context)
            case .bar(let rect): context.fill(rect)
            case .frame(let rect): context.stroke(rect.insetBy(dx: 0.5, dy: 0.5), width: 1)
            case .strike(let rect):
                context.setLineWidth(1)
                context.strokeLineSegments(between: [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY)])
            }
        }
    }
}
