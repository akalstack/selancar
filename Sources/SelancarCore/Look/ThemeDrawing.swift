import CoreGraphics
import Foundation

/// A drawing of shapes and colors, read from a small part of SVG. Only what stands in here is understood: shapes, groups,
/// two kinds of gradients, colors and a few numbers. Everything else, such as scripts, styles, links, pictures, text and
/// filters, is left out with all that is in it. So a drawing can neither run nor load anything, whoever wrote it.
public struct ThemeDrawing: Sendable, Equatable {
    public enum Problem: Error, Equatable {
        case tooLarge, notADrawing
        /// Definitions of a document type can grow without end, or name files.
        case notAllowed
    }

    public static let mostBytes = 400_000, mostShapes = 6_000, mostSteps = 120_000, mostDepth = 24

    public struct Stop: Equatable, Sendable {
        var at: Double
        var color: Shade
    }

    public struct Gradient: Equatable, Sendable {
        var isRound = false
        /// From and to, or the middle in `from` and the radius in `radius`.
        var from = CGPoint.zero, to = CGPoint(x: 1, y: 0), radius = 0.5
        /// In parts of the shape, and not in the numbers of the drawing.
        var isRelative = true
        var turn = CGAffineTransform.identity
        var stops: [Stop] = []
    }

    public enum Paint: Equatable, Sendable {
        case none
        case color(Shade)
        case gradient(Gradient)
    }

    /// The path is a copy that nobody changes any more.
    struct Shape: Equatable, @unchecked Sendable {
        var path: CGPath
        var fill: Paint, stroke: Paint
        var width: Double
        var isEvenOdd: Bool
        var cap: CGLineCap, join: CGLineJoin
        /// Where the shape stands, for a gradient in its own numbers.
        var place: CGAffineTransform
        var opacity: Double
    }

    /// What of the drawing is seen.
    public let box: CGRect
    var shapes: [Shape]

    public init(_ text: String) throws(Problem) {
        guard text.utf8.count <= Self.mostBytes else { throw .tooLarge }
        guard let clean = Self.withoutRemarks(text) else { throw .notAllowed }
        let reader = DrawingReader()
        let parser = XMLParser(data: Data(clean.utf8))
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        parser.delegate = reader
        let isWhole = parser.parse()
        if let problem = reader.problem { throw problem }
        guard isWhole, let box = reader.box, !reader.shapes.isEmpty else { throw .notADrawing }
        self.box = box
        shapes = reader.shapes
    }

    /// Nil when there is more than a remark behind "<!".
    private static func withoutRemarks(_ text: String) -> String? {
        var clean = "", rest = text[...]
        while let start = rest.range(of: "<!") {
            guard rest[start.lowerBound...].hasPrefix("<!--"), let end = rest[start.upperBound...].range(of: "-->") else {
                return nil
            }
            clean += rest[..<start.lowerBound]
            rest = rest[end.upperBound...]
        }
        return clean + rest
    }

    // MARK: ThemeDrawing it

