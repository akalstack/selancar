import SelancarCore
import SelancarEngine
import SwiftUI

extension ShellModel {
    /// Whether to save a password, for a page in view. Others wait until their tab is looked at.
    var passwordQuestion: (page: PageModel, question: PasswordQuestion)? {
        guard view == .page else { return nil }
        let tabs = store.idsInView
        return tabs.lazy.compactMap { [store] in store.models[$0]?.page }
            .compactMap { page in page.passwordQuestion.map { (page, $0) } }.first
    }

    func take(_ event: PasswordEvent, of page: PageModel) {
        switch event {
        case .suggestions(let suggestions):
            guard page.suggestions != nil, suggestions == nil else {
                // It appears at once: the person is already in the field.
                page.suggestions = suggestions
                return
            }
            withAnimation(motion.fade) { page.suggestions = nil }
        case .selected(let index): page.suggestions?.selected = index
        case .asks(let question):
            withAnimation(motion.morph(.entry)) { page.passwordQuestion = question }
            announce(PasswordCard.text(question))
        case .questionEnded(let id):
            guard page.passwordQuestion?.id == id else { return }
            withAnimation(motion.morph(.entry)) { page.passwordQuestion = nil }
        case .asksForm(let question):
            withAnimation(motion.morph(.entry)) { page.formQuestion = question }
            announce("\(FormCard.title(question)) \(FormCard.detail(question))")
        case .formQuestionEnded(let id):
            guard page.formQuestion?.id == id else { return }
            withAnimation(motion.morph(.entry)) { page.formQuestion = nil }
        case .sheet(let id, let sheet): take(sheet, id: id, of: page)
        case .sheetClosed(let id):
            guard page.sheet?.id == id else { return }
            withAnimation(motion.morph(.entry)) { page.sheet = nil }
        case .field(let field): Task { await offerApple(field, on: page) }
        case .fieldLeft:
            page.appleOffer?.isLeft = true
            if page.suggestions?.isFromApple == true { withAnimation(motion.fade) { page.suggestions = nil } }
        case .sent(let sent): Task { await saveInApple(sent) }
        }
    }

    func answer(_ question: PasswordQuestion, of page: PageModel, _ answer: PasswordQuestion.Answer, username: String) {
        guard page.passwordQuestion?.id == question.id else { return }
        withAnimation(motion.morph(.entry)) { page.passwordQuestion = nil }
        (page.engine as? any PasswordPage)?.reply(answer, to: question.id, username: username)
    }
}

/// Names under the field the person is in. The keyboard stays in the page, which also moves the choice.
struct SuggestionList: View {
    let shell: ShellModel
    let page: PageModel
    let suggestions: PasswordSuggestions
    let size: CGSize

    private static let row: CGFloat = 34, inset: CGFloat = 4

    /// Below the field, or above it when there is no room.
    static func frame(_ suggestions: PasswordSuggestions, in size: CGSize) -> CGRect {
        let field = suggestions.field
        let height = min(CGFloat(suggestions.rows.count) * row, row * 6) + 2 * inset
        let width = min(max(field.width, 220), 360, max(0, size.width - 16))
        let x = min(max(field.minX, 8), max(8, size.width - 8 - width))
        let below = field.maxY + 4, above = field.minY - 4 - height
        return CGRect(x: x, y: below + height <= size.height || above < 0 ? below : above, width: width, height: height)
    }

    var body: some View {
        let frame = Self.frame(suggestions, in: size)
        FadingScroll {
            VStack(spacing: 0) {
                ForEach(Array(suggestions.rows.enumerated()), id: \.offset) { index, row in
                    SavedNameRow(row: row, isSelected: suggestions.selected == index) { isOver in
                        shell.selectSuggestion(isOver ? index : nil, of: page)
                    } press: {
                        shell.acceptSuggestion(index, of: page)
                    }
                    .frame(height: Self.row)
                }
            }
            .padding(Self.inset)
        }
        .frame(width: frame.width, height: frame.height)
        .background(FloatingPanel(shape: Rounded(Theme.cardRadius)))
        .offset(x: frame.minX, y: frame.minY)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(suggestions.name)
    }
}

