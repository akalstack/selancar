import Foundation

/// Everything a theme changes at once, with a name. The sites somebody chose for the new tab and which parts of it are
/// shown belong to the person, and no theme touches them.
public struct BrowserTheme: Identifiable, Equatable, Sendable {
    /// Who made a picture that is not the person's own. Shown with the theme and kept in its file.
    public struct Credit: Hashable, Sendable, Codable {
        public var title: String, maker: String, license: String
        /// Where it was found, for reading only.
        public var address: String?

        public init(title: String, maker: String, license: String, address: String? = nil) {
            func short(_ text: String) -> String { String(text.filter { !$0.isNewline }.prefix(200)) }
            (self.title, self.maker, self.license) = (short(title), short(maker), short(license))
            self.address = address.map { String($0.prefix(500)) }
        }
    }

    public let id: String
    public private(set) var name: String
    public private(set) var maker: String
    public private(set) var line: String
    public private(set) var look: Look
    public private(set) var credits: [Credit] = []

    public static let mostName = 40

    public init(
        id: String = UUID().uuidString, name: String, maker: String = "", line: String = "", look: Look, credits: [Credit] = []
    ) {
        self.id = id
        self.name = Self.clean(name, Self.mostName)
        if self.name.isEmpty { self.name = say("My theme") }
        (self.maker, self.line) = (Self.clean(maker, 60), Self.clean(line, 160))
        (self.look, self.credits) = (look.asTheme, Array(credits.prefix(12)))
    }

    /// One line that cannot be mistaken for something else, such as by letters that change the direction.
    private static func clean(_ text: String, _ most: Int) -> String {
        let plain = text.unicodeScalars.filter {
            !$0.properties.isDefaultIgnorableCodePoint && $0.properties.generalCategory != .control
        }
        return String(String(String.UnicodeScalarView(plain)).trimmingCharacters(in: .whitespacesAndNewlines).prefix(most))
    }

    public func renamed(_ name: String) -> BrowserTheme {
        BrowserTheme(id: id, name: name, maker: maker, line: line, look: look, credits: credits)
    }
}

extension Look {
    /// Without what belongs to the person.
    fileprivate var asTheme: Look {
        var theme = self
        theme.newTab = NewTabLook()
        theme.newTab.background = newTab.background
        if newTab.background == .picture { theme.newTab.picture = newTab.picture }
        return theme
    }

    /// Looks like the theme and keeps what belongs to the person, also their own picture of the new tab for later.
    public func wearing(_ theme: BrowserTheme) -> Look {
        var look = theme.look
        let picture = look.newTab.picture ?? newTab.picture, background = look.newTab.background
        look.newTab = newTab
        (look.newTab.picture, look.newTab.background) = (picture, background)
        return look
    }

    public func isWearing(_ theme: BrowserTheme) -> Bool { asTheme == theme.look }

    /// The same look with files of other names. A picture without a new one is left out.
    public func withFiles(_ new: [String: PlacedPicture]) -> Look {
        func moved(_ old: PlacedPicture) -> PlacedPicture? {
            guard var picture = new[old.file] else { return nil }
            picture.place(scale: old.scale, x: old.x, y: old.y)
            return picture
        }
        func moved(_ old: ThemePicture) -> ThemePicture? {
            let dark = old.dark.flatMap { moved($0) as PlacedPicture? }
            guard let light = (moved(old.light) as PlacedPicture?) ?? dark else { return nil }
            return ThemePicture(light, dark: dark, opacity: old.chosenOpacity)
        }
        var look = self
        for place in PicturePlace.allCases {
            if let old = picture(at: place) { look.setPicture(moved(old), at: place) }
        }
        if newTab.background != .picture { look.newTab.picture = nil }
        look.figure = figure.flatMap { old in
            new[old.file].flatMap { ThemeFigure(file: $0.file, size: old.size) }.map {
                var figure = $0
                (figure.isInSidebar, figure.isOnNewTab) = (old.isInSidebar, old.isOnNewTab)
                return figure
            }
        }
        return look
    }
}

extension BrowserTheme: Codable {
    private enum Key: String, CodingKey { case id, name, maker, line, look, credits }

    public init(from decoder: any Decoder) throws {
        let file = try decoder.container(keyedBy: Key.self)
        self.init(
            id: (try? file.decode(String.self, forKey: .id)).map { String($0.prefix(60)) } ?? UUID().uuidString,
            name: (try? file.decode(String.self, forKey: .name)) ?? "",
            maker: (try? file.decode(String.self, forKey: .maker)) ?? "",
            line: (try? file.decode(String.self, forKey: .line)) ?? "", look: try file.decode(Look.self, forKey: .look),
            credits: ((try? file.decode([Credit].self, forKey: .credits)) ?? []).map {
                Credit(title: $0.title, maker: $0.maker, license: $0.license, address: $0.address)
            })
    }

    public func encode(to encoder: any Encoder) throws {
        var file = encoder.container(keyedBy: Key.self)
        try file.encode(id, forKey: .id)
        try file.encode(name, forKey: .name)
        try file.encode(maker, forKey: .maker)
        try file.encode(line, forKey: .line)
        try file.encode(look, forKey: .look)
        if !credits.isEmpty { try file.encode(credits, forKey: .credits) }
    }
}

