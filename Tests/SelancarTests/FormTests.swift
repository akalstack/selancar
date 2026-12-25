import AppKit
import SelancarEngine
import Testing

@testable import Selancar

private final class FormBlank: BlankPage, @MainActor FormPage {
    var answers: [FormQuestion.ID: Bool] = [:]
    func reply(_ yes: Bool, to question: FormQuestion.ID) { answers[question] = yes }
}

extension AppTests {
    /// The questions about addresses and cards.
    @Suite struct FormTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let page = FormBlank()
        private let model: PageModel

        init() async throws {
            (shell, window) = testWindow()
            shell.store.open(try #require(URL(string: "https://example.com/pay")), from: .keyboard)
            await window.rest()
            model = PageModel(engine: page)
        }

        private func question(_ id: UInt64, _ kind: FormQuestion.Kind) -> FormQuestion {
            FormQuestion(id: id, kind: kind, isUpdate: false, lines: ["Visa •••• 1111", "04/28"])
        }

        @Test func `an answer reaches the page once, and only for the question that is shown`() {
            shell.take(.asksForm(question(1, .card)), of: model)
            shell.take(.asksForm(question(2, .address)), of: model)
            shell.answer(question(1, .card), of: model, true)
            #expect(page.answers.isEmpty, "that one is gone")
            shell.answer(question(2, .address), of: model, false)
            shell.answer(question(2, .address), of: model, true)
            #expect(page.answers == [2: false])
            #expect(model.formQuestion == nil)
        }

        @Test func `a question nobody waits for goes away by itself`() {
            shell.take(.asksForm(question(3, .address)), of: model)
            shell.take(.formQuestionEnded(2), of: model)
            #expect(model.formQuestion?.id == 3)
            shell.take(.formQuestionEnded(3), of: model)
            #expect(model.formQuestion == nil && page.answers.isEmpty)
        }

        @Test func `the question lies over the page of its tab and says that no code is kept`() async throws {
            let shown = try #require(shell.store.activePage)
            shell.take(.asksForm(question(4, .card)), of: shown)
            await window.rest()
            #expect(shell.formQuestion?.question.id == 4)
            #expect(PageTools.frame(in: shell.layout(in: CGSize(width: 1200, height: 800)), shell: shell).height > 0)
            #expect(FormCard.detail(question(4, .card)).contains("never saved"))
        }

        @Test func `what is saved is named by what is there`() {
            var address = SavedAddress()
            (address.street, address.postal, address.city) = ("1 Harbor Road\nDoor 2", "92101", "San Diego")
            #expect(address.title == "1 Harbor Road, Door 2, 92101 San Diego")
            address.name = "Ann Reef"
            #expect(address.title == "Ann Reef")
        }
    }
}
