import Foundation

/// How somebody wants the browser to look, in their words or in those of an AI. Nothing in it is believed: a color that
/// is none, a font with a strange name or a place that does not exist is left out, and the rest still works.
public struct ThemeWish: Equatable, Sendable {
    /// Where a picture goes.
    public enum Spot: Hashable, Sendable, Identifiable {
        case place(PicturePlace)
        case figure

        /// The two that change the most come first, because only two are made at once.
        public static let all: [Spot] = [.place(.newTab), .place(.sidebar), .figure, .place(.chat), .place(.bar)]

        public var id: String {
            switch self {
            case .place(.newTab): "new_tab"
            case .place(let place): place.rawValue
            case .figure: "figure"
            }
        }
        public init?(id: String) {
            guard let spot = Self.all.first(where: { $0.id == id }) else { return nil }
            self = spot
        }
        public var name: String {
            switch self {
            case .place(let place): place.name
            case .figure: say("Figure")
            }
        }
    }

    public var name: String?
    /// One to five, the main one first.
    public var colors: [Shade] = []
    public var direction: Double?
    public var amount: Double?
    public var font: ThemeFont?
    public var icons: IconSet?
    public var corners: Double?
    /// What each picture shows. An empty text takes one away.
    public var pictures: [Spot: String] = [:]

    public init() {}

    public init(
        name: String? = nil, colors: [String] = [], direction: String? = nil, amount: Double? = nil, font: String? = nil,
        icons: String? = nil, corners: String? = nil,
        pictures: [String: String] = [:]
    ) {
        self.name = name.flatMap(Self.words).map { String($0.prefix(BrowserTheme.mostName)) }
        self.colors = Array(colors.compactMap(Self.color).prefix(Blend.most))
        self.direction = direction.flatMap(Self.direction)
        self.amount = amount.flatMap { $0.isFinite ? min(max($0, 0), 1) : nil }
        self.font = font.flatMap { name in
            let name = name.trimmingCharacters(in: .whitespaces)
            return ThemeFont(name: ThemeFont.ofSystem.first { $0.name.lowercased() == name.lowercased() }?.name ?? name)
        }
        self.icons = icons.flatMap { IconSet(rawValue: $0.trimmingCharacters(in: .whitespaces).lowercased()) }
        self.corners = corners.flatMap(Self.corners)
        for (id, shows) in pictures {
            guard let spot = Spot(id: id.lowercased()) else { continue }
            self.pictures[spot] = Self.words(shows) ?? ""
        }
    }

    public static let mostWords = 600

    private static func words(_ text: String) -> String? {
        let plain = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let clean = String(
            plain.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint && $0.value >= 32 }.map(Character.init))
        return clean.isEmpty ? nil : String(clean.prefix(mostWords))
    }

    private static func color(_ text: String) -> Shade? {
        var digits = text.trimmingCharacters(in: .whitespaces).drop { $0 == "#" }
        if digits.count == 3 { digits = Substring(digits.flatMap { [$0, $0] }) }
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit) else { return nil }
        return UInt32(digits, radix: 16).map { Shade($0) }
    }

    /// Where the last color lies.
    private static func direction(_ text: String) -> Double? {
        let names = ["top", "top right", "right", "bottom right", "bottom", "bottom left", "left", "top left"]
        let text = text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "." }.joined(separator: " ")
        if let index = names.firstIndex(of: text) { return Double(index) * 45 }
        return Double(text).flatMap { $0.isFinite ? $0 : nil }
    }

    private static func corners(_ text: String) -> Double? {
        switch text.trimmingCharacters(in: .whitespaces).lowercased() {
        case "square": 0
        case "small": 0.5
        case "standard": 1
        case "round": 1.5
        case let other: Double(other).flatMap { $0.isFinite ? $0 : nil }
        }
    }

    public var isEmpty: Bool {
        colors.isEmpty && direction == nil && amount == nil && font == nil && icons == nil && corners == nil && pictures.isEmpty
    }

    /// The look with all of the wish that needs nobody else. The pictures that were there stay until new ones are ready.
    public func applied(to look: Look) -> Look {
        var look = look
        if !colors.isEmpty { look.colors = .own(Blend(colors, direction: direction ?? Blend.usualDirection)) }
        if case .own(var blend) = look.colors, let direction {
            blend.direction = direction
            look.colors = .own(blend)
        }
        if let amount { look.amount = amount }
        if let font { look.style.font = font }
        if let icons { look.style.icons = icons }
        if let corners { look.style.setCorners(corners) }
        for (spot, shows) in pictures where shows.isEmpty {
            switch spot {
            case .place(let place): look.setPicture(nil, at: place)
            case .figure: look.figure = nil
            }
        }
        return look
    }

    /// The pictures somebody has to make, the most important first.
    public var toMake: [(spot: Spot, shows: String)] {
        Spot.all.compactMap { spot in pictures[spot].flatMap { $0.isEmpty ? nil : (spot, $0) } }
    }
}