    /// - Parameter fills: Like a picture that is cut to its frame. Otherwise all of it is seen.
    public func picture(width: Int, height: Int, fills: Bool = true, isClear: Bool = false) -> CGImage? {
        guard width > 0, height > 0, width <= 8192, height <= 8192,
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: (isClear ? CGImageAlphaInfo.premultipliedFirst : .noneSkipFirst).rawValue
                    | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        if !isClear {
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        context.translateBy(x: 0, y: Double(height))
        context.scaleBy(x: 1, y: -1)
        draw(in: context, CGRect(x: 0, y: 0, width: width, height: height), fills: fills)
        return context.makeImage()
    }

    public func draw(in context: CGContext, _ frame: CGRect, fills: Bool = true) {
        let across = frame.width / box.width, down = frame.height / box.height
        let scale = fills ? max(across, down) : min(across, down)
        context.saveGState()
        context.clip(to: frame)
        context.translateBy(x: frame.midX - box.midX * scale, y: frame.midY - box.midY * scale)
        context.scaleBy(x: scale, y: scale)
        for shape in shapes {
            let rule: CGPathFillRule = shape.isEvenOdd ? .evenOdd : .winding
            paint(shape.fill, shape, shape.path, rule, in: context)
            guard shape.stroke != .none, shape.width > 0 else { continue }
            let line = shape.path.copy(
                strokingWithWidth: shape.width * shape.place.size, lineCap: shape.cap, lineJoin: shape.join, miterLimit: 4)
            paint(shape.stroke, shape, line, .winding, in: context)
        }
        context.restoreGState()
    }

    private func paint(_ paint: Paint, _ shape: Shape, _ path: CGPath, _ rule: CGPathFillRule, in context: CGContext) {
        switch paint {
        case .none: return
        case .color(let color):
            context.addPath(path)
            context.setFillColor(color.opacity(shape.opacity).cg)
            context.fillPath(using: rule)
        case .gradient(let gradient):
            guard
                let colors = CGGradient(
                    colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                    colors: gradient.stops.map { $0.color.opacity(shape.opacity).cg } as CFArray,
                    locations: gradient.stops.map { CGFloat($0.at) })
            else { return }
            context.saveGState()
            context.addPath(path)
            context.clip(using: rule)
            if gradient.isRelative {
                let box = shape.path.boundingBoxOfPath
                context.concatenate(CGAffineTransform(a: box.width, b: 0, c: 0, d: box.height, tx: box.minX, ty: box.minY))
            } else {
                context.concatenate(shape.place)
            }
            context.concatenate(gradient.turn)
            let whole: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            if gradient.isRound {
                context.drawRadialGradient(
                    colors, startCenter: gradient.from, startRadius: 0, endCenter: gradient.from, endRadius: gradient.radius,
                    options: whole)
            } else {
                context.drawLinearGradient(colors, start: gradient.from, end: gradient.to, options: whole)
            }
            context.restoreGState()
        }
    }
}

extension Shade {
    fileprivate var cg: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
}

extension CGAffineTransform {
    /// How much larger it makes things, all sides together.
    fileprivate var size: Double { abs(a * d - b * c).squareRoot() }
}

// MARK: Reading

private final class DrawingReader: NSObject, XMLParserDelegate {
    private struct Style {
        var fill = Source.color(.black), stroke = Source.none
        var width = 1.0, opacity = 1.0, fillOpacity = 1.0, strokeOpacity = 1.0
        var isEvenOdd = false
        var cap = CGLineCap.butt, join = CGLineJoin.miter
        var color = Shade.black
        var place = CGAffineTransform.identity
        /// Inside of definitions, which are not drawn themselves.
        var isHidden = false
    }

    private enum Source {
        case none
        case color(Shade)
        /// A gradient by its name. It can stand after the shape.
        case named(String)
    }

    private struct Waiting {
        var shape: ThemeDrawing.Shape
        let fill, stroke: Source
        let fillOpacity, strokeOpacity: Double
    }

    private var waiting: [Waiting] = []
    private var styles = [Style()]
    private var gradients: [String: ThemeDrawing.Gradient] = [:]
    /// Gradients that take their stops from another one.
    private var borrowed: [String: String] = [:]
    private var open: String?
    /// Inside of something that is not understood.
    private var skipped = 0
    private var steps = 0
    private(set) var box: CGRect?
    private(set) var problem: ThemeDrawing.Problem?
    private(set) var shapes: [ThemeDrawing.Shape] = []

    private func stop(_ parser: XMLParser, _ problem: ThemeDrawing.Problem) {
        if self.problem == nil { self.problem = problem }
        parser.abortParsing()
    }

