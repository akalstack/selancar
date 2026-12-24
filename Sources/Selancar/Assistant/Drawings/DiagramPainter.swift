import AppKit
import SelancarCore
import SwiftUI

/// Gives a diagram the look of Selancar: soft boxes, thin lines and one color for what matters. On the screen, as a picture,
/// a PDF and an SVG it is the same drawing.
struct DiagramPainter {
    let picture: DiagramPicture
    /// What it lies on.
    var paper = Theme.surface
    /// The theme of the profile.
    var colors = LiveColors.standard

    // MARK: Words

    nonisolated static func font(_ words: DiagramPicture.Words) -> NSFont {
        switch words {
        case .title: .systemFont(ofSize: 15, weight: .semibold)
        case .node: .systemFont(ofSize: 13, weight: .medium)
        case .row: .systemFont(ofSize: 12.5)
        case .small, .note: .systemFont(ofSize: 12)
        case .group: .systemFont(ofSize: 11.5, weight: .semibold)
        }
    }

    /// Measures words, and remembers them: the same ones are asked for again and again while lines are wrapped.
    nonisolated static func ruler() -> DiagramPicture.Ruler {
        let known = Known()
        return { text, words in known.size(of: text, words) }
    }

    private nonisolated final class Known: @unchecked Sendable {
        private let lock = NSLock()
        private var sizes: [DiagramPicture.Words: [String: CGSize]] = [:]

        func size(of text: String, _ words: DiagramPicture.Words) -> CGSize {
            if let size = lock.withLock({ sizes[words]?[text] }) { return size }
            let size = NSAttributedString(string: text, attributes: [.font: DiagramPainter.font(words)]).size()
            lock.withLock { sizes[words, default: [:]][text] = size }
            return size
        }
    }

    // MARK: Colors

    static func color(_ tint: DiagramTint) -> ThemeColor {
        switch tint {
        case .accent: Theme.accent
        case .blue: Theme.group(.blue)
        case .teal: Theme.group(.teal)
        case .green: Theme.group(.green)
        case .yellow: Theme.group(.yellow)
        case .orange: Theme.group(.orange)
        case .red: Theme.warning
        case .pink: Theme.group(.pink)
        case .purple: Theme.group(.purple)
        case .grey: Theme.group(.grey)
        }
    }

    static let line = Theme.quiet
    static let box = Theme.bubble
    static let edge = Theme.accent.opacity(0.28)
    /// How much of its color a box has. More would make its words hard to read.
    static let tinted = 0.15

    private func ink(_ ink: DiagramPicture.Ink) -> ThemeColor {
        switch ink {
        case .plain: Theme.ink
        case .quiet: Theme.quiet
        case .accent: Theme.accent
        }
    }

    // MARK: Drawing

    /// Draws into a context whose y goes down, with the size of the picture. Colors are those of the current appearance.
    func draw(in context: CGContext) {
        for box in picture.boxes where box.shape == .group { draw(box, in: context) }
        for stroke in picture.strokes { draw(stroke, in: context) }
        for box in picture.boxes where box.shape != .group { draw(box, in: context) }
        for text in picture.texts { draw(text, in: context) }
    }

    private func fill(_ path: CGPath, _ color: ThemeColor, _ context: CGContext) {
        context.addPath(path)
        context.setFillColor(color.ns(colors).cgColor)
        context.fillPath()
    }

    private func outline(_ path: CGPath, _ color: ThemeColor, _ width: CGFloat, dash: [CGFloat] = [], _ context: CGContext) {
        context.addPath(path)
        context.setStrokeColor(color.ns(colors).cgColor)
        context.setLineWidth(width)
        context.setLineDash(phase: 0, lengths: dash)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.strokePath()
    }

