import Foundation
import Testing

@testable import SelancarCore

/// Nothing in the windows has a color or a symbol that a theme cannot change, except what means something.
@Suite struct FixedColorTests {
    /// Files that may, with the reason.
    private static let allowed = [
        "Shell/Theme.swift": "the names of all colors, with those that mean something",
        "Shell/ThemeColor.swift": "the ground of an open tab in the standard look",
        "App/StatusIcon.swift": "macOS colors the icon in the menu bar",
        "AI/BrowserHands+Files.swift": "a printed page is black on white",
        "Look/OwnPictures.swift": "a picture without a ground gets white paper",
        "Look/AppIcon.swift": "the shadow below the icon",
        "Look/PictureGround.swift": "black in a mask is what stays",
        "Start/InputTextView.swift": "black in a mask is what stays",
        "Assistant/LightText.swift": "black in a mask is what stays",
        "Profiles/Blocking.swift": "the window about the app is one of macOS",
        "Replay/BrowserHands+Replay.swift": "what covers a password in a saved picture is the same in every theme",
        "Reader/Readability.swift": "a library, and the number is the last sign of Unicode",
    ]
    private static let app = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Sources/Selancar")

    private func lines(_ body: (_ file: String, _ number: Int, _ line: String) -> Void) throws {
        let files = try #require(FileManager.default.enumerator(at: Self.app, includingPropertiesForKeys: nil))
        var count = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            let name = String(file.standardizedFileURL.path.dropFirst(Self.app.standardizedFileURL.path.count + 1))
            // Measurements and their pretend pages are never seen by a person.
            guard !name.hasPrefix("Development/") else { continue }
            count += 1
            for (number, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated()
            where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { body(name, number + 1, line) }
        }
        #expect(count > 100, "The files of the app were not found")
    }

    @Test func `no view writes a color itself`() throws {
        let fixed =
            /(Color|NSColor|CGColor)\((gray|red|white|hue|displayP3)|0x[0-9A-Fa-f]{6}\b|(NSColor|CGColor|Color)\.(white|black|red|green|blue|yellow|orange|purple|pink|gray|grey|brown|teal|indigo|mint|cyan|primary|secondary|accentColor|labelColor|textColor|secondaryLabelColor|controlAccentColor|windowBackgroundColor|controlBackgroundColor|textBackgroundColor|separatorColor)\b|(foregroundStyle|foregroundColor|fill|tint|background|stroke|strokeBorder|setFillColor)\(\.(white|black|red|green|blue|yellow|orange|purple|pink|gray|brown|primary|secondary|tertiary|quaternary)\b/
        try lines { file, number, line in
            if Self.allowed[file] == nil, line.contains(fixed) { Issue.record("\(file):\(number) \(line)") }
        }
    }

    @Test func `every symbol follows the set of the theme, except the one of safety`() throws {
        try lines { file, number, line in
            guard line.contains("Image(systemName:") || line.contains("systemImage:"), file != "Shell/Typeface.swift" else {
                return
            }
            if !line.contains("checkmark.shield.fill") { Issue.record("\(file):\(number) \(line)") }
        }
    }

    @Test func `every color of a surface comes from the theme, and black and white stay for what lies on the accent`() {
        // Their job is to be the same everywhere.
        let same: Set<Palette.Role> = [.shadow, .veil, .knobOff, .onAccent, .strongEdge, .floatingEdge, .iconTile]
        for theme in ReadyTheme.allCases where theme != .selancar {
            for role in Palette.Role.allCases where !same.contains(role) {
                let (own, standard) = (theme.palette[role], Palette.selancar[role])
                #expect(own.light != standard.light || own.dark != standard.dark, "\(theme.name): \(role)")
            }
        }
    }
}
