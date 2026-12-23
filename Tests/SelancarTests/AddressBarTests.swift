import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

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
            /// Where the first letter begins, in points from the edge of the bar.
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
            // The name of the site, without the edge of what is selected.
            let columns = Int(34 * scale)..<Int(110 * scale), rows = Int(9 * scale)..<Int(25 * scale)
            let ground = columns.flatMap { x in rows.map { light(x, $0) } }.sorted()[columns.count * rows.count / 2]
            let ink = columns.map { x in rows.map { abs(light(x, $0) - ground) }.max() ?? 0 }
            let strongest = ink.max() ?? 0
            let first = ink.firstIndex { $0 > strongest * 0.55 } ?? 0
            return Look(
                text: strongest, start: Double(columns.lowerBound + first) / scale,
                ground: light(width - Int(90 * scale), height / 2))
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
            _ name: String, _ looks: [Look], ground: Bool = true, at place: SourceLocation = #_sourceLocation
        ) throws {
            let first = try #require(looks.first), last = try #require(looks.last)
            #expect(looks.count >= 8, "too few pictures to say anything", sourceLocation: place)
            #expect(min(first.text, last.text) > 0.3, "no text to look at", sourceLocation: place)
            let weakest = looks.map(\.text).min() ?? 0
            #expect(
                weakest > min(first.text, last.text) * 0.85, "\(name): the text fades to \(weakest)", sourceLocation: place)
            let starts = looks.map(\.start)
            #expect(
                (starts.max() ?? 0) - (starts.min() ?? 0) <= 1, "\(name): the text jumps between \(Set(starts))",
                sourceLocation: place)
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
            try check("opening", try await film { shell.openBar(.address, from: origin) })
            try check("closing", try await film { shell.closeBar(from: origin) })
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

        @Test func `"Not secure" stays where it is while the address is open, until something else is typed`() async throws {
            window.appearance = NSAppearance(named: .aqua)
            _ = shell.store.open(URL(string: "http://waves.example/tides")!, from: .keyboard)
            await window.rest()
            let bar = try #require(shell.stage as? StageView).layout.addressBar
            /// How much of the end of the bar has the color of a warning.
            func warning() throws -> Int {
                let picture = NSBitmapImageRep(cgImage: try #require(Camera.picture(of: window.windowNumber)))
                let scale = CGFloat(picture.pixelsWide) / window.frame.width
                var count = 0
                for x in Int((bar.maxX - 100) * scale)..<Int((bar.maxX - 8) * scale) {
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