    func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
        attributes given: [String: String]
    ) {
        if skipped > 0 { return skipped += 1 }
        guard styles.count < ThemeDrawing.mostDepth else { return stop(parser, .tooLarge) }
        let values = Self.values(given)
        if box == nil {
            guard name == "svg", let box = Self.box(values) else { return stop(parser, .notADrawing) }
            self.box = box
            styles.append(style(values))
            return
        }
        switch name {
        case "g", "svg":
            styles.append(style(values))
        case "defs":
            var style = style(values)
            style.isHidden = true
            styles.append(style)
        case "linearGradient", "radialGradient":
            begin(name, values)
            styles.append(styles[styles.count - 1])
        case "stop":
            addStop(values)
            styles.append(styles[styles.count - 1])
        case "path", "rect", "circle", "ellipse", "line", "polyline", "polygon":
            let style = style(values)
            if !style.isHidden, let path = path(name, values), !path.isEmpty {
                guard waiting.count < ThemeDrawing.mostShapes, steps <= ThemeDrawing.mostSteps else {
                    return stop(parser, .tooLarge)
                }
                add(path, style)
            }
            styles.append(style)
        default: skipped = 1
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if skipped > 0 { return skipped -= 1 }
        if name == "linearGradient" || name == "radialGradient" { open = nil }
        if styles.count > 1 { styles.removeLast() }
    }

    func parserDidEndDocument(_ parser: XMLParser) {
        for (name, other) in borrowed where gradients[name]?.stops.isEmpty == true {
            let stops = gradients[other]?.stops ?? []
            gradients[name]?.stops = stops
        }
        shapes = waiting.compactMap { one in
            var shape = one.shape
            shape.fill = paint(one.fill, one.fillOpacity)
            shape.stroke = paint(one.stroke, one.strokeOpacity)
            return shape.fill == .none && shape.stroke == .none ? nil : shape
        }
    }

    private func paint(_ source: Source, _ opacity: Double) -> ThemeDrawing.Paint {
        switch source {
        case .none: return .none
        case .color(let color): return .color(color.opacity(opacity))
        case .named(let name):
            guard var gradient = gradients[name], let first = gradient.stops.first else { return .none }
            gradient.stops = gradient.stops.map { ThemeDrawing.Stop(at: $0.at, color: $0.color.opacity(opacity)) }
            if gradient.stops.count == 1 { return .color(first.color.opacity(opacity)) }
            return .gradient(gradient)
        }
    }

    // MARK: Attributes

    /// What stands in `style` counts more, as in a browser.
    private static func values(_ given: [String: String]) -> [String: String] {
        guard let style = given["style"] else { return given }
        var values = given
        for part in style.split(separator: ";") {
            let pair = part.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if pair.count == 2 { values[pair[0]] = pair[1] }
        }
        return values
    }

    private static func box(_ values: [String: String]) -> CGRect? {
        var numbers = NumberScanner(values["viewBox"] ?? "").all(4)
        if numbers.count != 4 {
            guard let width = number(values["width"]), let height = number(values["height"]) else { return nil }
            numbers = [0, 0, width, height]
        }
        let box = CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
        return numbers[2] > 0 && numbers[3] > 0 && numbers.allSatisfy { abs($0) < 1e6 } ? box : nil
    }

    private static func number(_ text: String?) -> Double? {
        guard let text else { return nil }
        var scanner = NumberScanner(text)
        guard let number = scanner.next(), abs(number) < 1e6 else { return nil }
        return scanner.isAtPercent ? number / 100 : number
    }

    private static func share(_ text: String?) -> Double? { number(text).map { min(max($0, 0), 1) } }

    private func style(_ values: [String: String]) -> Style {
        var style = styles[styles.count - 1]
        if let color = values["color"].flatMap({ Self.color($0, style.color) }) { style.color = color }
        if let fill = values["fill"] { style.fill = source(fill, style.color) ?? style.fill }
        if let stroke = values["stroke"] { style.stroke = source(stroke, style.color) ?? style.stroke }
        if let width = Self.number(values["stroke-width"]) { style.width = max(0, width) }
        // It counts for all that is inside, so it is laid over what was there.
        if let opacity = Self.share(values["opacity"]) { style.opacity *= opacity }
        if let opacity = Self.share(values["fill-opacity"]) { style.fillOpacity = opacity }
        if let opacity = Self.share(values["stroke-opacity"]) { style.strokeOpacity = opacity }
        if let rule = values["fill-rule"] { style.isEvenOdd = rule == "evenodd" }
        if let cap = values["stroke-linecap"] { style.cap = cap == "round" ? .round : cap == "square" ? .square : .butt }
        if let join = values["stroke-linejoin"] { style.join = join == "round" ? .round : join == "bevel" ? .bevel : .miter }
        if values["display"] == "none" || values["visibility"] == "hidden" { style.isHidden = true }
        if let transform = values["transform"] { style.place = Self.transform(transform).concatenating(style.place) }
        return style
    }

    private func source(_ text: String, _ current: Shade) -> Source? {
        let text = text.trimmingCharacters(in: .whitespaces)
        if text == "none" || text == "transparent" { return Source.none }
        if text.hasPrefix("url(") {
            // Only a name in this drawing. An address stays a color that is not there.
            let name = text.dropFirst(4).prefix { $0 != ")" }.trimmingCharacters(in: CharacterSet(charactersIn: "'\" "))
            return name.hasPrefix("#") ? .named(String(name.dropFirst())) : Source.none
        }
        return Self.color(text, current).map(Source.color)
    }

    private static func color(_ text: String, _ current: Shade) -> Shade? {
        let text = text.trimmingCharacters(in: .whitespaces).lowercased()
        if text == "currentcolor" { return current }
        if text.hasPrefix("#") {
            let digits = Array(text.dropFirst())
            guard digits.allSatisfy(\.isHexDigit) else { return nil }
            func value(_ from: Int, _ count: Int) -> Double {
                let part = String(digits[from..<from + count])
                return Double(UInt32(count == 1 ? part + part : part, radix: 16) ?? 0) / 255
            }
            switch digits.count {
            case 3, 4:
                return Shade(red: value(0, 1), green: value(1, 1), blue: value(2, 1), alpha: digits.count == 4 ? value(3, 1) : 1)
            case 6, 8:
                return Shade(red: value(0, 2), green: value(2, 2), blue: value(4, 2), alpha: digits.count == 8 ? value(6, 2) : 1)
            default: return nil
            }
        }
        if let start = text.firstIndex(of: "("), ["rgb", "rgba", "hsl", "hsla"].contains(String(text[..<start])) {
            var scanner = NumberScanner(String(text[text.index(after: start)...]))
            var parts: [(value: Double, isPercent: Bool)] = []
            while parts.count < 4, let next = scanner.next() { parts.append((next, scanner.takePercent())) }
            guard parts.count >= 3 else { return nil }
            let alpha = parts.count == 4 ? min(max(parts[3].value / (parts[3].isPercent ? 100 : 1), 0), 1) : 1
            if text.hasPrefix("rgb") {
                let part = parts.map { min(max($0.value / ($0.isPercent ? 100 : 255), 0), 1) }
                return Shade(red: part[0], green: part[1], blue: part[2], alpha: alpha)
            }
            return hsl(parts[0].value, min(max(parts[1].value / 100, 0), 1), min(max(parts[2].value / 100, 0), 1), alpha)
        }
        return names[text].map { Shade($0) }
    }

    private static func hsl(_ hue: Double, _ strength: Double, _ light: Double, _ alpha: Double) -> Shade? {
        guard hue.isFinite else { return nil }
        let wide = strength * min(light, 1 - light)
        func part(_ step: Double) -> Double {
            let at = (step + hue / 30).truncatingRemainder(dividingBy: 12), k = at < 0 ? at + 12 : at
            return light - wide * max(-1, min(k - 3, 9 - k, 1))
        }
        return Shade(red: part(0), green: part(8), blue: part(4), alpha: alpha)
    }

    private static let names: [String: UInt32] = [
        "black": 0, "white": 0xFFFFFF, "red": 0xFF0000, "green": 0x008000, "blue": 0x0000FF, "yellow": 0xFFFF00,
        "orange": 0xFFA500,
        "purple": 0x800080, "pink": 0xFFC0CB, "brown": 0xA52A2A, "gray": 0x808080, "grey": 0x808080, "navy": 0x000080,
        "teal": 0x008080, "gold": 0xFFD700, "silver": 0xC0C0C0, "cyan": 0x00FFFF, "aqua": 0x00FFFF, "magenta": 0xFF00FF,
        "lime": 0x00FF00, "maroon": 0x800000, "olive": 0x808000, "indigo": 0x4B0082, "violet": 0xEE82EE, "coral": 0xFF7F50,
        "salmon": 0xFA8072, "beige": 0xF5F5DC, "ivory": 0xFFFFF0, "khaki": 0xF0E68C, "lavender": 0xE6E6FA, "tomato": 0xFF6347,
        "skyblue": 0x87CEEB, "lightblue": 0xADD8E6, "darkblue": 0x00008B, "crimson": 0xDC143C, "turquoise": 0x40E0D0,
    ]

    static func transform(_ text: String) -> CGAffineTransform {
        var all = CGAffineTransform.identity
        for part in text.split(separator: ")").prefix(16) {
            guard let start = part.firstIndex(of: "(") else { continue }
            let name = part[..<start].trimmingCharacters(in: CharacterSet(charactersIn: " ,\n\t"))
            let n = NumberScanner(String(part[part.index(after: start)...])).all(6)
            let next: CGAffineTransform? =
                switch (name, n.count) {
                case ("translate", 1...): CGAffineTransform(translationX: n[0], y: n.count > 1 ? n[1] : 0)
                case ("scale", 1...): CGAffineTransform(scaleX: n[0], y: n.count > 1 ? n[1] : n[0])
                case ("rotate", 3...):
                    CGAffineTransform(translationX: n[1], y: n[2]).rotated(by: n[0] * .pi / 180).translatedBy(x: -n[1], y: -n[2])
                case ("rotate", 1...): CGAffineTransform(rotationAngle: n[0] * .pi / 180)
                case ("skewX", 1...): CGAffineTransform(a: 1, b: 0, c: tan(n[0] * .pi / 180), d: 1, tx: 0, ty: 0)
                case ("skewY", 1...): CGAffineTransform(a: 1, b: tan(n[0] * .pi / 180), c: 0, d: 1, tx: 0, ty: 0)
                case ("matrix", 6): CGAffineTransform(a: n[0], b: n[1], c: n[2], d: n[3], tx: n[4], ty: n[5])
                default: nil
                }
            if let next { all = next.concatenating(all) }
        }
        return [all.a, all.b, all.c, all.d, all.tx, all.ty].allSatisfy { $0.isFinite && abs($0) < 1e6 } ? all : .identity
    }

    // MARK: Gradients

    private func begin(_ name: String, _ values: [String: String]) {
        guard let id = values["id"], gradients.count < 200 else { return }
        var gradient = ThemeDrawing.Gradient()
        let number = Self.number
        gradient.isRound = name == "radialGradient"
        if gradient.isRound {
            gradient.from = CGPoint(x: number(values["cx"]) ?? 0.5, y: number(values["cy"]) ?? 0.5)
            gradient.radius = max(0.0001, number(values["r"]) ?? 0.5)
        } else {
            gradient.from = CGPoint(x: number(values["x1"]) ?? 0, y: number(values["y1"]) ?? 0)
            gradient.to = CGPoint(x: number(values["x2"]) ?? 1, y: number(values["y2"]) ?? 0)
        }
        gradient.isRelative = values["gradientUnits"] != "userSpaceOnUse"
        if let turn = values["gradientTransform"] { gradient.turn = Self.transform(turn) }
        gradients[id] = gradient
        if let other = values["href"] ?? values["xlink:href"], other.hasPrefix("#") { borrowed[id] = String(other.dropFirst()) }
        open = id
    }

    private func addStop(_ values: [String: String]) {
        guard let open, let count = gradients[open]?.stops.count, count < 32 else { return }
        let color = Self.color(values["stop-color"] ?? "black", styles[styles.count - 1].color) ?? .black
        let before = gradients[open]?.stops.last?.at ?? 0
        gradients[open]?.stops.append(
            ThemeDrawing.Stop(
                at: max(before, Self.share(values["offset"]) ?? 0), color: color.opacity(Self.share(values["stop-opacity"]) ?? 1))
        )
    }

    // MARK: Shapes

    private func add(_ path: CGPath, _ style: Style) {
        var place = style.place
        guard let placed = path.copy(using: &place) else { return }
        let box = placed.boundingBoxOfPath
        guard [box.minX, box.minY, box.maxX, box.maxY].allSatisfy({ $0.isFinite && abs($0) < 1e7 }) else { return }
        waiting.append(
            Waiting(
                shape: ThemeDrawing.Shape(
                    path: placed, fill: .none, stroke: .none, width: style.width, isEvenOdd: style.isEvenOdd, cap: style.cap,
                    join: style.join, place: style.place, opacity: style.opacity),
                fill: style.fill, stroke: style.stroke, fillOpacity: style.fillOpacity, strokeOpacity: style.strokeOpacity))
    }

    private func path(_ name: String, _ values: [String: String]) -> CGPath? {
        func value(_ key: String) -> Double { Self.number(values[key]) ?? 0 }
        steps += 1
        switch name {
        case "path":
            var reader = PathReader(values["d"] ?? "", most: ThemeDrawing.mostSteps - steps + 1)
            let path = reader.read()
            steps += reader.steps
            return path
        case "rect":
            let rect = CGRect(x: value("x"), y: value("y"), width: value("width"), height: value("height"))
            guard rect.width > 0, rect.height > 0 else { return nil }
            let rx = Self.number(values["rx"]) ?? Self.number(values["ry"]) ?? 0, ry = Self.number(values["ry"]) ?? rx
            return CGPath(
                roundedRect: rect, cornerWidth: min(max(rx, 0), rect.width / 2), cornerHeight: min(max(ry, 0), rect.height / 2),
                transform: nil)
        case "circle":
            let r = value("r")
            return r > 0
                ? CGPath(ellipseIn: CGRect(x: value("cx") - r, y: value("cy") - r, width: r * 2, height: r * 2), transform: nil)
                : nil
        case "ellipse":
            let (x, y) = (value("rx"), value("ry"))
            guard x > 0, y > 0 else { return nil }
            return CGPath(ellipseIn: CGRect(x: value("cx") - x, y: value("cy") - y, width: x * 2, height: y * 2), transform: nil)
        case "line":
            let path = CGMutablePath()
            path.move(to: CGPoint(x: value("x1"), y: value("y1")))
            path.addLine(to: CGPoint(x: value("x2"), y: value("y2")))
            return path
        default:
            let numbers = NumberScanner(values["points"] ?? "").all(20_000)
            steps += numbers.count / 2
            guard numbers.count >= 4 else { return nil }
            let path = CGMutablePath()
            path.addLines(between: (0..<numbers.count / 2).map { CGPoint(x: numbers[$0 * 2], y: numbers[$0 * 2 + 1]) })
            if name == "polygon" { path.closeSubpath() }
            return path
        }
    }
}

/// Numbers as SVG writes them: "1.5-2,.5e1 3".
struct NumberScanner {
    private let text: [UInt8]
    private(set) var at = 0