/// A theme as one file to give to others: a list of values and its pictures. A font is only named in it, never copied.
/// Nothing in it can run, and an address in it is never opened.
public struct ThemeFile: Sendable {
    public enum Problem: Error, Equatable {
        case tooLarge, notATheme
        /// Made by a version that knows more.
        case tooNew

        public var words: String {
            switch self {
            case .tooLarge: say("This file is too large for a theme.")
            case .notATheme: say("This file isn't a theme for Selancar.")
            case .tooNew: say("This theme needs a newer version of Selancar.")
            }
        }
    }

    public static let ending = "selancartheme"
    public static let mostBytes = 60_000_000, mostPicture = 20_000_000, mostPictures = 9
    static let version = 1

    public let theme: BrowserTheme
    /// As they came. They still have to be made anew before anything draws them.
    public let pictures: [String: Data]

    public init(_ theme: BrowserTheme, pictures: [String: Data]) { (self.theme, self.pictures) = (theme, pictures) }

    private struct Content: Codable {
        var selancarTheme: Int
        var theme: BrowserTheme
        var pictures: [String: String]
    }

    public init(_ data: Data) throws(Problem) {
        guard data.count <= Self.mostBytes else { throw .tooLarge }
        struct Head: Decodable { let selancarTheme: Int }
        guard let head = try? JSONDecoder().decode(Head.self, from: data), head.selancarTheme > 0 else { throw .notATheme }
        guard head.selancarTheme <= Self.version else { throw .tooNew }
        guard let content = try? JSONDecoder().decode(Content.self, from: data) else { throw .notATheme }
        let wanted = content.theme.look.files
        guard wanted.count <= Self.mostPictures else { throw .tooLarge }
        var pictures: [String: Data] = [:]
        for (name, text) in content.pictures where wanted.contains(name) {
            guard text.utf8.count <= Self.mostPicture * 4 / 3 + 4 else { throw .tooLarge }
            pictures[name] = Data(base64Encoded: text)
        }
        // A name of its own, so it never takes the place of another theme.
        let theme = content.theme
        self.init(
            BrowserTheme(name: theme.name, maker: theme.maker, line: theme.line, look: theme.look, credits: theme.credits),
            pictures: pictures)
    }

    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(
            Content(selancarTheme: Self.version, theme: theme, pictures: pictures.mapValues { $0.base64EncodedString() }))
    }
}

/// The whole themes that come with Selancar. Their pictures are laid in the folder of the profile when somebody uses one.
extension ThemeScene {
    public var name: String {
        switch self {
        case .nightCity: say("Night City")
        case .cherryBlossom: say("Cherry Blossom")
        case .rainyDay: say("Rainy Day")
        case .arcade: say("Arcade")
        case .paper: say("Paper")
        case .deepSea: say("Deep Sea")
        }
    }

    public var line: String {
        switch self {
        case .nightCity: say("A skyline with a big moon")
        case .cherryBlossom: say("Spring, a mountain and falling petals")
        case .rainyDay: say("City lights behind a wet window")
        case .arcade: say("Pixels, neon and a low sun")
        case .paper: say("Warm paper and quiet lines")
        case .deepSea: say("Coral, small fish and soft light")
        }
    }

    /// The first says what is active. The others are those of the picture, so that what lies on it belongs to it.
    private var colors: [UInt32] {
        switch self {
        case .nightCity: [0xC04A9A, 0x5A4FC0, 0x4350B0]
        case .cherryBlossom: [0xC9447C, 0x8A62B4, 0x6E6CB8]
        case .rainyDay: [0x1F7F8C, 0x55788A]
        case .arcade: [0xA13BC4, 0x5F48C8]
        case .paper: [0xB4532C, 0x8E7448, 0x86734F]
        case .deepSea: [0x0E7C86, 0x1F6FA6]
        }
    }

    private var style: LookStyle {
        switch self {
        case .nightCity: LookStyle(font: .rounded, icons: .filled, corners: 1.1)
        case .cherryBlossom: LookStyle(font: .family("Quicksand"), icons: .thin, corners: 1.4)
        case .rainyDay: LookStyle(font: .family("Space Grotesk"), icons: .thin, corners: 0.9)
        case .arcade: LookStyle(font: .family("Pixelify Sans"), icons: .pixel, corners: 0.15)
        case .paper: LookStyle(font: .serif, icons: .standard, corners: 0.6)
        case .deepSea: LookStyle(font: .system, icons: .bold, corners: 1.25)
        }
    }

    /// - Parameter pictures: The painted ones for a place, light and dark.
    public func theme(_ pictures: [PicturePlace: ThemePicture] = [:]) -> BrowserTheme {
        var look = Look(colors: .own(Blend(colors.map { Shade($0) })))
        look.amount = 0.6
        look.style = style
        for (place, picture) in pictures { look.setPicture(picture, at: place) }
        return BrowserTheme(
            id: "selancar-" + rawValue, name: name, maker: "Selancar", line: line, look: look,
            credits: isPainted
                ? [.init(title: name, maker: "Antigravity", license: say("painted with AI for Selancar"))] : [])
    }

    /// The shape of a picture for a place, in points, for an AI that draws or paints one.
    public static func size(of place: PicturePlace) -> (width: Double, height: Double) {
        switch place {
        case .sidebar, .chat: (420, 1100)
        case .bar, .newTab: (1600, 1000)
        }
    }

    /// The bar is too low for a scene, and the chat stays quiet.
    public static let places: [PicturePlace] = [.sidebar, .newTab]
}
