import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// Stands in for the engine of the system.
private final class PlayerEngine: BrowserEngine {
    final class Page: BlankPage { override var playsProtected: Bool { true } }
    func makePage() -> any PageEngine { Page() }
    func clearData(since time: Date?) async {}
    func clearData(ofSite site: String) async {}
}

/// The address bar is two views that hand over to each other. Nobody may see that: these look at pictures of the
/// window, one after the other, while it opens and closes.
extension AppTests {
    @Suite struct AddressBarTests {
        private let shell: ShellModel
        private let window: BrowserWindow

        init() {
            Preferences.useScratch()
            let motion = MotionSettings()
            motion.override(.full)
            shell = ShellModel(store: BrowserStore(engine: BlankEngine(), motion: motion), motion: motion)
            window = BrowserWindow(shell: shell)
            window.setContentSize(CGSize(width: 1200, height: 800))
            window.orderFrontRegardless()
        }

        /// What can be seen of the bar in one picture.
        private struct Look {
            /// How far the strongest part of the letters is from what they lie on, 0 to 1.
            var text = 0.0
            /// Where the icon begins, in points from the edge of the bar.
            var icon = 0.0
            /// Where the first letter begins, in points from the icon.
            var start = 0.0
            /// How light the bar is where nothing is written.
            var ground = 0.0
        }