    init(_ text: String) { self.text = Array(text.utf8) }

    private func byte(_ index: Int) -> UInt8 { index < text.count ? text[index] : 0 }
    var isAtEnd: Bool { at >= text.count }
    var isAtPercent: Bool { byte(at) == UInt8(ascii: "%") }

    mutating func takePercent() -> Bool {
        defer { if isAtPercent { at += 1 } }
        return isAtPercent
    }

    mutating func skipSpace() {
        while at < text.count, [0x20, 0x09, 0x0A, 0x0D, 0x2C, 0x2F].contains(text[at]) { at += 1 }
    }

    /// The letter of a step in a path, when there is one.
    mutating func letter() -> Character? {
        skipSpace()
        let next = byte(at)
        guard (0x41...0x5A).contains(next) || (0x61...0x7A).contains(next) else { return nil }
        at += 1
        return Character(UnicodeScalar(next))
    }

    /// A 0 or a 1 of an arc, which may stand without a space behind it.
    mutating func flag() -> Bool? {
        skipSpace()
        guard byte(at) == 0x30 || byte(at) == 0x31 else { return nil }
        defer { at += 1 }
        return byte(at) == 0x31
    }

    mutating func next() -> Double? {
        skipSpace()
        let start = at
        var end = at
        func isDigit(_ index: Int) -> Bool { (0x30...0x39).contains(byte(index)) }
        if byte(end) == 0x2B || byte(end) == 0x2D { end += 1 }
        let digits = end
        while isDigit(end) { end += 1 }
        var count = end - digits
        if byte(end) == 0x2E {
            end += 1
            let after = end
            while isDigit(end) { end += 1 }
            count += end - after
        }
        guard count > 0 else { return nil }
        if byte(end) | 0x20 == 0x65 {
            var power = end + 1
            if byte(power) == 0x2B || byte(power) == 0x2D { power += 1 }
            if isDigit(power) {
                while isDigit(power) { power += 1 }
                end = power
            }
        }
        guard let number = Double(String(decoding: text[start..<end], as: UTF8.self)), number.isFinite else { return nil }
        at = end
        return number
    }

