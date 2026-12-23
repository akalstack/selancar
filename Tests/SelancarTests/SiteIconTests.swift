import AppKit
import SelancarCore
import SelancarEngine
import SelancarWebKit
import Testing

@testable import Selancar

extension AppTests {
    /// Which icon of a site is shown, and whether it can be seen.
    @Suite struct SiteIconTests {
        private func best(_ links: IconLink...) -> [String] { IconLink.best(links).map(\.address) }

        @Test func `the icon that is sharp at 16 points comes first`() {
            #expect(
                best(
                    IconLink(address: "16", sizes: "16x16"), IconLink(address: "512", sizes: "512x512"),
                    IconLink(address: "unknown"), IconLink(address: "32", sizes: "32x32"),
                    IconLink(address: "drawn", sizes: "any", type: "image/svg+xml"),
                    IconLink(address: "192", sizes: "192x192"))
                    == ["32", "drawn", "192", "512", "unknown", "16"])
            #expect(
                best(IconLink(address: "small", sizes: "16x16"), IconLink(address: "both", sizes: "16x16 32x32")).first == "both")
            #expect(best(IconLink(address: "a"), IconLink(address: "b")) == ["a", "b"], "as the page has them")
        }

        @Test func `an icon for the other look is left out, and one for a phone comes last`() {
            #expect(
                best(
                    IconLink(address: "light", sizes: "32x32", fits: false), IconLink(address: "any", sizes: "32x32"),
                    IconLink(address: "dark", sizes: "16x16", fits: true)) == ["dark", "any"])
            #expect(best(IconLink(address: "only", fits: false)) == ["only"], "better than none")
            #expect(
                best(IconLink(address: "phone", sizes: "180x180", isForPhone: true), IconLink(address: "16", sizes: "16x16"))
                    == ["16", "phone"])
        }

        private func icon(_ color: NSColor, on ground: NSColor? = nil) -> NSImage {
            NSImage(size: CGSize(width: 32, height: 32), flipped: false) { frame in
                ground?.setFill()
                if ground != nil { frame.fill() }
                color.setFill()
                NSBezierPath(ovalIn: frame.insetBy(dx: 5, dy: 5)).fill()
                return true
            }
        }

        @Test func `only an icon that cannot be seen gets a tile`() {
            let black = icon(NSColor(srgbRed: 0.09, green: 0.1, blue: 0.12, alpha: 1)), white = icon(.white)
            #expect(Vanishing.of(black, isDark: true) && !Vanishing.of(black, isDark: false))
            #expect(Vanishing.of(white, isDark: false) && !Vanishing.of(white, isDark: true))
            for seen in [icon(.systemBlue), icon(.systemRed), icon(.black, on: .white), icon(.white, on: .black)] {
                #expect(!Vanishing.of(seen, isDark: true) && !Vanishing.of(seen, isDark: false))
            }
        }

        @Test func `a page changes its icon with the look of the window`() async throws {
            let (shell, window) = testWindow(engine: WebKitEngine())
            func square(_ color: String) -> String {
                "data:image/svg+xml,<svg xmlns='http://www.w3.org/2000/svg' width='32' height='32'><rect width='32' height='32' fill='\(color)'/></svg>"
            }
            window.appearance = NSAppearance(named: .aqua)
            let tab = shell.store.open(PretendAI.shared.pages.appending(path: "waves"), from: .keyboard)
            try await until("the page") { shell.store.models[tab]?.page?.engine.state.isLoading == false }
            let page = try #require(shell.store.models[tab]?.page)
            _ = try await (page.engine as? any PageActions)?.run(
                """
                for (const old of document.querySelectorAll('link[rel~=icon]')) old.remove();
                for (const [look, href] of [['light', light], ['dark', dark]]) {
                  const link = document.createElement('link');
                  link.rel = 'icon'; link.media = `(prefers-color-scheme: ${look})`; link.href = href;
                  document.head.append(link);
                }
                return ''
                """, ["light": square("red"), "dark": square("lime")])
            func color() -> NSColor? {
                page.favicon?.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap {
                    NSBitmapImageRep(cgImage: $0).colorAt(x: 8, y: 8)?.usingColorSpace(.sRGB)
                }
            }
            try await until("the light icon", sees: { color() as Any }) { color().map { $0.redComponent > 0.8 } == true }
            window.appearance = NSAppearance(named: .darkAqua)
            try await until("the dark icon", sees: { color() as Any }) { color().map { $0.greenComponent > 0.8 } == true }
        }
    }
}