    private func draw(_ box: DiagramPicture.Box, in context: CGContext) {
        let path = Self.path(box)
        let color = box.tint.map(Self.color)
        switch box.shape {
        case .group:
            fill(path, Theme.field.opacity(0.7), context)
            outline(path, Theme.hairline, 1, context)
            for rule in box.rules { drawRule(rule, box, dash: [4, 4], context) }
        case .begin: fill(path, color ?? Theme.accent, context)
        case .end:
            fill(path, paper, context)
            outline(path, color ?? Theme.accent, 1.5, context)
            fill(CGPath(ellipseIn: box.frame.insetBy(dx: 4, dy: 4), transform: nil), color ?? Theme.accent, context)
        case .bar: fill(path, Theme.ink, context)
        case .dot:
            fill(path, paper, context)
            fill(path, color ?? Theme.accent, context)
        case .active: fill(path, Theme.accent.opacity(0.3), context)
        case .note:
            fill(path, paper, context)
            fill(path, Theme.field, context)
            outline(path, Theme.quiet.opacity(0.6), 1, dash: [3, 3], context)
        case .box, .round, .decision, .store:
            // Nothing below it shines through, also where a line ends.
            fill(path, paper, context)
            if let color { fill(path, color.opacity(Self.tinted), context) } else { fill(path, Self.box, context) }
            outline(path, color ?? Self.edge, color == nil ? 1 : 1.5, context)
            if box.shape == .store { outline(Self.lid(box.frame), color ?? Self.edge, 1, context) }
            for rule in box.rules { drawRule(rule, box, dash: [], context) }
        }
    }