    func all(_ most: Int) -> [Double] {
        var copy = self, numbers: [Double] = []
        while numbers.count < most, let next = copy.next() { numbers.append(next) }
        return numbers
    }
}

/// The steps of a path. It ends at the first thing that is wrong and keeps what came before, as browsers do.
private struct PathReader {
    private var scanner: NumberScanner
    private let path = CGMutablePath()
    private let most: Int
    private(set) var steps = 0
    private var now = CGPoint.zero, start = CGPoint.zero
    /// The last handle, for the smooth steps.
    private var cubic: CGPoint?, quad: CGPoint?

    init(_ text: String, most: Int) { (scanner, self.most) = (NumberScanner(text), most) }

    mutating func read() -> CGPath {
        var step: Character?
        while !scanner.isAtEnd, steps < most {
            if let letter = scanner.letter() {
                guard step != nil || letter == "M" || letter == "m" else { break }
                step = letter
            } else if step == nil || step == "Z" || step == "z" {
                break
            }
            guard let current = step, take(current) else { break }
            steps += 1
            // More numbers after a start are lines.
            if current == "M" { step = "L" } else if current == "m" { step = "l" }
        }
        return path
    }

    private mutating func point(_ isRelative: Bool) -> CGPoint? {
        guard let x = scanner.next(), let y = scanner.next(), abs(x) < 1e6, abs(y) < 1e6 else { return nil }
        return isRelative ? CGPoint(x: now.x + x, y: now.y + y) : CGPoint(x: x, y: y)
    }

