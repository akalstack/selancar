import CoreGraphics
import Foundation

/// How one profile looks: its colors and its new tab. Only a list of values, so a file of it can do nothing.
///
/// What a file does not say, or says wrongly, is as in the standard look. So an older or a newer one loses nothing else.
public struct Look: Equatable, Sendable {
    public enum Colors: Hashable, Sendable {
        case ready(ReadyTheme)
        /// Made from one to five colors.
        case own(Blend)

        /// Nil for the standard look, which is made by hand.
        public var blend: Blend? {
            switch self {
            case .ready(let theme): theme.blend
            case .own(let blend): blend
            }
        }
    }

    public var colors = Colors.ready(.selancar)
    /// The slider **Color**, from a breath to all of it. The standard look has none.
    public var amount = PaletteMaker.usualAmount
    public var style = LookStyle.standard
    /// Of the browser itself. The one of a new tab belongs to `newTab`.
    public private(set) var pictures: [PicturePlace: ThemePicture] = [:]
    public var figure: ThemeFigure?
    public var newTab = NewTabLook()

    public init() {}
    public static let standard = Look()

    public init(colors: Colors) { self.colors = colors }

    public func made() -> PaletteMaker.Made {
        switch colors {
        case .ready(let theme): theme.made(amount)
        case .own(let blend): PaletteMaker.make(from: blend, amount: amount)
        }
    }

    public func picture(at place: PicturePlace) -> ThemePicture? {
        place == .newTab ? newTab.background == .picture ? newTab.picture : nil : pictures[place]
    }

    public mutating func setPicture(_ picture: ThemePicture?, at place: PicturePlace) {
        guard place == .newTab else { return pictures[place] = picture }
        if let picture {
            newTab.picture = picture
            newTab.background = .picture
        } else if newTab.background == .picture {
            newTab.background = .glow
        }
    }

    /// Moves or enlarges the one that is seen on a side.
    public mutating func placePicture(at place: PicturePlace, _ side: Side, _ body: (inout PlacedPicture) -> Void) {
        guard var picture = picture(at: place) else { return }
        body(&picture[side])
        setPicture(picture, at: place)
    }

    /// Files in the folder of the profile that it needs.
    public var files: Set<String> {
        Set(pictures.values.flatMap(\.files) + (newTab.picture?.files ?? []) + [figure?.file].compactMap(\.self))
    }

    /// A profile with a theme of its own needs no extra glow.
    public var hasOwnColors: Bool { colors != .ready(.selancar) || !pictures.isEmpty }

    public var name: String {
        switch colors {
        case .ready(let theme): theme.name
        case .own(let blend): blend.colors.count > 1 ? say("Your Colors") : say("Your Color")
        }
    }

    /// A private window always looks like this, dark and without anything of the person.
    public static let privatePalette = PaletteMaker.make(from: Blend(Shade(0x7A7396)), amount: 0.4, isCalm: true).palette
}

/// What stands on a new tab. The input always does.
public struct NewTabLook: Equatable, Sendable {
    public enum Background: Hashable, Sendable {
        case glow, plain
        case drawn(DrawnBackground)
        /// The own picture.
        case picture
    }

    public enum Sites: String, CaseIterable, Sendable, Codable {
        case pinned, chosen, visited
    }

    public struct Site: Identifiable, Equatable, Sendable, Codable {
        public let id: UUID
        public var name: String
        public var url: URL

        public init(id: UUID = UUID(), name: String, url: URL) { (self.id, self.name, self.url) = (id, name, url) }
    }

    public var background = Background.glow
    /// It stays also while another background is chosen.
    public var picture: ThemePicture?
    public var showsLogo = true, showsSites = true
    public var sites = Sites.pinned
    /// Chosen by hand.
    public private(set) var chosen: [Site] = []

    public static let mostSites = 8

    public init() {}

    /// Only web pages. False when there is no room, or it is there already.
    @discardableResult
    public mutating func add(_ site: Site) -> Bool {
        guard Self.isAllowed(site.url), chosen.count < Self.mostSites, !chosen.contains(where: { $0.url == site.url })
        else { return false }
        chosen.append(site)
        return true
    }

    public mutating func rename(_ id: Site.ID, _ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = chosen.firstIndex(where: { $0.id == id }) else { return }
        chosen[index].name = String(name.prefix(60))
    }

