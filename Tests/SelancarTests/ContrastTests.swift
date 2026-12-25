import AppKit
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

/// Text needs 4.5 to 1 against what is behind it, controls and marks 3 to 1. Worked out from the colors themselves, in
/// both themes, also on glass that lies over a black and over a white page.
@Suite(.serialized) struct ContrastTests {
    private struct RGB {
        var r, g, b: Double
        static let black = RGB(r: 0, g: 0, b: 0), white = RGB(r: 1, g: 1, b: 1)

        func under(_ color: NSColor) -> RGB {
            let a = color.alphaComponent
            return RGB(
                r: color.redComponent * a + r * (1 - a), g: color.greenComponent * a + g * (1 - a),
                b: color.blueComponent * a + b * (1 - a))
        }

        var luminance: Double {
            func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }

        func contrast(to other: RGB) -> Double {
            let a = luminance, b = other.luminance
            return (max(a, b) + 0.05) / (min(a, b) + 0.05)
        }
    }

    /// Everything that text lies on, by name.
    private func grounds(_ on: (ThemeColor) -> NSColor) -> [(String, RGB)] {
        func over(_ base: RGB, _ colors: ThemeColor...) -> RGB { colors.reduce(base) { $0.under(on($1)) } }
        let page = over(.black, Theme.surface), panel = over(.black, Theme.panel), frame = over(.black, Theme.chrome)
        let input = over(.black, Theme.input)
        let bright = over(.white, Theme.glassTint, Theme.glassCover), dark = over(.black, Theme.glassTint, Theme.glassCover)
        return [
            ("page", page), ("panel", panel), ("frame", frame), ("input", input), ("glass over white", bright),
            ("glass over black", dark), ("open tab", over(bright, Theme.highlight)), ("bubble", over(page, Theme.bubble)),
            ("address bar", over(frame, Theme.bar)), ("address bar, pointed at", over(frame, Theme.barHover)),
            ("field on a panel", over(panel, Theme.field)), ("field on a page", over(page, Theme.field)),
            ("field on the input", over(input, Theme.field)),
            ("row pointed at", over(input, Theme.hover)), ("tab pointed at over white", over(bright, Theme.hover)),
            ("tab pointed at over black", over(dark, Theme.hover)), ("selected tab", over(bright, Theme.selected)),
            ("selected tab over black", over(dark, Theme.selected)),
        ]
            + TabGroup.Color.allCases.flatMap { color in
                [("white", bright), ("black", dark)].flatMap { name, glass in
                    // As strong as it is where the first tab begins, on the tallest screen.
                    let layout = ShellLayout(
                        window: CGSize(width: 1200, height: 2000), isSidebarOpen: true, isAssistantOpen: false)
                    let below = layout.tabArea(contentWidth: 0).minY - layout.sidebar.minY + ProfileGlow.rise
                    let distance = below / (ProfileGlow.reach(in: layout.sidebar.height) + ProfileGlow.rise)
                    let glow = Theme.glow(of: color).opacity(ProfileGlow.strength(at: distance))
                    let bar = Theme.glow(of: color).opacity(ProfileGlow.inBar)
                    return [
                        ("the \(color) glow over \(name)", over(glass, glow)),
                        ("the \(color) glow in the bar", over(frame, bar)),
                        ("open tab of a \(color) profile", over(.black, Theme.highlight(of: color))),
                    ]
                }
            }
            + [("selected tab in the glow of a profile", over(.black, Theme.panel, Theme.selected))]
    }