    private func drawRule(_ y: CGFloat, _ box: DiagramPicture.Box, dash: [CGFloat], _ context: CGContext) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: box.frame.minX, y: y))
        path.addLine(to: CGPoint(x: box.frame.maxX, y: y))
        outline(path, Self.edge, 1, dash: dash, context)
    }

    static func path(_ box: DiagramPicture.Box) -> CGPath {
        let frame = box.frame
        func rounded(_ radius: CGFloat) -> CGPath {
            let radius = min(radius, frame.width / 2, frame.height / 2)
            return CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
        switch box.shape {
        case .box, .note: return rounded(8)
        case .group: return rounded(12)
        case .round: return rounded(min(18, frame.height / 2))
        case .bar, .active: return rounded(3)
        case .begin, .end, .dot: return CGPath(ellipseIn: frame, transform: nil)
        case .decision:
            // A point at both sides, so the words have all of the middle.
            let side = min(frame.height * 0.35, frame.width / 2)
            let corners = [
                CGPoint(x: frame.minX + side, y: frame.minY), CGPoint(x: frame.maxX - side, y: frame.minY),
                CGPoint(x: frame.maxX, y: frame.midY), CGPoint(x: frame.maxX - side, y: frame.maxY),
                CGPoint(x: frame.minX + side, y: frame.maxY), CGPoint(x: frame.minX, y: frame.midY),
            ]
            let path = CGMutablePath()
            path.move(to: CGPoint(x: frame.midX, y: frame.minY))
            for (index, corner) in corners.enumerated().dropFirst() + [(0, corners[0])] {
                let next = corners[(index + 1) % corners.count]
                path.addArc(tangent1End: corner, tangent2End: next, radius: 5)
            }
            path.closeSubpath()
            return path
        case .store:
            let height = lidHeight(frame), path = CGMutablePath()
            path.move(to: CGPoint(x: frame.minX, y: frame.minY + height))
            arch(path, frame, frame.minY + height, by: -height, toRight: true)
            path.addLine(to: CGPoint(x: frame.maxX, y: frame.maxY - height))
            arch(path, frame, frame.maxY - height, by: height, toRight: false)
            path.closeSubpath()
            return path
        }
    }

    private static func lidHeight(_ frame: CGRect) -> CGFloat { min(6, frame.height / 4) }

    /// Half of a flat circle from one side of a box to the other.
    private static func arch(_ path: CGMutablePath, _ frame: CGRect, _ y: CGFloat, by height: CGFloat, toRight: Bool) {
        let start = toRight ? frame.minX : frame.maxX, end = toRight ? frame.maxX : frame.minX
        path.addCurve(
            to: CGPoint(x: end, y: y), control1: CGPoint(x: start, y: y + height * 1.33),
            control2: CGPoint(x: end, y: y + height * 1.33))
    }

    private static func lid(_ frame: CGRect) -> CGPath {
        let height = lidHeight(frame), path = CGMutablePath()
        path.move(to: CGPoint(x: frame.minX, y: frame.minY + height))
        arch(path, frame, frame.minY + height, by: height, toRight: true)
        return path
    }

    static func path(_ steps: [DiagramPicture.Step]) -> CGPath {
        let path = CGMutablePath()
        for step in steps {
            switch step {
            case .move(let to): path.move(to: to)
            case .line(let to): path.addLine(to: to)
            case .curve(let a, let b, let to): path.addCurve(to: to, control1: a, control2: b)
            }
        }
        return path
    }

    private static func width(_ line: DiagramGraph.Line) -> CGFloat { line == .thick ? 2.25 : 1.25 }

    private func draw(_ stroke: DiagramPicture.Stroke, in context: CGContext) {
        let color = stroke.isQuiet ? Self.line.opacity(0.4) : Self.line
        outline(Self.path(stroke.steps), color, Self.width(stroke.line), dash: stroke.line == .dashed ? [4, 4] : [], context)
        for head in stroke.heads {
            let shape = Self.head(head)
            if shape.isFilled { fill(shape.path, color, context) }
            if !shape.isFilled, shape.isClosed { fill(shape.path, paper, context) }
            if !shape.isFilled { outline(shape.path, color, 1.25, context) }
        }
    }

    /// The end of a line, with its tip where the line ends.
    static func head(_ head: DiagramPicture.Head) -> (path: CGPath, isFilled: Bool, isClosed: Bool) {
        var place = CGAffineTransform(translationX: head.tip.x, y: head.tip.y).rotated(by: head.angle)
        func shape(_ points: [CGPoint], closed: Bool = true) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: points)
            if closed { path.closeSubpath() }
            return path.copy(using: &place) ?? path
        }
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        switch head.kind {
        case .none: return (CGMutablePath(), false, false)
        case .arrow: return (shape([point(0, 0), point(-8, -4), point(-8, 4)]), true, true)
        case .triangle: return (shape([point(0, 0), point(-11, -6), point(-11, 6)]), false, true)
        case .diamond, .openDiamond:
            return (shape([point(0, 0), point(-7, -4.5), point(-14, 0), point(-7, 4.5)]), head.kind == .diamond, true)
        case .cross:
            let path = CGMutablePath()
            path.addLines(between: [point(-10, -4), point(-2, 4)])
            path.addLines(between: [point(-10, 4), point(-2, -4)])
            return (path.copy(using: &place) ?? path, false, false)
        case .dot: return (CGPath(ellipseIn: CGRect(x: -7, y: -3.5, width: 7, height: 7), transform: &place), true, true)
        }
    }

    /// How far down in its line the letters stand.
    private static func baseline(_ font: NSFont, _ height: CGFloat) -> CGFloat { (height + font.ascender + font.descender) / 2 }

    /// Each line with where it begins.
    private func lines(of text: DiagramPicture.Text) -> [(line: String, origin: CGPoint, width: CGFloat)] {
        let font = Self.font(text.words), height = text.frame.height / CGFloat(max(1, text.lines.count))
        return text.lines.enumerated().map { index, line in
            let width = NSAttributedString(string: line, attributes: [.font: font]).size().width
            let x = text.isCentered ? text.frame.midX - width / 2 : text.frame.minX
            return (line, CGPoint(x: x, y: text.frame.minY + CGFloat(index) * height + Self.baseline(font, height)), width)
        }
    }

    private func draw(_ text: DiagramPicture.Text, in context: CGContext) {
        let font = Self.font(text.words)
        if text.hasGround, !text.lines.isEmpty {
            let ground = CGPath(rect: text.frame.insetBy(dx: -3, dy: 0), transform: nil)
            fill(ground, paper, context)
            // What lies below the words also lies below their ground.
            for box in picture.boxes where box.shape == .group && box.frame.contains(text.frame) {
                fill(ground, Theme.field.opacity(0.7), context)
            }
        }
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink(text.ink).ns(colors)]
        for (line, origin, _) in lines(of: text) {
            let words = CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: attributes))
            context.saveGState()
            context.translateBy(x: origin.x, y: origin.y)
            context.scaleBy(x: 1, y: -1)
            context.textMatrix = .identity
            context.textPosition = .zero
            CTLineDraw(words, context)
            context.restoreGState()
        }
    }

    // MARK: Files

    static let margin: CGFloat = 24
    private var whole: CGSize {
        CGSize(width: picture.size.width + Self.margin * 2, height: picture.size.height + Self.margin * 2)
    }

    private func drawWhole(in context: CGContext) {
        fill(CGPath(rect: CGRect(origin: .zero, size: whole), transform: nil), paper, context)
        context.translateBy(x: Self.margin, y: Self.margin)
        draw(in: context)
    }

    /// Sharp on any screen, and never larger than other apps can open.
    func png(_ appearance: NSAppearance) -> Data? {
        let scale = min(2, 8_000 / max(whole.width, whole.height, 1))
        guard
            let context = CGContext(
                data: nil, width: Int(whole.width * scale), height: Int(whole.height * scale), bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: whole.height * scale)
        context.scaleBy(x: scale, y: -scale)
        with(appearance) { drawWhole(in: context) }
        guard let image = context.makeImage() else { return nil }
        let picture = NSBitmapImageRep(cgImage: image)
        picture.size = whole
        return picture.representation(using: .png, properties: [:])
    }

    func pdf(_ appearance: NSAppearance) -> Data? {
        let data = NSMutableData()
        var page = CGRect(origin: .zero, size: whole)
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &page, nil) else {
            return nil
        }
        context.beginPDFPage(nil)
        context.translateBy(x: 0, y: whole.height)
        context.scaleBy(x: 1, y: -1)
        with(appearance) { drawWhole(in: context) }
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }

    /// Colors depend on the appearance that is current while they are asked for.
    private func with(_ appearance: NSAppearance, _ work: @MainActor () -> Void) {
        appearance.performAsCurrentDrawingAppearance { MainActor.assumeIsolated(work) }
    }

    private nonisolated static func number(_ value: CGFloat) -> String {
        String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    /// Only shapes and words: no links, scripts or anything that is loaded.
    func svg(_ appearance: NSAppearance) -> String {
        var parts: [String] = []
        with(appearance) { parts = svgParts() }
        let number = Self.number
        let size =
            "width=\"\(number(whole.width))\" height=\"\(number(whole.height))\" viewBox=\"0 0 \(number(whole.width)) \(number(whole.height))\""
        return "<svg xmlns=\"http://www.w3.org/2000/svg\" \(size) font-family=\"-apple-system, Helvetica, Arial, sans-serif\">\n"
            + parts.joined(separator: "\n") + "\n</svg>\n"
    }

    private func svgParts() -> [String] {
        var parts: [String] = []
        let number = Self.number
        func paint(_ name: String, _ color: ThemeColor) -> String {
            guard let color = color.ns(colors).usingColorSpace(.sRGB) else { return "" }
            let hex = [color.redComponent, color.greenComponent, color.blueComponent].map {
                String(format: "%02x", Int(($0 * 255).rounded()))
            }
            let alpha =
                color.alphaComponent < 1
                ? " \(name)-opacity=\"\(String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), color.alphaComponent))\""
                : ""
            return "\(name)=\"#\(hex.joined())\"\(alpha)"
        }
        func shape(_ path: CGPath, fill: ThemeColor?, stroke: ThemeColor? = nil, width: CGFloat = 1, dash: String = "") {
            var data = ""
            path.applyWithBlock { element in
                let points = element.pointee.points
                func at(_ index: Int) -> String { "\(Self.number(points[index].x)) \(Self.number(points[index].y))" }
                switch element.pointee.type {
                case .moveToPoint: data += "M\(at(0))"
                case .addLineToPoint: data += "L\(at(0))"
                case .addQuadCurveToPoint: data += "Q\(at(0)) \(at(1))"
                case .addCurveToPoint: data += "C\(at(0)) \(at(1)) \(at(2))"
                case .closeSubpath: data += "Z"
                @unknown default: break
                }
            }
            let line =
                stroke.map {
                    " \(paint("stroke", $0)) stroke-width=\"\(number(width))\"\(dash.isEmpty ? "" : " stroke-dasharray=\"\(dash)\"")"
                } ?? ""
            parts.append("<path d=\"\(data)\" \(fill.map { paint("fill", $0) } ?? "fill=\"none\"")\(line)/>")
        }
        func safe(_ text: String) -> String {
            var safe = ""
            for sign in text.unicodeScalars {
                switch sign {
                case "&": safe += "&amp;"
                case "<": safe += "&lt;"
                case ">": safe += "&gt;"
                case "\"": safe += "&quot;"
                default: if sign.value >= 32 { safe.unicodeScalars.append(sign) }
                }
            }
            return safe
        }
        shape(CGPath(rect: CGRect(origin: .zero, size: whole), transform: nil), fill: paper)
        parts.append("<g transform=\"translate(\(number(Self.margin)) \(number(Self.margin)))\">")
        func add(_ box: DiagramPicture.Box) {
            let path = Self.path(box), color = box.tint.map(Self.color)
            switch box.shape {
            case .group: shape(path, fill: Theme.field.opacity(0.7), stroke: Theme.hairline)
            case .begin, .dot: shape(path, fill: color ?? Theme.accent)
            case .end:
                shape(path, fill: paper, stroke: color ?? Theme.accent, width: 1.5)
                shape(CGPath(ellipseIn: box.frame.insetBy(dx: 4, dy: 4), transform: nil), fill: color ?? Theme.accent)
            case .bar: shape(path, fill: Theme.ink)
            case .active: shape(path, fill: Theme.accent.opacity(0.3))
            case .note:
                shape(path, fill: paper)
                shape(path, fill: Theme.field, stroke: Theme.quiet.opacity(0.6), dash: "3 3")
            case .box, .round, .decision, .store:
                shape(path, fill: paper)
                shape(
                    path, fill: color?.opacity(Self.tinted) ?? Self.box, stroke: color ?? Self.edge, width: color == nil ? 1 : 1.5
                )
                if box.shape == .store { shape(Self.lid(box.frame), fill: nil, stroke: color ?? Self.edge) }
            }
            for rule in box.rules {
                let path = CGMutablePath()
                path.addLines(between: [CGPoint(x: box.frame.minX, y: rule), CGPoint(x: box.frame.maxX, y: rule)])
                shape(path, fill: nil, stroke: Self.edge, dash: box.shape == .group ? "4 4" : "")
            }
        }
        for box in picture.boxes where box.shape == .group { add(box) }
        for stroke in picture.strokes {
            let color = stroke.isQuiet ? Self.line.opacity(0.4) : Self.line
            shape(
                Self.path(stroke.steps), fill: nil, stroke: color, width: Self.width(stroke.line),
                dash: stroke.line == .dashed ? "4 4" : "")
            for head in stroke.heads {
                let end = Self.head(head)
                shape(
                    end.path, fill: end.isFilled ? color : end.isClosed ? paper : nil, stroke: end.isFilled ? nil : color,
                    width: 1.25)
            }
        }
        for box in picture.boxes where box.shape != .group { add(box) }
        for text in picture.texts {
            if text.hasGround { shape(CGPath(rect: text.frame.insetBy(dx: -3, dy: 0), transform: nil), fill: paper) }
            let font = Self.font(text.words)
            let weight = [.title, .group].contains(text.words) ? 600 : text.words == .node ? 500 : 400
            for (line, origin, width) in lines(of: text) {
                parts.append(
                    "<text x=\"\(number(origin.x))\" y=\"\(number(origin.y))\" font-size=\"\(number(font.pointSize))\" font-weight=\"\(weight)\" textLength=\"\(number(width))\" \(paint("fill", ink(text.ink)))>\(safe(line))</text>"
                )
            }
        }
        parts.append("</g>")
        return parts
    }
}

