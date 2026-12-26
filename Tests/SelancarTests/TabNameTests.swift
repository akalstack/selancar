import AppKit
import SelancarCore
import Testing

@testable import Selancar

extension AppTests {
    /// The letters of a tab look the same whatever happens to it. What lies behind them changes, and the end of a long name
    /// makes room for the cross.
    @Suite struct TabNameTests: MotionRoom {
        let shell: ShellModel
        let window: BrowserWindow
        init() { (shell, window) = Self.room() }

        @Test func `the place for pinned tabs is shown until the first one, or until it is closed for good`() async throws {
            shell.look.set(TabLayout.vertical)
            _ = await page("reef")
            let id = await page("bay")
            func tile() -> CGRect? {
                (TabArea.arrangement(for: shell) as? VerticalTabArrangement)?.pinPlace(store.outline, held: [])?.tile
            }
            #expect(tile() != nil && !shell.look.knowsPins)
            store.setPinned(true, [id], from: .keyboard)
            try await until("the hint has done its work") { shell.look.knowsPins }
            store.setPinned(false, [id], from: .keyboard)
            #expect(tile() == nil, "it does not come back")
        }

        /// Where the words of a tab are, from the top left of the window.
        private func place(_ id: TabID) throws -> CGRect {
            let tabs = window.stage.tabs, frames = TabArea.arrangement(for: shell).frames(store.outline)
            let frame = try #require(frames.tabs[id]).offsetBy(dx: tabs.frame.minX, dy: tabs.frame.minY)
            // Beside the icon, and before the part that makes room.
            return CGRect(x: frame.minX + 34, y: frame.minY + 4, width: frame.width - 34 - 48, height: frame.height - 8)
        }

        /// The last letters before the cross.
        private func end(_ id: TabID) throws -> CGRect {
            let place = try place(id)
            return CGRect(x: place.maxX + 8, y: place.minY, width: 11, height: place.height)
        }

        /// How strong each pixel of the words is: 0 is what lies behind them, 1 the ink.
        private func ink(_ place: CGRect) async throws -> [Double] {
            await window.rest()
            let picture = try #require(Camera.picture(of: window.windowNumber))
            let scale = CGFloat(picture.width) / window.frame.width
            let part = try #require(
                picture.cropping(
                    to: CGRect(
                        x: place.minX * scale, y: place.minY * scale, width: place.width * scale, height: place.height * scale)))
            var bytes = [UInt8](repeating: 0, count: part.width * part.height)
            let paper = try #require(
                CGContext(
                    data: &bytes, width: part.width, height: part.height, bitsPerComponent: 8, bytesPerRow: part.width,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            paper.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
            let ground = Double(bytes[0]), isDark = ground < 128
            let full = isDark ? 255 - ground : ground
            return bytes.map { abs(Double($0) - ground) / full }
        }

        @Test(arguments: TabLayout.allCases, [NSAppearance.Name.aqua, .darkAqua])
        func `a name uses the whole tab, and only its end makes room for the cross`(
            _ layout: TabLayout, _ side: NSAppearance.Name
        ) async throws {
            shell.look.set(layout)
            // On the color of a page the open one may need light letters instead of dark ones.
            shell.look.setTakesPageColor(false)
            defer { shell.look.setTakesPageColor(true) }
            window.appearance = NSAppearance(named: side)
            let first = await page("reef"), second = await page("bay")
            (store.models[first]?.page?.engine as? BlankPage)?.rename(String(repeating: "HMHMHMHM", count: 12))
            store.select(second, from: .keyboard)
            let pointer = RealPointer(in: window)
            await pointer.move(to: nil)
            let middle = try place(first)
            // A slow Mac shows them a while after the window has come to rest.
            var plain: [Double] = []
            try await until("words, as macOS shows them") {
                plain = (try? await ink(middle)) ?? []
                return plain.contains { $0 > 0.5 }
            }
            let end = try end(first), whole = try await ink(end).reduce(0, +)
            #expect(whole > 1, "a long name goes on to the end of the tab")
            func check(_ what: Comment, makesRoom: Bool) async throws {
                let rest = try await ink(end).reduce(0, +)
                #expect(makesRoom ? rest < whole * 0.6 : rest > whole * 0.9, "\(what): \(rest) of \(whole)")
                let now = try await ink(middle)
                try #require(now.count == plain.count)
                let far = zip(now, plain).map { abs($0 - $1) }.max() ?? 0
                #expect(far < 0.12, what)
            }
            await pointer.move(to: CGPoint(x: middle.midX, y: middle.midY))
            try await check("below the pointer", makesRoom: true)
            store.select(first, from: .pointer)
            try await check("chosen, below the pointer", makesRoom: true)
            await pointer.move(to: nil)
            try await check("chosen", makesRoom: layout == .horizontal)
            store.selection.toggle(try #require(store.outline.row(of: second)), in: store.outline, active: first)
            try await check("selected with another one", makesRoom: layout == .horizontal)
        }
    }

    /// The bar above a page has the color of the page's upper edge.
    @Suite struct PageColorOnBarTests: MotionRoom {
        let shell: ShellModel
        let window: BrowserWindow
        init() { (shell, window) = Self.room() }

        private func color(of id: TabID) throws -> Shade {
            try #require(shell.store.models[id]?.page?.engine.ground.map { ThemeColor($0).shade(.selancar, Side(isDark: false)) })
        }
        private func isNear(_ one: Shade?, _ other: Shade) -> Bool {
            guard let one else { return false }
            return max(abs(one.red - other.red), abs(one.green - other.green), abs(one.blue - other.blue)) < 0.04
        }

        @Test func `it comes with the page, goes with it, and can be turned off`() async throws {
            shell.look.set(TabLayout.vertical)
            shell.look.setTakesPageColor(true)
            let reef = await page("reef"), reefColor = try color(of: reef)
            try await until("the color of the page") { isNear(shell.toolbarTint, reefColor) }
            let bay = await page("bay"), bayColor = try color(of: bay)
            try await until("the color of the other one") { isNear(shell.toolbarTint, bayColor) }

            store.select(reef, from: .keyboard)
            await window.rest()
            #expect(isNear(shell.toolbarTint, reefColor), "it is known already")

            _ = store.openNewTab(from: .keyboard)
            #expect(shell.toolbarTint == nil, "a new tab is Selancar's")
            store.select(reef, from: .keyboard)
            await window.rest()
            shell.openSettings()
            await window.rest()
            #expect(shell.toolbarTint == nil, "and so is Settings")
            store.select(reef, from: .keyboard)
            await window.rest()
            #expect(shell.toolbarTint != nil)

            shell.look.setTakesPageColor(false)
            #expect(shell.toolbarTint == nil)
            shell.look.setTakesPageColor(true)
            #expect(shell.toolbarTint != nil)
            shell.look.set(TabLayout.horizontal)
            #expect(isNear(shell.toolbarTint, reefColor), "tabs on top lie above the toolbar, so nothing is between the two")
            shell.look.set(TabLayout.vertical)
        }

        @Test func `side by side each bar has the color of its own page`() async throws {
            shell.look.set(TabLayout.vertical)
            let ids = [await page("reef"), await page("dune")]
            shell.openSideBySide(ids, from: .keyboard)
            for id in ids {
                let color = try color(of: id)
                try await until("the color of \(id)") {
                    window.stage.pages.host(of: id).map { isNear($0.pane.tint, color) } == true
                }
            }
            #expect(shell.toolbarTint == nil)
        }
    }
}
