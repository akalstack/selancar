import AppKit
import SelancarCore
import Testing

@testable import Selancar

extension AppTests {
    /// The name of a tab looks the same whatever happens to it. Only what lies behind it changes.
    @Suite struct TabNameTests: MotionRoom {
        let shell: ShellModel
        let window: BrowserWindow
        init() { (shell, window) = Self.room() }

        /// Where the words of a tab are, from the top left of the window.
        private func place(_ id: TabID) throws -> CGRect {
            let tabs = window.stage.tabs, frames = TabArea.arrangement(for: shell).frames(store.outline)
            let frame = try #require(frames.tabs[id]).offsetBy(dx: tabs.frame.minX, dy: tabs.frame.minY)
            // Beside the icon, and before what comes at the end.
            return CGRect(x: frame.minX + 34, y: frame.minY + 4, width: frame.width - 66, height: frame.height - 8)
        }

        /// How strong each pixel of the words is: 0 is what lies behind them, 1 the ink.
        private func ink(of id: TabID) async throws -> [Double] {
            await window.rest()
            let picture = try #require(Camera.picture(of: window.windowNumber)), place = try place(id)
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
        func `the name of a tab stays the same below the pointer, when it is chosen and when it is pressed`(
            _ layout: TabLayout, _ side: NSAppearance.Name
        ) async throws {
            shell.look.set(layout)
            window.appearance = NSAppearance(named: side)
            let first = await page("a-reef-with-a-long-name-that-has-to-end-somewhere"), second = await page("bay")
            store.select(second, from: .keyboard)
            let pointer = RealPointer(in: window)
            await pointer.move(to: nil)
            let plain = try await ink(of: first), middle = try place(first)
            #expect(plain.contains { $0 > 0.5 }, "there are words")
            func check(_ what: Comment) async throws {
                let now = try await ink(of: first)
                try #require(now.count == plain.count)
                let far = zip(now, plain).map { abs($0 - $1) }.max() ?? 0
                #expect(far < 0.12, what)
            }
            await pointer.move(to: CGPoint(x: middle.midX, y: middle.midY))
            try await check("below the pointer")
            store.select(first, from: .pointer)
            try await check("chosen, below the pointer")
            await pointer.move(to: nil)
            try await check("chosen")
            store.selection.toggle(try #require(store.outline.row(of: second)), in: store.outline, active: first)
            try await check("selected with another one")
        }
    }
}