/// What becomes of a block of code in an answer.
enum Drawing {
    case code, diagram, chart, formula

    /// While it is written, what it will most likely be. What cannot be read stays code.
    static func of(_ code: AnswerDocument.Code) -> Drawing {
        switch code.language {
        case "chart":
            guard code.isClosed else { return .chart }
            if case .success = DiagramShelf.shared.chart(code) { return .chart }
        case "mermaid":
            guard code.isClosed else { return .diagram }
            let source = code.lines.joined(separator: "\n")
            if NumberChart.isChart(source) {
                if case .success = DiagramShelf.shared.chart(code) { return .chart }
            } else if case .success = DiagramShelf.shared.diagram(source) {
                return .diagram
            }
        case AnswerDocument.formula:
            guard code.isClosed else { return .formula }
            if FormulaShelf.shared.picture(code.lines.joined(separator: "\n"), size: 17, isAlone: true) != nil { return .formula }
        default: break
        }
        return .code
    }

    /// Why it cannot be drawn.
    static func problem(_ code: AnswerDocument.Code) -> Diagram.Problem? {
        guard code.isClosed, ["mermaid", "chart"].contains(code.language), of(code) == .code else { return nil }
        let source = code.lines.joined(separator: "\n")
        if code.language == "chart" || NumberChart.isChart(source) {
            if case .failure(let problem) = DiagramShelf.shared.chart(code) { return problem }
        } else if case .failure(let problem) = DiagramShelf.shared.diagram(source) {
            return problem
        }
        return nil
    }
}