// MARK: Asking an AI

extension ThemeWish {
    /// What an AI is asked when the person describes a theme beside the editor.
    public static func question(_ words: String, now look: Look) -> String {
        """
        You design how a web browser looks. The person describes what they want, and you answer with one JSON object and nothing else.

        {"name": "a short name", "colors": ["#rrggbb"], "direction": "bottom right", "amount": 0.5, "font": "…", "icons": "standard|thin|bold|filled|pixel", "corners": "square|small|standard|round", "pictures": {"new_tab": "…", "sidebar": "…", "figure": "…"}}

        - colors: one to five. The first is the main one. Several run into each other over the whole window, and direction says where the last one lies: top, right, bottom, left or a corner. The browser makes light and dark from them and keeps text readable.
        - amount: how much of the colors is seen, from 0 to 1.
        - font: System, Rounded, Serif, Typewriter, Space Grotesk, Quicksand or Pixelify Sans.
        - pictures: what each shows, in one sentence, calm where text stands on it. No words in the picture, and no names of films, games, series or persons. new_tab is wide, sidebar is tall, figure is one small thing on a clear ground.
        - Leave out what should stay as it is. For a whole new theme give everything but the figure. An empty text takes a picture away.

        Now: \(look.inWords)
        The person wants: \(Self.words(words) ?? "")
        """
    }

    /// Reads such an answer, also with words or a fence around it.
    public init?(answer: String) {
        guard let start = answer.firstIndex(of: "{"), let end = answer.lastIndex(of: "}"), start < end,
            let all = try? JSONSerialization.jsonObject(with: Data(answer[start...end].utf8)) as? [String: Any]
        else { return nil }
        func text(_ key: String) -> String? { all[key] as? String ?? (all[key] as? NSNumber)?.stringValue }
        self.init(
            name: text("name"),
            colors: (all["colors"] as? [Any])?.compactMap { $0 as? String } ?? [text("color")].compactMap(\.self),
            direction: text("direction"), amount: (all["amount"] as? NSNumber)?.doubleValue, font: text("font"),
            icons: text("icons"), corners: text("corners"),
            pictures: (all["pictures"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String })
        if isEmpty { return nil }
    }

    /// What an AI is asked that draws a picture with shapes.
    public static func drawingQuestion(_ shows: String, for spot: Spot, color: Shade?) -> String {
        let (width, height) = size(of: spot)
        let ground =
            spot == .figure
            ? "One small thing in the middle, with nothing behind it."
            : "Fill all of it. Large calm areas, because text stands on it."
        return """
            Draw this as an SVG picture: \(words(shows) ?? "")

            - Answer with the SVG alone, from <svg to </svg>, with viewBox="0 0 \(width) \(height)".
            - Only svg, g, defs, linearGradient, radialGradient, stop, path, rect, circle, ellipse, line, polyline and polygon, with colors as #rrggbb, opacity and transform. No text, style, class, filter, mask, use, image or script.
            - \(ground) Soft gradients, a few layers of depth, and 30 to 150 shapes.\(color.map { " Its main color is \($0.webName)." } ?? "")
            - No letters, logos or known characters.
            """
    }

    /// In the numbers of a drawing.
    public static func size(of spot: Spot) -> (width: Int, height: Int) {
        switch spot {
        case .place(let place):
            let size = ThemeScene.size(of: place)
            return (Int(size.width), Int(size.height))
        case .figure: return (400, 400)
        }
    }

    /// The drawing in such an answer, read by the same narrow reader as every other one.
    public static func drawing(in answer: String) throws(ThemeDrawing.Problem) -> ThemeDrawing {
        guard let start = answer.range(of: "<svg"), let end = answer.range(of: "</svg>", options: .backwards),
            start.lowerBound < end.lowerBound
        else { throw .notADrawing }
        return try ThemeDrawing(String(answer[start.lowerBound..<end.upperBound]))
    }
}

extension Look {
    /// For an AI that shall change it.
    public var inWords: String {
        let color: String =
            switch colors {
            case .ready(let theme): "the theme \(theme.name)"
            case .own(let blend) where blend.colors.count == 1: "color \(blend.first.webName)"
            case .own(let blend):
                "colors \(blend.colors.map(\.webName).joined(separator: " ")) at \(Int(blend.direction)) degrees"
            }
        var parts = [
            color, "font \(style.font.name)", "\(style.icons.rawValue) icons",
            "corners \(style.corners.formatted(.number.locale(Language.current.locale).precision(.fractionLength(0...1))))",
        ]
        let with =
            PicturePlace.allCases.filter { picture(at: $0) != nil }.map { ThemeWish.Spot.place($0).id }
            + (figure == nil ? [] : ["figure"])
        parts.append(with.isEmpty ? "no pictures" : "pictures at \(with.joined(separator: ", "))")
        return parts.joined(separator: ", ") + "."
    }
}

extension Shade {
    /// "#c04a9a"
    var webName: String { String(format: "#%06x", hex) }
}