    private static func mirrored(_ handle: CGPoint?, at point: CGPoint) -> CGPoint {
        handle.map { CGPoint(x: 2 * point.x - $0.x, y: 2 * point.y - $0.y) } ?? point
    }

    private mutating func take(_ letter: Character) -> Bool {
        let isRelative = letter.isLowercase
        let (lastCubic, lastQuad) = (cubic, quad)
        (cubic, quad) = (nil, nil)
        if path.isEmpty, letter != "M", letter != "m" { return false }
        switch letter.uppercased() {
        case "M":
            guard let to = point(isRelative) else { return false }
            path.move(to: to)
            (now, start) = (to, to)
        case "L":
            guard let to = point(isRelative) else { return false }
            line(to)
        case "H":
            guard let x = scanner.next(), abs(x) < 1e6 else { return false }
            line(CGPoint(x: isRelative ? now.x + x : x, y: now.y))
        case "V":
            guard let y = scanner.next(), abs(y) < 1e6 else { return false }
            line(CGPoint(x: now.x, y: isRelative ? now.y + y : y))
        case "C", "S":
            let first = letter.uppercased() == "S" ? Self.mirrored(lastCubic, at: now) : point(isRelative)
            guard let first, let second = point(isRelative), let to = point(isRelative) else { return false }
            path.addCurve(to: to, control1: first, control2: second)
            (now, cubic) = (to, second)
        case "Q", "T":
            let handle = letter.uppercased() == "T" ? Self.mirrored(lastQuad, at: now) : point(isRelative)
            guard let handle, let to = point(isRelative) else { return false }
            path.addQuadCurve(to: to, control: handle)
            (now, quad) = (to, handle)
        case "A":
            guard let rx = scanner.next(), let ry = scanner.next(), let turn = scanner.next(), let isLarge = scanner.flag(),
                let isForward = scanner.flag(), let to = point(isRelative)
            else { return false }
            arc(to, abs(rx), abs(ry), turn * .pi / 180, isLarge, isForward)
        case "Z":
            path.closeSubpath()
            now = start
        default: return false
        }
        return true
    }