/// Diagrams that were read already. The same text is asked for whenever a chat comes into view.
final class DiagramShelf {
    static let shared = DiagramShelf()
    private var known: [String: Result<Diagram, Diagram.Problem>] = [:]
    private let ruler = DiagramPainter.ruler()

    func diagram(_ text: String) -> Result<Diagram, Diagram.Problem> {
        if let result = known[text] { return result }
        if known.count > 60 { known = [:] }
        let result: Result<Diagram, Diagram.Problem>
        do {
            let diagram = try Diagram(reading: text)
            // One that is read and cannot be laid out is no diagram either.
            _ = try DiagramPicture.of(diagram, room: 640, ruler: ruler)
            result = .success(diagram)
        } catch {
            result = .failure(error)
        }
        known[text] = result
        return result
    }

    private var charts: [String: Result<NumberChart, Diagram.Problem>] = [:]

    func chart(_ code: AnswerDocument.Code) -> Result<NumberChart, Diagram.Problem> {
        let text = code.lines.joined(separator: "\n")
        if let result = charts[text] { return result }
        if charts.count > 60 { charts = [:] }
        let result: Result<NumberChart, Diagram.Problem>
        do { result = .success(try NumberChart(reading: text, language: code.language)) } catch { result = .failure(error) }
        charts[text] = result
        return result
    }

    func picture(_ diagram: Diagram, room: CGFloat) -> DiagramPicture {
        (try? DiagramPicture.of(diagram, room: room, ruler: ruler)) ?? DiagramPicture()
    }
}
