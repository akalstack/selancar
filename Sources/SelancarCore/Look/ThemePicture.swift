import CoreGraphics

/// Where the browser itself can have a picture.
public enum PicturePlace: String, CaseIterable, Identifiable, Sendable, Codable {
    case sidebar
    /// Behind a chat in which nothing was said yet.
    case chat
    /// Behind the toolbar, with tabs on top.
    case bar
    case newTab

    public var id: Self { self }

    public var name: String {
        switch self {
        case .sidebar: say("Sidebar")
        case .chat: say("Empty chat")
        case .bar: say("Bar on top")
        case .newTab: say("New tab")
        }
    }

    /// What lies there without a picture, and what the veil is made of.
    public var ground: Palette.Role {
        switch self {
        case .sidebar, .chat: .panel
        case .bar: .chrome
        case .newTab: .surface
        }
    }

    /// Where a picture begins until somebody moves the slider **Opacity**. It lies back behind what is read all day, and
    /// is itself what a new tab shows.
    public var usualOpacity: Double { self == .newTab ? 0.8 : 0.5 }
}

/// A picture for one place, with one of its own for the dark side when there is one.
public struct ThemePicture: Hashable, Sendable {
    public var light: PlacedPicture
    public var dark: PlacedPicture?
    /// How clearly it is seen, as far as text on it can still be read. Nothing until somebody chose it.
    public private(set) var chosenOpacity: Double?

    public static let opacities = 0.15...1.0

    public init(_ light: PlacedPicture, dark: PlacedPicture? = nil, opacity: Double? = nil) {
        (self.light, self.dark) = (light, dark)
        setOpacity(opacity)
    }

    public mutating func setOpacity(_ opacity: Double?) {
        chosenOpacity = opacity.flatMap {
            $0.isFinite ? min(max($0, Self.opacities.lowerBound), Self.opacities.upperBound) : nil
        }
    }

    public func opacity(at place: PicturePlace) -> Double { chosenOpacity ?? place.usualOpacity }

    public subscript(side: Side) -> PlacedPicture {
        get { side.isDark ? dark ?? light : light }
        set { if side.isDark, dark != nil { dark = newValue } else { light = newValue } }
    }

    public var files: [String] { [light.file, dark?.file].compactMap(\.self) }
}

/// A small picture with a clear ground. It takes no clicks, and stands only where nothing else is.
public struct ThemeFigure: Hashable, Sendable {
    public let file: String
    public var isInSidebar = true, isOnNewTab = true
    /// How high, as a share of the most there is room for.
    public private(set) var size = 1.0

    public static let sizes = 0.4...1.0

    public init?(file: String, size: Double = 1) {
        guard PlacedPicture(file: file) != nil else { return nil }
        self.file = file
        setSize(size)
    }

    public mutating func setSize(_ size: Double) {
        self.size = size.isFinite ? min(max(size, Self.sizes.lowerBound), Self.sizes.upperBound) : 1
    }
}

// MARK: The file

extension ThemePicture: Codable {
    private enum Key: String, CodingKey { case dark = "night", opacity = "strength" }

    /// Written like the one picture there was before, with what is new beside it.
    public init(from decoder: any Decoder) throws {
        guard let light = try PlacedPicture(from: decoder).checked else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a picture"))
        }
        let file = try decoder.container(keyedBy: Key.self)
        self.init(
            light, dark: (try? file.decode(PlacedPicture.self, forKey: .dark))?.checked,
            opacity: try? file.decode(Double.self, forKey: .opacity))
    }

    public func encode(to encoder: any Encoder) throws {
        try light.encode(to: encoder)
        var file = encoder.container(keyedBy: Key.self)
        try file.encodeIfPresent(dark, forKey: .dark)
        // Also all of it, because without a value it begins where its place does.
        try file.encodeIfPresent(chosenOpacity, forKey: .opacity)
    }
}

extension ThemeFigure: Codable {
    private enum Key: String, CodingKey { case file, sidebar, newTab, size }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        guard
            let figure = ThemeFigure(
                file: try values.decode(String.self, forKey: .file), size: (try? values.decode(Double.self, forKey: .size)) ?? 1)
        else { throw DecodingError.dataCorruptedError(forKey: .file, in: values, debugDescription: "Not a picture") }
        self = figure
        isInSidebar = (try? values.decode(Bool.self, forKey: .sidebar)) ?? true
        isOnNewTab = (try? values.decode(Bool.self, forKey: .newTab)) ?? true
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        try values.encode(file, forKey: .file)
        try values.encode(isInSidebar, forKey: .sidebar)
        try values.encode(isOnNewTab, forKey: .newTab)
        try values.encode(size, forKey: .size)
    }
}

// MARK: Reading on a picture

extension Palette {
    /// The same theme for what stands on a picture: what usually steps back does so less, and cards are fainter.
    public func onPicture() -> Palette {
        var palette = self
        for role in [Role.quiet, .accent, .switchOn, .switchOff] {
            palette[role].light = self[role].strongLight
            palette[role].dark = self[role].strongDark
        }
        for (side, share) in shareOnPicture { for role in Self.washes { palette[role][side].alpha *= share } }
        palette.isOnPicture = true
        return palette
    }

    /// How much of the ground of its place lies over a picture, so that all that can stand there can be read. Not more than
    /// it needs, or than the person asked for.
    public func veil(over picture: ThemePicture, at place: PicturePlace, _ side: Side) -> Double {
        let placed = picture[side], ground = side.isDark ? placed.brightest : placed.darkest
        // A color and a grey of the same brightness do not mix the same way with the ground.
        let grey = SeenColor(lightness: 0, strength: 0, hue: 0).shade(luminance: ground.luminance)
        let own = onPicture(), cover = self[place.ground][side]
        let need =
            [ground, grey].map { ground in
                share(from: 0, to: 1) {
                    cover.opacity($0).over(ground)
                } reaches: {
                    own.canStand(on: $0, at: place, side)
                }
            }.max() ?? 1
        return max(need == 0 ? 0 : min(1, need + 0.02), 1 - picture.opacity(at: place))
    }

    /// All that is written there, also on a row that is chosen or pointed at.
    func canStand(on ground: Shade, at place: PicturePlace, _ side: Side) -> Bool {
        let least = side.isStrong ? 5.5 : 4.5
        // A new tab writes nothing but its names on the picture, and those in ink.
        if place == .newTab { return self[.ink][side].contrast(to: ground) >= (side.isStrong ? 7 : 4.6) }
        let strong = Side(isDark: side.isDark, isStrong: true)
        // The buttons of the bar lie in groups of their own.
        let layers: [[Role]] =
            [[], [.hover], [.selected], [.field]] + (place == .bar ? [[.field, .hover], [.field, .selected]] : [])
        return layers.allSatisfy { layers in
            let ground = layers.reduce(ground) { self[$1][side].over($0) }
            func reads(_ shade: Shade, _ least: Double) -> Bool { shade.over(ground).contrast(to: ground) >= least }
            return reads(self[.ink][side], least) && reads(self[.ink][side].opacity(0.66), 4.5)
                && reads(self[.quiet][side], least) && reads(self[.accent][side], 4.5) && reads(Tone.warning[strong], 4.5)
                && TabGroup.Color.allCases.allSatisfy { reads(Tone.group($0)[strong], 3) }
        }
    }
}