    public mutating func remove(_ id: Site.ID) { chosen.removeAll { $0.id == id } }

    /// - Parameter index: Its place among the others afterwards.
    public mutating func move(_ id: Site.ID, to index: Int) {
        guard let old = chosen.firstIndex(where: { $0.id == id }) else { return }
        let site = chosen.remove(at: old)
        chosen.insert(site, at: min(max(index, 0), chosen.count))
    }

    private static func isAllowed(_ url: URL) -> Bool {
        ["https", "http"].contains(url.scheme?.lowercased()) && url.host()?.isEmpty == false
    }
}

/// Where a picture lies in its frame. It always fills it.
public struct PlacedPicture: Hashable, Sendable, Codable {
    /// Its name in the folder of the profile.
    public let file: String
    public private(set) var scale = 1.0
    /// Which part of what does not fit is seen: 0 is the left or the top, 1 the right or the bottom.
    public private(set) var x = 0.5, y = 0.5

    /// The colors at its two ends, for the veil. Until they are known, the worst.
    private var dark: UInt32?, bright: UInt32?
    public var darkest: Shade { dark.map { Shade($0) } ?? .black }
    public var brightest: Shade { bright.map { Shade($0) } ?? .white }

    public static let scales = 1.0...4.0

    public init?(file: String, reading: PictureReading) {
        self.init(file: file)
        (dark, bright) = (reading.darkest.hex, reading.brightest.hex)
    }

    /// - Parameter file: Nothing when it could lead out of the folder.
    public init?(file: String, scale: Double = 1, x: Double = 0.5, y: Double = 0.5) {
        guard !file.isEmpty, file.count < 100,
            file.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-.".contains($0)) }),
            !file.hasPrefix(".")
        else { return nil }
        self.file = file
        place(scale: scale, x: x, y: y)
    }

    /// Nil when what a file says cannot be.
    var checked: PlacedPicture? {
        guard var checked = PlacedPicture(file: file, scale: scale, x: x, y: y) else { return nil }
        checked.dark = dark
        checked.bright = bright
        return checked
    }

    public mutating func place(scale: Double, x: Double, y: Double) {
        func kept(_ value: Double, in range: ClosedRange<Double>, or usual: Double) -> Double {
            value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : usual
        }
        self.scale = kept(scale, in: Self.scales, or: 1)
        self.x = kept(x, in: 0...1, or: 0.5)
        self.y = kept(y, in: 0...1, or: 0.5)
    }

    /// The picture in a frame, so that no edge of it can be seen.
    public func rect(of size: CGSize, in frame: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return CGRect(origin: .zero, size: frame) }
        let fill = max(frame.width / size.width, frame.height / size.height) * scale
        let shown = CGSize(width: size.width * fill, height: size.height * fill)
        return CGRect(
            x: (frame.width - shown.width) * x, y: (frame.height - shown.height) * y, width: shown.width, height: shown.height)
    }

    /// After dragging it by some points in a frame.
    public mutating func drag(by way: CGSize, of size: CGSize, in frame: CGSize) {
        let shown = rect(of: size, in: frame)
        let room = CGSize(width: frame.width - shown.width, height: frame.height - shown.height)
        place(
            scale: scale, x: room.width < -0.5 ? x + way.width / room.width : x,
            y: room.height < -0.5 ? y + way.height / room.height : y)
    }
}

/// Calm backgrounds drawn by Selancar in the colors of the theme.
public enum DrawnBackground: String, CaseIterable, Identifiable, Sendable, Codable {
    case dawn, waves, hills, dots
    public var id: Self { self }
    public var name: String {
        switch self {
        case .dawn: say("Dawn")
        case .waves: say("Waves")
        case .hills: say("Hills")
        case .dots: say("Dots")
        }
    }
}

// MARK: The file

extension Look: Codable {
    private enum Key: String, CodingKey {
        case theme, color, colors, direction, amount, font, icons, corners, pictures, figure, newTab
    }