    private mutating func line(_ to: CGPoint) {
        path.addLine(to: to)
        now = to
    }

    /// From the two ends to the middle, as the standard describes it.
    private mutating func arc(_ to: CGPoint, _ rx: Double, _ ry: Double, _ turn: Double, _ isLarge: Bool, _ isForward: Bool) {
        guard rx > 1e-6, ry > 1e-6, rx < 1e6, ry < 1e6, now != to, turn.isFinite else { return line(to) }
        let (cosine, sine) = (cos(turn), sin(turn))
        let dx = (now.x - to.x) / 2, dy = (now.y - to.y) / 2
        let x = cosine * dx + sine * dy, y = -sine * dx + cosine * dy
        let grow = max(1, ((x * x) / (rx * rx) + (y * y) / (ry * ry)).squareRoot())
        let (a, b) = (rx * grow, ry * grow)
        let below = a * a * y * y + b * b * x * x
        let part = below == 0 ? 0 : max(0, (a * a * b * b - below) / below).squareRoot() * (isLarge == isForward ? -1 : 1)
        let cx = part * a * y / b, cy = -part * b * x / a
        let from = atan2((y - cy) / b, (x - cx) / a)
        var way = atan2((-y - cy) / b, (-x - cx) / a) - from
        if isForward, way < 0 { way += 2 * .pi } else if !isForward, way > 0 { way -= 2 * .pi }
        let middle = CGPoint(x: cosine * cx - sine * cy + (now.x + to.x) / 2, y: sine * cx + cosine * cy + (now.y + to.y) / 2)
        let place = CGAffineTransform(a: a * cosine, b: a * sine, c: -b * sine, d: b * cosine, tx: middle.x, ty: middle.y)
        path.addRelativeArc(center: .zero, radius: 1, startAngle: from, delta: way, transform: place)
        now = to
    }
}