private struct SavedNameRow: View {
    let row: PasswordSuggestions.Row
    let isSelected: Bool
    let hover: (Bool) -> Void
    let press: () -> Void

    var body: some View {
        Button(action: press) {
            HStack(spacing: 10) {
                Sign(symbol).font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.symbol).frame(width: 18).accessibilityHidden(true)
                Text(title).words(13).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(row.name.isEmpty ? Theme.quiet : Theme.ink).layoutPriority(1)
                Spacer(minLength: 0)
                if !row.detail.isEmpty {
                    Text(row.detail).words(12).lineLimit(1).truncationMode(.tail).foregroundStyle(Theme.quiet)
                }
            }
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
            .background(Rounded(8).fill(isSelected ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover(perform: hover)
        .accessibilityLabel(spoken)
    }

    private var symbol: String {
        switch row.kind {
        case .password: "key"
        case .passkey: "person.badge.key"
        case .address: "house"
        case .card: "creditcard"
        case .choice: "text.cursor"
        case .code: "number"
        case .connect: "link"
        }
    }
    private var title: String {
        if row.kind == .code { return row.name.isEmpty ? say("Fill in the code") : say("Code for \(row.name)") }
        if row.name.isEmpty { return [.password, .passkey].contains(row.kind) ? say("No username") : row.detail }
        return row.name
    }
    private var spoken: String {
        switch row.kind {
        case .password: row.name.isEmpty ? say("Password for this site") : say("Password for \(row.name)")
        case .passkey: say("Passkey for \(row.name)")
        case .code, .connect: title
        case .address, .card, .choice: [title, row.detail].filter { !$0.isEmpty }.joined(separator: ", ")
        }
    }
}

/// Saving is never done by a key that was meant for the page.
struct PasswordCard: View {
    let shell: ShellModel
    let page: PageModel
    let question: PasswordQuestion
    @State private var username: String

    init(shell: ShellModel, page: PageModel, question: PasswordQuestion) {
        (self.shell, self.page, self.question) = (shell, page, question)
        _username = State(initialValue: question.username)
    }

    static func height(_ question: PasswordQuestion) -> CGFloat {
        PageCardSize.height(detail: detail(question), content: question.isUpdate ? 0 : 44)
    }

    private static func detail(_ question: PasswordQuestion) -> String {
        let site = URL(string: question.site)?.siteName ?? question.site
        return question.isUpdate && !question.username.isEmpty ? say("\(question.username) on \(site)") : say("For \(site)")
    }

    static func text(_ question: PasswordQuestion) -> String {
        let site = URL(string: question.site)?.siteName ?? question.site
        guard question.isUpdate else { return say("Save your password for \(site)?") }
        return question.username.isEmpty
            ? say("Update your password for \(site)?") : say("Update the password of \(question.username) for \(site)?")
    }

    var body: some View {
        PageCard(
            title: question.isUpdate ? say("Update your password?") : say("Save your password?"), detail: Self.detail(question),
            help: question.site
        ) {
            PageCardSign(symbol: "key.fill")
        } content: {
            if !question.isUpdate {
                PromptField(say("Username"), text: $username, prompt: say("Username")).accessibilityLabel(say("Username"))
                    .autocorrectionDisabled().onSubmit { answer(.save) }
                    .quietField(height: 32).padding(.top, 12)
            }
        } buttons: {
            if !question.isUpdate { Button(say("Never Here")) { answer(.never) }.buttonStyle(.quiet) }
            Spacer(minLength: 0)
            Button(say("Not Now")) { answer(.later) }.buttonStyle(.quiet)
            Button(question.isUpdate ? say("Update") : say("Save")) { answer(.save) }.buttonStyle(.main)
        }
        .accessibilityLabel(Self.text(question))
    }

    private func answer(_ answer: PasswordQuestion.Answer) {
        shell.answer(question, of: page, answer, username: username.trimmingCharacters(in: .whitespaces))
    }
}

extension PasswordSuggestions {
    /// For VoiceOver.
    fileprivate var name: String {
        switch rows.first?.kind {
        case .address: say("Saved addresses")
        case .card: say("Saved cards")
        case .choice: say("Suggestions of this site")
        default: say("Saved passwords")
        }
    }
}
