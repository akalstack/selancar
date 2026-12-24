import SelancarEngine
import SwiftUI

extension ShellModel {
    /// Whether to save an address or a card, for a page in view.
    var formQuestion: (page: PageModel, question: FormQuestion)? {
        guard view == .page else { return nil }
        let tabs = store.panes.isEmpty ? [store.activeID].compactMap { $0 } : store.panes
        return tabs.lazy.compactMap { [store] in store.models[$0]?.page }
            .compactMap { page in page.formQuestion.map { (page, $0) } }.first
    }

    func answer(_ question: FormQuestion, of page: PageModel, _ yes: Bool) {
        guard page.formQuestion?.id == question.id else { return }
        withAnimation(motion.morph(.entry)) { page.formQuestion = nil }
        (page.engine as? any FormPage)?.reply(yes, to: question.id)
    }
}

/// Asks before something is saved. Like the one for passwords, it takes no key that was meant for the page.
struct FormCard: View {
    let shell: ShellModel
    let page: PageModel
    let question: FormQuestion

    static func height(_ question: FormQuestion) -> CGFloat { PageCardSize.height(detail: detail(question), content: 0) }

    static func title(_ question: FormQuestion) -> String {
        switch question.kind {
        case .address: question.isUpdate ? "Update your address?" : "Save your address?"
        case .card: "Save this card?"
        }
    }

    static func detail(_ question: FormQuestion) -> String {
        let text = question.lines.joined(separator: ", ")
        return question.kind == .card ? "\(text). The code on the back is never saved" : text
    }

    var body: some View {
        PageCard(title: Self.title(question), detail: Self.detail(question), help: question.lines.joined(separator: "\n")) {
            PageCardSign(symbol: question.kind == .card ? "creditcard.fill" : "house.fill")
        } content: {
        } buttons: {
            Spacer(minLength: 0)
            Button("Not Now") { shell.answer(question, of: page, false) }.buttonStyle(.quiet)
            Button(question.isUpdate ? "Update" : "Save") { shell.answer(question, of: page, true) }.buttonStyle(.main)
        }
        .accessibilityLabel("\(Self.title(question)) \(Self.detail(question))")
    }
}