    public init(from decoder: any Decoder) throws {
        let file = try decoder.container(keyedBy: Key.self)
        // The first one stands alone too, for a Selancar that knows only one.
        let several = ((try? file.decode([Lenient<UInt32>].self, forKey: .colors)) ?? []).compactMap(\.value)
        let one = (try? file.decode(UInt32.self, forKey: .color)).map { [$0] } ?? []
        let shades = (several.isEmpty ? one : several).filter { $0 <= 0xFFFFFF }.map { Shade($0) }
        if !shades.isEmpty {
            colors = .own(Blend(shades, direction: (try? file.decode(Double.self, forKey: .direction)) ?? Blend.usualDirection))
        } else if let theme = try? file.decode(ReadyTheme.self, forKey: .theme) {
            colors = .ready(theme)
        }
        if let amount = try? file.decode(Double.self, forKey: .amount), (0...1).contains(amount) { self.amount = amount }
        style = LookStyle(
            font: (try? file.decode(String.self, forKey: .font)).flatMap(ThemeFont.init(name:)) ?? .system,
            icons: (try? file.decode(IconSet.self, forKey: .icons)) ?? .standard,
            corners: (try? file.decode(Double.self, forKey: .corners)) ?? 1)
        for (place, picture) in (try? file.decode([String: Lenient<ThemePicture>].self, forKey: .pictures)) ?? [:] {
            guard let place = PicturePlace(rawValue: place), place != .newTab else { continue }
            pictures[place] = picture.value
        }
        figure = try? file.decode(ThemeFigure.self, forKey: .figure)
        if let newTab = try? file.decode(NewTabLook.self, forKey: .newTab) { self.newTab = newTab }
    }

    public func encode(to encoder: any Encoder) throws {
        var file = encoder.container(keyedBy: Key.self)
        switch colors {
        case .ready(let theme): try file.encode(theme, forKey: .theme)
        case .own(let blend):
            try file.encode(blend.first.hex, forKey: .color)
            if blend.colors.count > 1 {
                try file.encode(blend.colors.map(\.hex), forKey: .colors)
                try file.encode(blend.direction, forKey: .direction)
            }
        }
        try file.encode(amount, forKey: .amount)
        if style.font != .system { try file.encode(style.font.name, forKey: .font) }
        if style.icons != .standard { try file.encode(style.icons, forKey: .icons) }
        if style.corners != 1 { try file.encode(style.corners, forKey: .corners) }
        if !pictures.isEmpty {
            try file.encode(Dictionary(uniqueKeysWithValues: pictures.map { ($0.key.rawValue, $0.value) }), forKey: .pictures)
        }
        try file.encodeIfPresent(figure, forKey: .figure)
        try file.encode(newTab, forKey: .newTab)
    }
}

/// One wrong part does not take the others with it.
public struct Lenient<Value: Decodable>: Decodable {
    public let value: Value?
    public init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
}

extension NewTabLook: Codable {
    private enum Key: String, CodingKey { case background, picture, logo, sitesShown, sites, chosen }

    public init(from decoder: any Decoder) throws {
        let file = try decoder.container(keyedBy: Key.self)
        picture = try? file.decode(ThemePicture.self, forKey: .picture)
        switch try? file.decode(String.self, forKey: .background) {
        case "plain": background = .plain
        case "picture": if picture != nil { background = .picture }
        case let name?: if let drawn = DrawnBackground(rawValue: name) { background = .drawn(drawn) }
        case nil: break
        }
        func isOn(_ key: Key) -> Bool { (try? file.decode(Bool.self, forKey: key)) ?? true }
        (showsLogo, showsSites) = (isOn(.logo), isOn(.sitesShown))
        sites = (try? file.decode(Sites.self, forKey: .sites)) ?? .pinned
        for site in (try? file.decode([Site].self, forKey: .chosen)) ?? [] { add(site) }
    }

    public func encode(to encoder: any Encoder) throws {
        var file = encoder.container(keyedBy: Key.self)
        let name =
            switch background {
            case .glow: "glow"
            case .plain: "plain"
            case .picture: "picture"
            case .drawn(let drawn): drawn.rawValue
            }
        try file.encode(name, forKey: .background)
        try file.encodeIfPresent(picture, forKey: .picture)
        try file.encode(showsLogo, forKey: .logo)
        try file.encode(showsSites, forKey: .sitesShown)
        try file.encode(sites, forKey: .sites)
        try file.encode(chosen, forKey: .chosen)
    }
}
