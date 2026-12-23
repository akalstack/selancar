import SelancarCore
import SwiftUI

/// What the buttons of a card do. The cards know nothing of the chat behind them.
struct CardActions {
    /// One of the options, or the person's own words.
    var answer: (String) -> Void = { _ in }
    /// Whether the person did what the card asks for.
    var turnDone: (Bool) -> Void = { _ in }
    /// - Returns: Why it did not work.
    var fill: (String) async -> String? = { _ in nil }
    var setUp: (_ key: String) async -> String? = { _ in nil }
    var showTab: () -> Void = {}
}

/// The task waits for the person. What Selancar itself asks has a frame and a mark that nothing else in a chat has, and
/// what AI asks looks different, so words of a page or of an AI cannot pass for a permission.
struct RequestCard: View {
    let request: ChatRequest
    let actions: CardActions

    init(request: ChatRequest, actions: CardActions) {
        self.request = request
        self.actions = actions
    }

    init(request: ChatRequest, answer: @escaping (String) -> Void) {
        self.init(request: request, actions: CardActions(answer: answer))
    }

    var body: some View {
        if request.kind.isOfAI {
            AskCard(request: request, answer: actions.answer)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Label("Selancar asks", systemImage: "checkmark.shield.fill").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(request.text).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    if !request.detail.isEmpty {
                        Text(isTask ? "AI says: “\(request.detail)”" : request.detail).font(.system(size: 13))
                            .foregroundStyle(Theme.quiet)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                content
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(
                    Theme.accent.opacity(request.answer == nil ? 0.08 : 0))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(
                    request.answer == nil ? Theme.accent.opacity(0.5) : Theme.hairline, lineWidth: request.answer == nil ? 1.5 : 1
                )
            )
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Selancar asks: \(request.text)")
        }
    }

    private var isTask: Bool { request.kind == .yourTurn }

    @ViewBuilder private var content: some View {
        switch request.kind {
        case .skill(let old, let new):
            if old == nil {
                Text("\(new.title)\(new.about.isEmpty ? "" : "\n")\(Text(new.about).foregroundStyle(Theme.quiet))")
                    .font(.system(size: 13)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
            SkillCompare(old: old, new: new)
            SkillPowers()
            choices
        case .words(let old, let new):
            SkillCompare(
                old: old.map { SkillWords(title: "", about: "", text: $0) }, new: SkillWords(title: "", about: "", text: new),
                label: old == nil ? "What is saved" : "Old and new text")
            choices
        case .yourTurn: YourTurnContent(actions: actions)
        case .privateEntry(let field): PrivateContent(field: field, actions: actions)
        case .connector(let words): ConnectorContent(words: words, actions: actions)
        case .approval, .question, .questions: choices
        }
    }

    @ViewBuilder private var choices: some View {
        if let answer = request.answer {
            Label(answer, systemImage: "checkmark").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent)
                .accessibilityLabel("You answered: \(answer)")
        } else {
            CardButtons {
                ForEach(Array(request.options.enumerated()), id: \.offset) { index, option in
                    ChoiceButton(title: option, isMain: index == 0) { actions.answer(option) }
                        // For somebody who gets here with Tab and has not heard what it is about.
                        .accessibilityHint(request.detail.isEmpty ? request.text : "\(request.text) \(request.detail)")
                }
            }
        }
    }
}

/// Beside each other, or below each other where there is no room.
struct CardButtons<Buttons: View>: View {
    @ViewBuilder let buttons: Buttons

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { buttons }
            VStack(alignment: .leading, spacing: 8) { buttons }
        }
    }
}

private struct CardNote: View {
    let text: String
    var isWarning = false

    var body: some View {
        Text(text).font(.system(size: 12)).foregroundStyle(isWarning ? Theme.warning : Theme.quiet)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - AI asks

/// A question of the AI. What the person answers moves out of the card and stays as what they said.
private struct AskCard: View {
    let request: ChatRequest
    let answer: (String) -> Void
    @State private var chosen: Set<String> = []
    @State private var own = ""
    /// It is on its way, and nobody answers twice.
    @State private var isSent = false
    @State private var isHovering: String?
    @Namespace private var movement
    @Environment(MotionSettings.self) private var motion

    private var many: Bool { request.kind == .questions }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let said = request.answer { answered(said) } else { open }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(motion.effects == .reduced ? motion.fade : motion.morph(.entry), value: request.answer)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("AI asks: \(request.text)")
    }

    private func answered(_ said: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(request.text).font(.system(size: 14)).foregroundStyle(Theme.ink).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true).moves("question", in: movement, motion)
            Text(said).font(.system(size: 14)).foregroundStyle(Theme.ink).textSelection(.enabled)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Theme.bubble))
                .moves("answer", in: movement, motion)
                .accessibilityLabel("You answered: \(said)")
                .padding(.leading, 40).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var open: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("AI asks", systemImage: "bubble.left").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.quiet)
                .accessibilityHidden(true)
            Text(request.text).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true).moves("question", in: movement, motion)
            if !request.options.isEmpty {
                VStack(spacing: 4) { ForEach(request.options, id: \.self) { option($0) } }
            }
            HStack(spacing: 8) {
                PromptField(
                    "Your answer", text: $own, prompt: request.options.isEmpty ? "Your answer" : "Something else", axis: .vertical
                )
                .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.ink).lineLimit(1...6).onSubmit(send)
                .accessibilityLabel("Your answer")
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.input).strokeBorder(Theme.hairline))
                if many || !own.trimmed.isEmpty {
                    ChoiceButton(title: "Send", isMain: true, action: send).disabled(words.isEmpty)
                        .opacity(words.isEmpty ? 0.5 : 1)
                }
            }
            .moves(own.trimmed.isEmpty && !many ? nil : "answer", in: movement, motion)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.field))
        .disabled(isSent)
    }

    private func option(_ title: String) -> some View {
        let isChosen = chosen.contains(title)
        return Button {
            if many {
                if isChosen { chosen.remove(title) } else { chosen.insert(title) }
            } else {
                chosen = [title]
                isSent = true
                answer(title)
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                if many {
                    Image(systemName: isChosen ? "checkmark.square.fill" : "square").font(.system(size: 13))
                        .foregroundStyle(isChosen ? Theme.accent : Theme.quiet)
                }
                Text(title).font(.system(size: 13)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11).padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(
                    isChosen ? Theme.bubble : isHovering == title ? Theme.hover : Theme.input)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.99))
        .onHover { isHovering = $0 ? title : nil }
        .moves(isChosen && !many ? "answer" : nil, in: movement, motion)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityHint(request.text)
    }

    /// In the order of the card, then the person's own words.
    private var words: String {
        (request.options.filter { many && chosen.contains($0) } + [own.trimmed]).filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private func send() {
        let words = words
        guard !words.isEmpty, !isSent else { return }
        isSent = true
        answer(words)
    }
}

