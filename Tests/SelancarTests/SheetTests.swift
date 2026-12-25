import AppKit
import SelancarEngine
import Testing

@testable import Selancar

private final class SheetBlank: BlankPage, @MainActor SheetPage {
    var answers: [PageSheet.Answer] = []
    func reply(_ answer: PageSheet.Answer, to sheet: UInt64) { answers.append(answer) }
}

extension AppTests {
    /// Signing in with a passkey and the choice of a device.
    @Suite struct SheetTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let page = SheetBlank()
        private let model: PageModel

        init() async throws {
            (shell, window) = testWindow()
            shell.store.open(try #require(URL(string: "https://example.com/in")), from: .keyboard)
            await window.rest()
            model = PageModel(engine: page)
        }

        private func sheet(_ json: String) throws -> PageSheet {
            try JSONDecoder().decode(PageSheet.self, from: Data(json.utf8))
        }

        @Test func `the engine's words are read, also when most are missing`() throws {
            let choice = try sheet(
                #"{"kind":"passkey","title":"Use a passkey","rows":[{"title":"Phone","detail":"","kind":"phone"}],"cancel":"Cancel"}"#
            )
            #expect(choice.rows.first?.kind == .phone && choice.accept == nil)
            let device = try sheet(#"{"kind":"device","title":"Connect","rows":[],"problem":"bluetoothOff"}"#)
            #expect(SheetCard.detail(device).contains("Bluetooth is off"))
        }

        @Test func `an answer to a question that is gone reaches nobody`() throws {
            shell.take(.sheet(1, PageSheet(kind: .device, title: "One")), of: model)
            let old = try #require(model.sheet)
            shell.take(.sheet(2, PageSheet(kind: .device, title: "Two")), of: model)
            shell.answer(old, of: model, .row(0))
            #expect(page.answers.isEmpty)
            shell.take(.sheetClosed(1), of: model)
            #expect(model.sheet?.id == 2, "the end of the old one does not end the new one")
            shell.answer(try #require(model.sheet), of: model, .row(0))
            #expect(page.answers == [.row(0)])
            shell.take(.sheetClosed(2), of: model)
            #expect(model.sheet == nil)
        }

        @Test func `a passkey that stays on this Mac says so`() {
            var shown = PageSheet(kind: .passkey, title: "Create a passkey")
            #expect(!SheetCard.detail(shown).contains("Kept on this Mac"))
            shown.staysHere = true
            #expect(SheetCard.detail(shown).contains("Kept on this Mac"))
        }

        @Test func `the card is there for the page in view, and not while macOS asks`() async throws {
            let shown = try #require(shell.store.activePage)
            var sheet = PageSheet(kind: .passkey, title: "Use a passkey")
            shell.take(.sheet(3, sheet), of: shown)
            await window.rest()
            #expect(shell.sheetInView?.sheet.id == 3)
            #expect(PageTools.frame(in: shell.layout(in: CGSize(width: 1200, height: 800)), shell: shell).height > 0)
            sheet.isElsewhere = true
            shell.take(.sheet(3, sheet), of: shown)
            #expect(shell.sheetInView == nil)
        }
    }
}