    @Test(arguments: [false, true], [false, true])
    func `everything can be read`(isDark: Bool, isStrong: Bool) {
        DisplayNeeds.shared.ask(for: isStrong ? [.contrast] : [])
        defer { DisplayNeeds.shared.ask(for: []) }
        let appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)!
        func on(_ color: ThemeColor) -> NSColor {
            var found = NSColor.clear
            appearance.performAsCurrentDrawingAppearance { found = color.ns(.standard).usingColorSpace(.sRGB)! }
            return found
        }
        let text = isStrong ? 7.0 : 4.5
        for (name, ground) in grounds(on) {
            func check(_ what: String, _ color: ThemeColor, opacity: Double = 1, _ least: Double) {
                let color = on(color)
                let ratio = ground.contrast(to: ground.under(color.withAlphaComponent(color.alphaComponent * opacity)))
                #expect(
                    ratio >= least, "\(what) on \(name): \((ratio * 100).rounded() / 100), dark \(isDark), strong \(isStrong)")
            }
            // Settings, setup and the panel have switches, the list of tabs has groups.
            let hasSwitches = ["page", "panel", "input", "field on a panel", "field on the input"].contains(name)
            let isSelected = name.hasPrefix("selected")
            check("text", Theme.ink, text)
            check("a tab that is not open", Theme.ink, opacity: Theme.presence(0.78), 4.5)
            check("a sleeping tab", Theme.ink, opacity: Theme.presence(0.66), 4.5)
            check("quiet text", Theme.quiet, isStrong && !isSelected ? 5.5 : 4.5)
            check("accent text", Theme.accent, 4.5)
            check("a warning", Theme.warning, 4.5)
            if ["field on a panel", "field on a page"].contains(name) {
                for tint in CodeReader.Tint.allCases { check("\(tint) in code", Theme.code(tint), 4.5) }
            }
            if hasSwitches {
                check("a switch that is on", Theme.switchOn, 3)
                check("a switch that is off", Theme.switchOff, 3)
            }
            for color in [TabGroup.Color.blue, .teal, .green, .yellow, .orange, .pink, .purple, .grey] {
                check("the \(color) group", Theme.group(color), 3)
            }
        }
        let accent = RGB.black.under(on(Theme.accent))
        #expect(accent.contrast(to: accent.under(on(Theme.onAccent))) >= 4.5, "text on the main button")
        for name in ["page", "glass over white"] {
            let ground = grounds(on).first { $0.0 == name }!.1
            #expect(ground.contrast(to: ground.under(on(Theme.logoLowerFlat))) >= 3, "the mark of the app on \(name)")
        }
    }

    /// The circle of the send button while nothing is typed, and rows on a card, lie on the input, the page and the panel.
    @Test func `a quiet ground can be seen on everything it lies on, in every theme`() {
        let themes = ReadyTheme.allCases.map { ($0.name, $0.palette) } + [("a private window", Look.privatePalette)]
        for (name, palette) in themes {
            for side in Side.allCases {
                for (place, color) in [("input", Theme.input), ("page", Theme.surface), ("panel", Theme.panel)] {
                    let below = color.shade(palette, side)
                    let above = Theme.field.shade(palette, side).over(below)
                    let step = SeenColor(above).lightness - SeenColor(below).lightness
                    // Lighter in the dark and darker in the light, and never so strong that it looks ready to be pressed.
                    let seen = side.isDark ? step : -step
                    #expect(seen >= 0.03 && seen < (side.isStrong ? 0.16 : 0.12), "\(name), \(place), \(side): \(step)")
                }
            }
        }
    }

    /// AppKit and SwiftUI work colors out on other threads while they draw.
    @Test func `colors are right on every thread`() async throws {
        defer { DisplayNeeds.shared.ask(for: []) }
        let color = Theme.quiet.ns(.standard)
        for (needs, expected) in [(Set<DisplayNeeds.Need>(), 0x4E5A70), ([.contrast], 0x36425A)] {
            DisplayNeeds.shared.ask(for: needs)
            let found = await Task.detached { () -> [Int] in
                var found: [Int] = []
                NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
                    guard let color = color.usingColorSpace(.sRGB) else { return }
                    found = [color.redComponent, color.greenComponent, color.blueComponent].map { Int(($0 * 255).rounded()) }
                }
                return found
            }.value
            #expect(found == [expected >> 16, expected >> 8 & 0xFF, expected & 0xFF])
        }
    }
}

extension AppTests {
    @Suite struct ContrastSwitchTests {
        /// Without this a view would keep its old color until something else changes in it.
        @Test func `text gets stronger at once when Increase Contrast is switched on`() async throws {
            let window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 40, height: 40), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            // As the app does it when it starts.
            let (before, changed) = (NSApp.appearance, DisplayNeeds.shared.changed)
            Appearance.light.apply()
            let view = NSHostingView(rootView: Rectangle().fill(Theme.quiet).frame(width: 40, height: 40))
            window.contentView = view
            window.orderFrontRegardless()
            defer {
                DisplayNeeds.shared.ask(for: [])
                NSApp.appearance = before
                DisplayNeeds.shared.changed = changed
                window.close()
            }
            func shown() -> CGFloat {
                guard let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return 0 }
                view.cacheDisplay(in: view.bounds, to: picture)
                return picture.colorAt(x: 20, y: 20)?.usingColorSpace(.sRGB)?.redComponent ?? 0
            }
            try await until("the first picture") { shown() > 0 }
            let usual = shown()
            DisplayNeeds.shared.ask(for: [.contrast])
            try await until("a darker text", sees: { (usual, shown()) }) { shown() < usual - 0.05 }
            DisplayNeeds.shared.ask(for: [])
            try await until("the usual text again", sees: { (usual, shown()) }) { abs(shown() - usual) < 0.02 }
        }
    }
}