extension View {
    /// Goes to the place of the same name in the next look of the card. With Reduce Motion it only fades.
    @ViewBuilder
    fileprivate func moves(_ name: String?, in space: Namespace.ID, _ motion: MotionSettings) -> some View {
        if let name, motion.effects != .reduced { matchedGeometryEffect(id: name, in: space, anchor: .trailing) } else { self }
    }
}

// MARK: - The person does something

private struct YourTurnContent: View {
    let actions: CardActions

    var body: some View {
        CardNote(text: "AI does not see this tab until you press Done, and never what you type there.")
        CardButtons {
            ChoiceButton(title: "Done", isMain: true) { actions.turnDone(true) }
            ChoiceButton(title: "I Can’t", isMain: false) { actions.turnDone(false) }
            ChoiceButton(title: "Show the Page", isMain: false, action: actions.showTab)
        }
    }
}

private struct PrivateContent: View {
    let field: PrivateField
    let actions: CardActions
    @State private var text = ""
    @State private var problem: String?
    @State private var isBusy = false

    var body: some View {
        if !field.isKnown {
            CardNote(text: "You did not bring this site into the chat. Check that it is the right one.", isWarning: true)
        }
        VStack(alignment: .leading, spacing: 4) {
            if !field.label.isEmpty { CardNote(text: "The page calls it “\(field.label)”") }
            PromptField("Private", text: $text, prompt: "Only the page gets it", isSecret: true, inset: 10)
                .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.ink).onSubmit(fill)
                .padding(.horizontal, 10).frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.input).strokeBorder(Theme.hairline))
                .accessibilityLabel("Private: \(field.label)")
        }
        CardNote(text: problem ?? "AI does not see it, and Selancar does not keep it.", isWarning: problem != nil)
        CardButtons {
            ChoiceButton(title: "Fill In", isMain: true, action: fill).disabled(text.isEmpty || isBusy)
                .opacity(text.isEmpty ? 0.5 : 1)
            ChoiceButton(title: "Cancel", isMain: false) { actions.turnDone(false) }
            ChoiceButton(title: "Show the Page", isMain: false, action: actions.showTab)
        }
    }

    private func fill() {
        guard !text.isEmpty, !isBusy else { return }
        let value = text
        isBusy = true
        Task {
            problem = await actions.fill(value)
            // It is nowhere else, so it goes away here as well.
            if problem == nil { text = "" }
            isBusy = false
        }
    }
}

private struct ConnectorContent: View {
    let words: ConnectorWords
    let actions: CardActions
    @State private var key = ""
    @State private var problem: String?
    @State private var isBusy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(words.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                if !words.isReviewed { NotReviewed() }
            }
            Text(words.address).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink).textSelection(.enabled)
                .lineLimit(3)
            if !words.about.isEmpty { CardNote(text: words.isReviewed ? words.about : "AI says: “\(words.about)”") }
        }
        if words.needsKey {
            PromptField("Key", text: $key, prompt: "Key from the service", isSecret: true, inset: 10)
                .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.ink).onSubmit(setUp).accessibilityLabel(
                    "Key"
                )
                .padding(.horizontal, 10).frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.input).strokeBorder(Theme.hairline))
        }
        CardNote(
            text: problem
                ?? (isBusy
                    ? "Setting it up. If it asks you to sign in, that is in a tab of its own."
                    : words.needsKey
                        ? "The key goes to the Mac’s Keychain. AI does not see it."
                        : "If it needs a sign-in, its own page opens in a tab."),
            isWarning: problem != nil)
        CardButtons {
            ChoiceButton(title: "Set Up", isMain: true, action: setUp).disabled(isBusy || words.needsKey && key.isEmpty)
                .opacity(isBusy || words.needsKey && key.isEmpty ? 0.5 : 1)
            ChoiceButton(title: "Not Now", isMain: false) { actions.turnDone(false) }
        }
    }

    private func setUp() {
        guard !isBusy, !words.needsKey || !key.isEmpty else { return }
        isBusy = true
        problem = nil
        Task {
            problem = await actions.setUp(key)
            if problem == nil { key = "" }
            isBusy = false
        }
    }
}