        private func look(at bar: CGRect, in picture: CGImage) throws -> Look {
            let scale = CGFloat(picture.width) / window.frame.width
            let part = try #require(
                picture.cropping(to: bar.applying(CGAffineTransform(scaleX: scale, y: scale))))
            let width = part.width, height = part.height
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let paper = try #require(
                CGContext(
                    data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            paper.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height))
            func light(_ x: Int, _ y: Int) -> Double {
                let at = (y * width + x) * 4
                return (0.299 * Double(pixels[at]) + 0.587 * Double(pixels[at + 1]) + 0.114 * Double(pixels[at + 2])) / 255
            }
            let rows = Int(9 * scale)..<Int(25 * scale)
            func middle(_ columns: Range<Int>) -> Double {
                columns.flatMap { x in rows.map { light(x, $0) } }.sorted()[columns.count * rows.count / 2]
            }
            func ink(_ columns: Range<Int>, on ground: Double) -> [Double] {
                columns.map { x in rows.map { abs(light(x, $0) - ground) }.max() ?? 0 }
            }
            // Nothing is written before the icon.
            let left = Int(4 * scale), edge = middle(left..<Int(9 * scale))
            let icon = left + (ink(left..<width / 2 + left, on: edge).firstIndex { $0 > 0.12 } ?? 0)
            // The name of the site, without the edge of what is selected.
            let columns = icon + Int(23 * scale)..<icon + Int(98 * scale)
            let name = ink(columns, on: middle(columns)), strongest = name.max() ?? 0
            let first = name.firstIndex { $0 > strongest * 0.55 } ?? 0
            return Look(
                text: strongest, icon: Double(icon) / scale, start: Double(columns.lowerBound + first - icon) / scale,
                ground: edge)
        }

        /// Every picture from the moment before to the moment after, also when the bar is given back.
        private func film(_ move: () -> Void) async throws -> [Look] {
            let bar = try #require(shell.stage as? StageView).layout.addressBar
            let number = window.windowNumber
            // On a thread of its own, so that it neither waits for the movement nor holds it up.
            let camera = Task.detached {
                var pictures: [CGImage] = []
                let end = ContinuousClock.now + .milliseconds(1100)
                while ContinuousClock.now < end {
                    if let picture = Camera.picture(of: number) { pictures.append(picture) }
                    try? await Task.sleep(for: .milliseconds(8))
                }
                return pictures
            }
            try await Task.sleep(for: .milliseconds(100))
            move()
            let looks = try await camera.value.map { try look(at: bar, in: $0) }
            await window.rest()
            return looks
        }

        private func check(
            _ name: String, _ looks: [Look], ground: Bool = true, moves way: Double = 0,
            at place: SourceLocation = #_sourceLocation
        ) throws {
            let first = try #require(looks.first), last = try #require(looks.last)
            #expect(looks.count >= 8, "too few pictures to say anything", sourceLocation: place)
            #expect(min(first.text, last.text) > 0.3, "no text to look at", sourceLocation: place)
            let weakest = looks.map(\.text).min() ?? 0
            #expect(
                weakest > min(first.text, last.text) * 0.85, "\(name): the text fades to \(weakest)", sourceLocation: place)
            // Both edges it is measured between lie on whole pixels, so each can be one off on its way.
            let starts = looks.map(\.start), pixel = 1 / window.backingScaleFactor
            #expect(
                (starts.max() ?? 0) - (starts.min() ?? 0) <= 2 * pixel, "\(name): icon and name part: \(Set(starts))",
                sourceLocation: place)
            let icons = looks.map(\.icon)
            #expect(
                zip(icons, icons.dropFirst()).allSatisfy { way * ($1 - $0) >= (way == 0 ? -.infinity : -0.5) },
                "\(name): it goes back and forth: \(icons)", sourceLocation: place)
            if way == 0 {
                #expect((icons.max() ?? 0) - (icons.min() ?? 0) <= 1, "\(name): it moves: \(icons)", sourceLocation: place)
            } else {
                #expect(way * (last.icon - first.icon) > 50, "\(name): from \(first.icon) to \(last.icon)", sourceLocation: place)
                let between = icons.filter { abs($0 - first.icon) > 1 && abs($0 - last.icon) > 1 }
                #expect(!between.isEmpty, "\(name): it jumps: \(icons)", sourceLocation: place)
            }
            guard ground else { return }
            let range = (min(first.ground, last.ground) - 0.012)...(max(first.ground, last.ground) + 0.012)
            let grounds = looks.map(\.ground)
            #expect(
                grounds.allSatisfy(range.contains), "\(name): the background leaves \(range): \(grounds.prefix(20))",
                sourceLocation: place)
        }

        @Test(arguments: [Appearance.light, .dark], [ActionOrigin.pointer, .keyboard])
        func `opening and closing the address bar never weakens or moves its text or its background`(
            look: Appearance, origin: ActionOrigin
        ) async throws {
            window.appearance = NSAppearance(named: look == .dark ? .darkAqua : .aqua)
            _ = shell.store.open(URL(string: "https://www.waves.example/tides/today")!, from: .keyboard)
            await window.rest()
            try check("opening", try await film { shell.openBar(.address, from: origin) }, moves: -1)
            try check("closing", try await film { shell.closeBar(from: origin) }, moves: 1)
        }

        @Test func `the list of commands never empties the address below it`() async throws {
            _ = shell.store.open(URL(string: "https://waves.example/tides")!, from: .keyboard)
            await window.rest()
            // Turning back at once, it hardly covers anything.
            let looks = try await film {
                shell.openBar(.commands, from: .pointer)
                shell.closeBar(from: .pointer)
            }
            try check("the commands", looks, ground: false)
        }

        @Test func `"Not secure" goes with the name while the address opens, until something else is typed`() async throws {
            window.appearance = NSAppearance(named: .aqua)
            _ = shell.store.open(URL(string: "http://waves.example/tides")!, from: .keyboard)
            await window.rest()
            let bar = try #require(shell.stage as? StageView).layout.addressBar
            /// How much of the bar has the color of a warning.
            func warning() throws -> Int {
                let picture = NSBitmapImageRep(cgImage: try #require(Camera.picture(of: window.windowNumber)))
                let scale = CGFloat(picture.pixelsWide) / window.frame.width
                var count = 0
                for x in Int((bar.minX + 8) * scale)..<Int((bar.maxX - 8) * scale) {
                    for y in Int((bar.minY + 8) * scale)..<Int((bar.maxY - 8) * scale) {
                        guard let color = picture.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                        if color.redComponent > color.blueComponent + 0.25 { count += 1 }
                    }
                }
                return count
            }
            let closed = try warning()
            #expect(closed > 50, "it is there: \(closed)")
            shell.openBar(.address, from: .keyboard)
            await window.rest()
            let open = try warning()
            #expect(abs(open - closed) < closed / 4, "\(closed), then \(open)")
            shell.bar.text = "tides"
            await window.rest()
            #expect(try warning() == 0)
        }

        @Test func `the mark for protected playback goes with the icon and the name`() async throws {
            let (shell, window) = testWindow(engine: EnginePair(main: BlankEngine()) { PlayerEngine() })
            shell.motion.override(.full)
            let host = "waves.example", page = URL(string: "https://\(host)/tides")!
            let playback = try #require(shell.space.playback)
            try await until("the choices to be read") { playback.isReady }
            playback.choose(true, host)
            shell.store.open(page, from: .keyboard)
            for width in [2560.0, 1280, 760] {
                window.setContentSize(CGSize(width: width, height: 800))
                await window.rest()
                #expect(shell.showsPlaybackMark)
                let place = window.stage.addressHead.frame
                shell.openBar(.address, from: .pointer)
                #expect(shell.showsPlaybackMark, "opening alone does not take it away")
                #expect(window.stage.addressHead.frame.origin == place.origin, "it stays where it is at \(width)")
                await window.rest()
                shell.bar.text = "tides"
                #expect(!shell.showsPlaybackMark, "it belongs to the page, not to what is typed")
                shell.closeBar(from: .keyboard)
                await window.rest()
            }
        }

        private var stage: StageView { window.stage }

        private func open(_ address: String, titled title: String) async throws {
            _ = shell.store.open(try #require(URL(string: address)), from: .keyboard)
            try #require(shell.store.activePage?.engine as? BlankPage).rename(title)
            await window.rest()
        }

        /// Where the ink of the address is, in points from its left edge.
        private func ink() async throws -> [CGFloat] {
            await window.rest()
            let picture = try #require(Camera.picture(of: window.windowNumber)), bar = stage.layout.addressBar
            let scale = CGFloat(picture.width) / window.frame.width, width = Int(140 * scale), height = Int(16 * scale)
            // The domain, without the icon before it.
            let part = try #require(
                picture.cropping(
                    to: CGRect(
                        x: (bar.minX + shell.addressTextStart(in: bar.width)) * scale, y: (bar.midY - 8) * scale,
                        width: CGFloat(width), height: CGFloat(height))))
            var bytes = [UInt8](repeating: 0, count: width * height)
            let paper = try #require(
                CGContext(
                    data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            paper.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height))
            let ground = Int(bytes[0])
            return (0..<width).filter { x in (0..<height).contains { abs(Int(bytes[$0 * width + x]) - ground) > 60 } }
                .map { CGFloat($0) / scale }
        }

        @Test func `the domain stands right after the buttons, then the title, at every size and in both layouts`() async throws {
            try await open("https://waves.example/tides", titled: "Tides of today")
            func check(_ what: Comment) async {
                await window.rest()
                let bar = stage.layout.addressBar
                #expect(shell.addressWords(nil) == ("waves.example", "Tides of today"), what)
                #expect(bar.minX - stage.layout.navigation.maxX <= 16 && stage.addressHead.frame == bar, what)
                #expect(shell.siteButton(in: bar.width).midX == 20, "the icon is a button: \(what)")
            }
            for width in [760.0, 1280, 2560] {
                window.setContentSize(CGSize(width: width, height: 800))
                await check("\(width)")
            }
            window.setContentSize(CGSize(width: 1280, height: 800))
            shell.toggleAssistant(from: .keyboard)
            await check("with the AI panel")
            shell.toggleAssistant(from: .keyboard)
            shell.perform(.toggleTabLayout, from: .keyboard)
            await check("tabs on top")
        }

        @Test func `a click moves nothing: the domain stays, and the address takes the place of the title`() async throws {
            for width in [760.0, 1280, 2560] {
                window.setContentSize(CGSize(width: width, height: 800))
                try await open("http://waves.example/tides", titled: "Tides of today")
                shell.bar.isPointedAt = false
                let before = try await ink().prefix { $0 < AddressSite.width(of: "waves.example") }
                #expect(before.count > 60, "it is there")
                shell.openBar(.address, from: .pointer)
                let after = try await ink().prefix { $0 < AddressSite.width(of: "waves.example") }
                #expect(abs(before.count - after.count) < 8 && abs((before.first ?? 0) - (after.first ?? 9)) <= 0.5, "\(width)")
                shell.closeBar(from: .keyboard)
                await window.rest()
            }
        }

        @Test func `VoiceOver hears the domain, whether it is secure, then the title`() async throws {
            try await open("http://waves.example/tides", titled: "Tides of today")
            let bar = try #require(stage.subviews.compactMap { $0 as? AddressBarView }.first)
            #expect(bar.accessibilityValue() as? String == "waves.example, Not secure, Tides of today")
        }

        /// Each step is what the engine says, and the bar may not show it for a single picture.
        @Test func `the title of one site never stands beside the domain of the next`() async throws {
            let page = BlankPage(), model = PageModel(engine: page)
            func now() -> String {
                model.refresh()
                return "\(model.url?.siteName ?? "") / \(model.heading)"
            }
            page.state.url = URL(string: "https://waves.example/")
            page.state.title = "Waves"
            #expect(now() == "waves.example / Waves")
            // Asked for, then there, both still with the old title.
            page.state.isLoading = true
            page.state.url = URL(string: "https://bank.example/")
            #expect(now() == "bank.example / ")
            page.state.progress = 0.5
            #expect(now() == "bank.example / ")
            page.state.title = "Your bank"
            page.state.isLoading = false
            #expect(now() == "bank.example / Your bank")
            // The next page has none.
            page.state.isLoading = true
            page.state.url = URL(string: "https://quiet.example/")
            _ = now()
            page.state.title = ""
            page.state.isLoading = false
            #expect(now() == "quiet.example / ")
        }

        @Test func `a very long domain keeps its end, and the title gives way`() async throws {
            window.setContentSize(CGSize(width: 760, height: 600))
            let name = String(repeating: "waves", count: 12) + "." + String(repeating: "tides", count: 12)
            try await open("https://\(name).example/", titled: "Tides of today")
            let bar = stage.layout.addressBar
            #expect(shell.addressContent(in: bar.width) > bar.width)
            #expect(try await ink().count > 60)
            #expect(stage.addressHead.frame == bar)
        }

        @Test func `copied from the open bar, an address is whole again`() async throws {
            _ = shell.store.open(URL(string: "https://www.waves.example/tides?day=2")!, from: .keyboard)
            shell.openBar(.address, from: .keyboard)
            try await until("the text field", sees: { window.firstResponder ?? window }) {
                (window.firstResponder as? NSTextView)?.isFieldEditor == true
            }
            let editor = try #require(window.firstResponder as? NSTextView)
            #expect(editor.string == "waves.example/tides?day=2")
            #expect(editor.selectedRange() == NSRange(location: 0, length: 25), "all of it is selected")
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            func copy(_ range: NSRange) -> String? {
                editor.setSelectedRange(range)
                board.clearContents()
                guard editor.writeSelection(to: board, types: editor.writablePasteboardTypes) else { return nil }
                return board.string(forType: .string)
            }
            #expect(copy(NSRange(location: 0, length: 25)) == "https://www.waves.example/tides?day=2")
            #expect(copy(NSRange(location: 14, length: 5)) == "tides", "a part is only that part")

            // Another page of the same site keeps what is hidden, another site does not.
            shell.bar.text = "waves.example/storms"
            #expect(shell.barDestination == .open(URL(string: "https://www.waves.example/storms")!))
            shell.bar.text = "w"
            shell.bar.text = "waves.example/storms"
            #expect(shell.barDestination == .open(URL(string: "https://waves.example/storms")!), "it was typed anew")
        }
    }
}
