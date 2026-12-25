/// How articles look in the reader view. One choice for all of them.
public struct ReaderLook: Equatable, Sendable, Codable {
    public enum Width: String, CaseIterable, Sendable, Codable {
        case narrow, medium, wide
        public var title: String {
            switch self {
            case .narrow: say("Narrow")
            case .medium: say("Medium")
            case .wide: say("Wide")
            }
        }
    }
    public enum Font: String, CaseIterable, Sendable, Codable { case sans, serif }
    public enum Colors: String, CaseIterable, Sendable, Codable { case theme, paper }

    /// The place in `sizes`.
    public var size = 2
    public var width = Width.medium
    public var font = Font.serif
    public var colors = Colors.theme

    public static let sizes = [15, 17, 19, 21, 24, 28, 32]

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        size = Self.known((try? values.decode(Int.self, forKey: .size)) ?? size)
        width = (try? values.decode(Width.self, forKey: .width)) ?? width
        font = (try? values.decode(Font.self, forKey: .font)) ?? font
        colors = (try? values.decode(Colors.self, forKey: .colors)) ?? colors
    }

    public var canGrow: Bool { size < Self.sizes.count - 1 }
    public var canShrink: Bool { size > 0 }
    public mutating func change(by steps: Int) { size = Self.known(size + steps) }
    private static func known(_ size: Int) -> Int { min(max(size, 0), sizes.count - 1) }

    /// The values the page of the reader draws with.
    public func values(_ palette: Palette) -> [String: String] {
        let isPaper = colors == .paper
        func color(_ role: Palette.Role, _ paper: Tone) -> String {
            let ground = isPaper ? Self.paperGround : palette[.pageLayer], tone = isPaper ? paper : palette[role]
            // What lies on the page is seen through in a theme, and has to be one solid color here.
            return "light-dark(\(Self.css(tone.light.over(ground.light))), \(Self.css(tone.dark.over(ground.dark))))"
        }
        return [
            "--ground": color(.pageLayer, Self.paperGround), "--ink": color(.ink, Tone(0x3A3024, 0xDCD2C2)),
            "--quiet": color(.quiet, Tone(0x6B5C48, 0xA89C89)), "--accent": color(.accent, Tone(0x8A4B14, 0xE0A66B)),
            "--line": color(.hairline, Tone(0xE0D5BF, 0x443C32)), "--field": color(.field, Tone(0xEDE3CF, 0x342D25)),
            "--selection": color(.selection, Tone(0xE2CFA6, 0x5A4A33)),
            "--size": "\(Self.sizes[size])px", "--width": width == .narrow ? "52ch" : width == .medium ? "66ch" : "88ch",
            "--font": font == .serif ? "ui-serif, 'New York', Georgia, serif" : "system-ui, sans-serif",
        ]
    }

    /// Warm paper is the same in every theme.
    private static let paperGround = Tone(0xF7F0E1, 0x26211B)

    private static func css(_ shade: Shade) -> String {
        let hex = String(shade.hex, radix: 16)
        return "#" + String(repeating: "0", count: 6 - hex.count) + hex
    }
}
