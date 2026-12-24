import SelancarAI
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

/// A theme from words. Nobody here has an AI that makes pictures, so the pretend one draws them with shapes.
extension AppTests {
    @Suite struct ThemeMakerTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let center: AICenter
        private let ai = PretendAI()
        private var look: ProfileLook { shell.space.look }
        private var maker: ThemeMaker { shell.space.maker }

        init() async throws {
            Preferences.useScratch()
            ThemeMaker.chosen = nil
            // Its pictures are files.
            let folder = FileManager.default.temporaryDirectory.appending(path: "selancar-maker-\(UUID().uuidString)")
            (shell, window) = testWindow(ai: .temporary(api: ai.api), folder: folder)
            center = try #require(shell.center)
            _ = try await center.open()
            await center.look()
        }

        private let drawing = ##"<svg viewBox="0 0 10 10"><rect width="10" height="10" fill="#223355"/></svg>"##
        private func wish(_ pictures: String...) -> Selancar.ThemeWish {
            .init(name: "Harbor", colors: ["#336699"], pictures: Dictionary(pictures.map { ($0, "A calm sea") }) { $1 })
        }

        @Test func `words become a theme at once, its pictures follow, and one Undo takes all of it back`() async throws {
            let before = look.look
            try await ai.will(
                .say(##"{"name": "Harbor", "color": "#336699", "corners": "square", "pictures": {"new_tab": "A calm sea"}}"##),
                .say(drawing))
            maker.make("A harbor", with: center)
            try await until("the picture") { maker.parts.map(\.state) == [.done] }
            #expect(look.look.colors == .own(Blend(Shade(0x336699))) && look.look.style.corners == 0 && maker.name == "Harbor")
            #expect(look.look.newTab.picture != nil && !maker.isAsking)
            look.undo()
            #expect(look.look == before && maker.parts.isEmpty)
            await shell.profile.end()
        }

        @Test func `two pictures are made at first, and the others wait to be asked for`() async throws {
            try await ai.will(.say(drawing), .say(drawing))
            maker.take(wish("new_tab", "sidebar", "chat", "bar"), with: center)
            try await until("two pictures") { maker.parts.filter { $0.state == .done }.count == 2 }
            #expect(maker.parts.map(\.state) == [.done, .done, .waiting, .waiting])
            try await ai.will(.say(drawing))
            maker.another(.place(.chat))
            try await until("the third") { maker.parts[2].state == .done }
            #expect(look.look.picture(at: .chat) != nil && look.look.picture(at: .bar) == nil)
            await shell.profile.end()
        }

        @Test func `an answer that is no drawing says so, and the rest of the theme stays`() async throws {
            try await ai.will(.say("I can't draw that."))
            maker.take(wish("new_tab"), with: center)
            try await until("the problem") { if case .failed = maker.parts.first?.state { true } else { false } }
            #expect(look.look.newTab.picture == nil && look.look.colors == .own(Blend(Shade(0x336699))))
            await shell.profile.end()
        }

        @Test func `after Undo a late picture changes nothing`() async throws {
            let before = look.look
            maker.take(wish("new_tab"), with: center)
            #expect(maker.isWorking)
            look.undo()
            await window.rest()
            #expect(look.look == before && !maker.isWorking)
            await shell.profile.end()
        }

        @Test func `a choice that is gone asks again and sends nothing`() async throws {
            ThemeMaker.chosen = .ai(.codex, connection: nil, model: nil)
            #expect(ThemeMaker.chosen == .ai(.codex, connection: nil, model: nil), "it is kept")
            let offers = ThemeMaker.offers(center)
            #expect(offers.map(\.painter) == [.drawing, .web] && offers.last?.note.contains("sent to Wikimedia Commons") == true)
        }

        @Test func `an AI in a chat makes one with Undo, and a private window keeps its look`() async throws {
            let hands = try #require(shell.center?.hands), before = look.look, known = Facts(targetSignedIn: false)
            let wish = SelancarAI.ThemeWish(
                name: "Harbor", colors: ["#336699"], direction: nil, amount: nil, font: nil, icons: "thin", corners: nil,
                pictures: [])
            let outcome = try await hands.perform("x", .makeTheme(wish: wish), known)
            #expect(look.look.colors == .own(Blend(Shade(0x336699))) && look.look.style.icons == .thin)
            #expect(outcome.undo != nil && outcome.note?.contains("#336699") == true)
            look.goBack(to: before)
            let nothing = SelancarAI.ThemeWish(
                name: nil, colors: ["red;"], direction: nil, amount: nil, font: nil, icons: nil, corners: nil, pictures: [])
            await #expect(throws: BrowserError.self) { try await hands.perform("x", .makeTheme(wish: nothing), known) }
            #expect(look.look == before)
            await shell.profile.end()
        }

        @Test func `another color, other letters, icons and corners need no AI`() {
            let before = look.look
            look.anotherColor()
            look.anotherFont()
            look.anotherIcons()
            look.anotherCorners()
            #expect(look.look.colors != before.colors && look.look.style.font != before.style.font)
            #expect(look.look.style.icons != before.style.icons && look.look.style.corners != before.style.corners)
            #expect(look.earlier.count == 4, "each is a step of its own")
        }

        @Test func `the panel has the field, and nothing about AI when AI is off`() async throws {
            let panel = ThemeMakerView(shell: shell).frame(width: 300).environment(shell.motion)
            let tree = await AccessibilityTree.checkWindow("Make your own", panel)
            #expect(tree.has("Button", "Make") && tree.has("Button", "Another color"), "\(tree)")
            shell.ai.set(.none)
            let off = await AccessibilityTree.checkWindow("Make your own, no AI", panel)
            #expect(!off.has("Button", "Make") && off.has("Button", "Another color"), "\(off)")
        }
    }
}
