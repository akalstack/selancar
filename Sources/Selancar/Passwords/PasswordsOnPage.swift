import SelancarCore
import SelancarEngine
import SwiftUI

extension ShellModel {
    /// Whether to save a password, for a page in view. Others wait until their tab is looked at.
    var passwordQuestion: (page: PageModel, question: PasswordQuestion)? {
        guard view == .page else { return nil }
        let tabs = store.panes.isEmpty ? [store.activeID].compactMap { $0 } : store.panes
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
        ScrollView {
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
        .scrollIndicators(.never)
        .frame(width: frame.width, height: frame.height)
        .background(FloatingPanel(shape: RoundedRectangle(cornerRadius: 12, style: .continuous)))
        .offset(x: frame.minX, y: frame.minY)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Saved passwords")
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
                Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.quiet).frame(width: 18).accessibilityHidden(true)
                Text(title).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(row.name.isEmpty ? Theme.quiet : Theme.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isSelected ? Theme.hover : .clear))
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
        case .code: "number"
        case .connect: "link"
        }
    }
    private var title: String {
        if row.kind == .code { return row.name.isEmpty ? "Fill in the code" : "Code for \(row.name)" }
        return row.name.isEmpty ? "No username" : row.name
    }
    private var spoken: String {
        switch row.kind {
        case .password: "Password for \(row.name.isEmpty ? "this site" : row.name)"
        case .passkey: "Passkey for \(row.name)"
        case .code, .connect: title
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

    static func height(_ question: PasswordQuestion) -> CGFloat { question.isUpdate ? 104 : 142 }

    static func text(_ question: PasswordQuestion) -> String {
        let site = URL(string: question.site)?.siteName ?? question.site
        guard question.isUpdate else { return "Save your password for \(site)?" }
        return question.username.isEmpty
            ? "Update your password for \(site)?" : "Update the password of \(question.username) for \(site)?"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "key.fill").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.accent)
                    .frame(width: 22).accessibilityHidden(true)
                Text(Self.text(question)).font(.system(size: 13)).foregroundStyle(Theme.ink).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .help(question.site)
            Spacer(minLength: 8)
            if !question.isUpdate {
                PromptField("Username", text: $username, prompt: "Username").labelsHidden().textFieldStyle(.plain)
                    .accessibilityLabel("Username")
                    .font(.system(size: 13)).foregroundStyle(Theme.ink).autocorrectionDisabled()
                    .onSubmit { answer(.save) }
                    .padding(.horizontal, 10).frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.field))
                Spacer(minLength: 8)
            }
            HStack(spacing: 6) {
                if !question.isUpdate { NoticeButton(title: "Never Here", isMain: false) { answer(.never) } }
                Spacer(minLength: 0)
                NoticeButton(title: "Not Now", isMain: false) { answer(.later) }
                NoticeButton(title: question.isUpdate ? "Update" : "Save", isMain: true) { answer(.save) }
            }
        }
        .padding(14)
        .frame(maxHeight: .infinity)
        .background(FloatingPanel(shape: RoundedRectangle(cornerRadius: 12, style: .continuous)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Self.text(question))
    }

    private func answer(_ answer: PasswordQuestion.Answer) {
        shell.answer(question, of: page, answer, username: username.trimmingCharacters(in: .whitespaces))
    }
}
