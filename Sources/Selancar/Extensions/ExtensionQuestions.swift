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
            case .failed(let message): notify(Notice(text: message.isEmpty ? "The extension could not be installed." : message))
            case nil: break
            }
        }
    }

    private func tellInstalled(_ id: String, _ name: String) {
        guard PasswordExtensions.contains(id), space.passwords.offersToLeave(to: id) else {
            return notify(
                Notice(text: "\(name) is installed.", action: ("Settings", { [unowned self] in openSettings(.extensions) })))
        }
        // Two places that both ask to save would only confuse.
        notify(
            Notice(
                text: "\(name) is installed. Let it keep your passwords, and turn off Selancar’s?", lasts: 20,
                action: ("Turn Off", { [unowned self] in space.passwords.choose(.off) })))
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
    private static let textFont = NSFont.systemFont(ofSize: 12.5)
    static let width: CGFloat = 340

    static func height(_ question: ExtensionQuestion) -> CGFloat {
        // Without the edges, the point before each line and a scroll bar.
        let room = CGSize(width: width - 28 - 12 - 12 - 16, height: .greatestFiniteMagnitude)
        let text = lines(question).reduce(0) { sum, line in
            let size = (line.text as NSString).boundingRect(
                with: room, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: textFont])
            return sum + max(22, ceil(size.height) + 7)
        }
        return 14 + 34 + 10 + min(text, mostText) + 12 + 28 + 14
    }

    static func title(_ question: ExtensionQuestion) -> String {
        switch question.kind {
        case .install: "Add \(question.name)?"
        case .turnOn: "Turn on \(question.name)?"
        case .allowMore: "Allow \(question.name) more?"
        }
    }

    private static func lines(_ question: ExtensionQuestion) -> [(text: String, isDetail: Bool)] {
        question.permissions.flatMap {
            [($0.text, false)] + $0.details.flatMap { $0.split(separator: "\n") }.map { (String($0), true) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Group {
                    if let icon = question.icon {
                        Image(nsImage: icon).resizable().interpolation(.high)
                    } else {
                        Image(systemName: "puzzlepiece.extension").foregroundStyle(Theme.accent)
                    }
                }
                .frame(width: 28, height: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(Self.title(question)).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                        .truncationMode(.middle)
                    Text(question.permissions.isEmpty ? "It needs no permission" : "It can")
                        .font(.system(size: 12)).foregroundStyle(Theme.quiet)
                }
            }
            .frame(height: 34)
            .help(question.name)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(Self.lines(question).enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(line.isDetail ? .clear : Theme.quiet).frame(width: 4, height: 4)
                                .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 }
                            Text(line.text).font(Font(Self.textFont)).foregroundStyle(line.isDetail ? Theme.quiet : Theme.ink)
                                .fixedSize(horizontal: false, vertical: true).padding(.vertical, 3)
                        }
                        .frame(minHeight: 22)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .padding(.leading, 12).padding(.top, 10)
            Spacer(minLength: 12)
            HStack(spacing: 6) {
                Spacer(minLength: 0)
                NoticeButton(title: "Cancel", isMain: false) { answer(false) }
                NoticeButton(title: yes, isMain: true) { answer(true) }.disabled(!isReady)
            }
        }
        .padding(14)
        .frame(maxHeight: .infinity)
        .background(FloatingPanel(shape: RoundedRectangle(cornerRadius: 12, style: .continuous)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Self.title(question))
        .task {
            try? await Task.sleep(for: .milliseconds(500))
            isReady = true
        }
    }

    private var yes: String {
        switch question.kind {
        case .install: "Add Extension"
        case .turnOn: "Turn On"
        case .allowMore: "Allow"
        }
    }
}
