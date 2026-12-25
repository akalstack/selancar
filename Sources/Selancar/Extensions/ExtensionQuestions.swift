import SelancarCore
import SelancarEngine
import SwiftUI

extension ShellModel {
    /// What an extension wants, asked in the window it came from. Without a page, in the one in front.
    var extensionQuestion: ExtensionQuestion? {
        space.extensions.questions.first { question in
            if let page = question.page { return store.holds(page) }
            return isFirstOfExtensions && !space.extensions.isListShown
        }
    }

    /// The window in front, or the newest one with these extensions while another profile is in front.
    private var isFirstOfExtensions: Bool {
        guard let windows else { return true }
        let all = windows.windows.filter { $0.shell.space.extensions === space.extensions }
        return self === (all.first { $0.shell === windows.front } ?? all.last(where: \.isInView) ?? all.last)?.shell
    }

    func answer(_ question: ExtensionQuestion, _ isAllowed: Bool) {
        withAnimation(motion.morph(.entry)) { space.extensions.answer(question, isAllowed) }
    }

    func followExtensions() {
        let all = space.extensions
        all.questionsChanged.listen(self) { [unowned self] in
            if let question = extensionQuestion { announce(ExtensionCard.title(question)) }
        }
        all.choicesChanged.listen(self) { [unowned self] in stage?.arrange(motion.layerSpring(.makeRoom)) }
        all.hasNews.listen(self) { [unowned self] in
            guard isFirstOfExtensions else { return }
            switch all.news {
            case .installed(let id, let name): tellInstalled(id, name)
            case .failed(let message):
                notify(Notice(text: message.isEmpty ? say("The extension could not be installed.") : message))
            case nil: break
            }
        }
    }

    private func tellInstalled(_ id: String, _ name: String) {
        extensions.arriving = id
        guard PasswordExtensions.contains(id), space.passwords.offersToLeave(to: id) else {
            return notify(
                Notice(
                    text: say("\(name) is installed."),
                    action: space.extensions.kept.isFull
                        ? (say("Settings"), { [unowned self] in openSettings(.extensions) })
                        : (say("Keep in Toolbar"), { [unowned self] in space.extensions.set(id, isKept: true) })))
        }
        // Two places that both ask to save would only confuse.
        notify(
            Notice(
                text: say("\(name) is installed. Let it keep your passwords, and turn off Selancar’s?"), lasts: 20,
                action: (say("Turn Off"), { [unowned self] in space.passwords.choose(.off) })))
    }
}

/// What an extension may do, before it is added.
struct ExtensionCard: View {
    let question: ExtensionQuestion
    let answer: (Bool) -> Void
    /// Not at once: a click may have been meant for what was there before.
    @State private var isReady = false

    /// More than this can be scrolled to.
    private static let mostText: CGFloat = 156

    static func height(_ question: ExtensionQuestion) -> CGFloat {
        // Without the edges, the point before each line and a scroll bar.
        let room = PageCardSize.width - PageCardSize.inset * 2 - 12 - 16
        let text = lines(question).reduce(0) { $0 + max(22, PageCardSize.text($1.text, width: room) + 7) }
        return PageCardSize.height(detail: "", content: text == 0 ? 0 : 12 + min(text, mostText))
    }

    static func title(_ question: ExtensionQuestion) -> String {
        switch question.kind {
        case .install: say("Add \(question.name)?")
        case .turnOn: say("Turn on \(question.name)?")
        case .allowMore: say("Allow \(question.name) more?")
        }
    }

    private static func lines(_ question: ExtensionQuestion) -> [(text: String, isDetail: Bool)] {
        // First, because it is what nobody expects.
        (question.drives
            ? [
                (say("Control pages by itself"), false),
                (
                    say(
                        "It has rules of its own. The cards that ask you before Selancar’s AI does something do not protect you here."
                    ), true
                ),
            ] : [])
            + question.permissions.flatMap {
                [($0.text, false)] + $0.details.flatMap { $0.split(separator: "\n") }.map { (String($0), true) }
            }
    }

    var body: some View {
        let lines = Self.lines(question)
        PageCard(
            title: Self.title(question),
            detail: question.permissions.isEmpty && !question.drives ? say("It needs no permission") : say("It can"),
            help: question.name, cutsTitle: .middle
        ) {
            if let icon = question.icon {
                Image(nsImage: icon).resizable().interpolation(.high).padding(2)
            } else {
                PageCardSign(symbol: "puzzlepiece.extension")
            }
        } content: {
            if !lines.isEmpty { list(lines).padding(.leading, 12).padding(.top, 12) }
        } buttons: {
            Spacer(minLength: 0)
            Button(say("Cancel")) { answer(false) }.buttonStyle(.quiet)
            Button(yes) { answer(true) }.buttonStyle(.main).disabled(!isReady)
        }
        .accessibilityLabel(Self.title(question))
        .task {
            try? await Task.sleep(for: .milliseconds(500))
            isReady = true
        }
    }

    private func list(_ lines: [(text: String, isDetail: Bool)]) -> some View {
        FadingScroll {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(line.isDetail ? .clear : Theme.quiet).frame(width: 4, height: 4)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 }
                        Text(line.text).font(Font(PageCardSize.font)).foregroundStyle(line.isDetail ? Theme.quiet : Theme.ink)
                            .fixedSize(horizontal: false, vertical: true).padding(.vertical, 3)
                    }
                    .frame(minHeight: 22)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var yes: String {
        switch question.kind {
        case .install: say("Add Extension")
        case .turnOn: say("Turn On")
        case .allowMore: say("Allow")
        }
    }
}
