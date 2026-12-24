import Foundation
import ImageIO

/// Looks at a picture from outside before anything draws it. An SVG may hold shapes and colors only: no script, no style
/// sheet, no link, no text and nothing from elsewhere.
public enum SafePicture {
    public enum Kind: Equatable, Sendable { case drawing, pixels }

    public static let largest = 256 * 1024
    static let mostPixels = 2048
    static let mostShapes = 1500
    static let deepest = 24

    /// Nil when it is refused.
    public static func kind(of data: Data) -> Kind? {
        guard !data.isEmpty, data.count <= largest else { return nil }
        if isPixels(data) { return .pixels }
        return isDrawing(data) ? .drawing : nil
    }

    private static func isPixels(_ data: Data) -> Bool {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
            let type = CGImageSourceGetType(source) as String?,
            ["public.png", "public.jpeg", "org.webmproject.webp"].contains(type),
            let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
            let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int
        else { return false }
        return (1...mostPixels).contains(width) && (1...mostPixels).contains(height)
    }

    private static func isDrawing(_ data: Data) -> Bool {
        // Other encodings could hide a word from the look below.
        guard let text = String(data: data, encoding: .utf8), !text.contains("\0") else { return false }
        // Only comments may begin so. Everything else is a document type, an entity or raw data.
        guard text.components(separatedBy: "<!").dropFirst().allSatisfy({ $0.hasPrefix("--") }) else { return false }
        let look = Look(), parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = look
        return parser.parse() && look.isFine && look.shapes > 0
    }

    private final class Look: NSObject, XMLParserDelegate {
        var isFine = true
        var shapes = 0
        private var elements = 0
        private var open: [String] = []

        private static let drawn: Set = ["path", "rect", "circle", "ellipse", "line", "polyline", "polygon"]
        private static let others: Set = [
            "svg", "g", "defs", "linearGradient", "radialGradient", "stop", "clipPath", "title", "desc",
        ]
        private static let attributes: Set = [
            "xmlns", "version", "id", "viewBox", "width", "height", "preserveAspectRatio", "x", "y", "x1", "x2", "y1", "y2", "cx",
            "cy", "r", "rx", "ry", "fx", "fy", "d", "points", "transform", "fill", "fill-rule", "fill-opacity", "stroke",
            "stroke-width", "stroke-linecap", "stroke-linejoin", "stroke-miterlimit", "stroke-opacity", "stroke-dasharray",
            "stroke-dashoffset", "opacity", "color", "offset", "stop-color", "stop-opacity", "gradientUnits", "gradientTransform",
            "spreadMethod", "clip-path", "clip-rule", "clipPathUnits", "style", "role", "aria-label", "aria-hidden", "class",
        ]

        private func refuse(_ parser: XMLParser) {
            isFine = false
            parser.abortParsing()
        }

        func parser(
            _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
            attributes: [String: String]
        ) {
            elements += 1
            open.append(name)
            if Self.drawn.contains(name) { shapes += 1 }
            let isKnown = Self.drawn.contains(name) || Self.others.contains(name)
            guard isKnown, (elements == 1) == (name == "svg"), elements <= mostShapes, open.count <= deepest,
                attributes.allSatisfy({ Self.isFine($0.key, $0.value) })
            else { return refuse(parser) }
        }

        func parser(_ parser: XMLParser, didEndElement: String, namespaceURI: String?, qualifiedName: String?) {
            open.removeLast()
        }

        /// Words stand in a title only, where nobody draws them.
        func parser(_ parser: XMLParser, foundCharacters text: String) {
            guard !text.allSatisfy(\.isWhitespace), !["title", "desc"].contains(open.last) else { return }
            refuse(parser)
        }

        func parser(_ parser: XMLParser, foundProcessingInstructionWithTarget: String, data: String?) { refuse(parser) }
        func parser(_ parser: XMLParser, foundCDATA: Data) { refuse(parser) }

        private static func isFine(_ name: String, _ value: String) -> Bool {
            guard attributes.contains(name) else { return false }
            if name == "xmlns" { return value == "http://www.w3.org/2000/svg" }
            // How large it says it is. A huge one would need a huge picture to draw in.
            if ["width", "height", "viewBox"].contains(name) {
                let sizes = value.split { !"0123456789.-+eE".contains($0) }.map { Double($0) }
                guard sizes.allSatisfy({ $0.map { abs($0) <= 10_000 } == true }) else { return false }
            }
            // Dashes that are finer than any screen take forever.
            if name == "stroke-dasharray", value.count > 40 { return false }
            let plain = value.lowercased().filter { !$0.isWhitespace }
            guard !plain.contains("\\"), !plain.contains("@"), !plain.contains("/*") else { return false }
            // Colors of this drawing, and nothing from elsewhere.
            let links = plain.components(separatedBy: "url(").dropFirst()
            return links.allSatisfy { $0.hasPrefix("#") || $0.hasPrefix("'#") || $0.hasPrefix("\"#") }
                && !plain.contains("javascript:")
        }
    }
}
