import SelancarCore
import SwiftUI

/// In the corner over the page: find, what a site asks for, and saving a password.
struct PageTools: View {
    let shell: ShellModel
    private static let width: CGFloat = 340
    private static let findHeight: CGFloat = 44
    private static let questionHeight: CGFloat = 104

    /// Where it takes clicks.
    static func frame(in layout: ShellLayout, shell: ShellModel) -> CGRect {
        let hasFind = shell.find.isOpen && shell.view == .page, hasQuestion = shell.question != nil
        let asked = shell.passwordQuestion?.question
        let height = max(0, layout.page.height - 24)
        let heights = [
            hasFind ? findHeight : nil, hasQuestion ? questionHeight : nil,
            shell.playbackOfferInView.map { _ in PlaybackCard.height }, asked.map(PasswordCard.height),
            shell.applePairing.map { _ in AppleCodeCard.height },
            shell.extensionQuestion.map { min(ExtensionCard.height($0), height) },
        ].compactMap { $0 }
        guard !heights.isEmpty else { return .zero }
        let sum = heights.reduce(0, +) + CGFloat(heights.count - 1) * 8
        let width = min(width, layout.page.width - 24)
        return CGRect(x: layout.page.maxX - 12 - width, y: layout.page.minY + 12, width: width, height: min(sum, height))
    }

    var body: some View {
        let _ = WorkCount.built("PageTools")
        GeometryReader { window in
            let layout = shell.layout(in: window.size)
            let width = max(0, min(Self.width, layout.page.width - 24))
            VStack(spacing: 8) {
                if shell.find.isOpen, shell.view == .page {
                    FindBar(shell: shell).frame(height: Self.findHeight).transition(enters)
                }
                if let question = shell.question {
                    QuestionCard(shell: shell, question: question).frame(height: Self.questionHeight).id(question.id)
                        .transition(enters)
                }
                if let offer = shell.playbackOfferInView {
                    PlaybackCard(shell: shell, offer: offer).frame(height: PlaybackCard.height).id(offer.place)
                        .transition(enters)
                }
                if let (page, question) = shell.passwordQuestion {
                    PasswordCard(shell: shell, page: page, question: question).frame(height: PasswordCard.height(question))
                        .id(question.id).transition(enters)
                }
                if let pairing = shell.applePairing {
                    AppleCodeCard(shell: shell, pairing: pairing).frame(height: AppleCodeCard.height).transition(enters)
                }
                if let question = shell.extensionQuestion {
                    ExtensionCard(question: question) { shell.answer(question, $0) }
                        .frame(height: min(ExtensionCard.height(question), max(0, layout.page.height - 24)))
                        .id(question.id).transition(enters)
                }
            }
            .frame(width: width)
            // Another tab asks something else, or nothing, at once.
            .transaction(value: shell.store.activeID) { $0.animation = nil }
            .offset(x: layout.page.maxX - 12 - width, y: layout.page.minY + 12)
        }
    }

    private var enters: AnyTransition {
        shell.motion.effects == .reduced ? .opacity : .opacity.combined(with: .offset(y: -8))
    }
}

private struct FindBar: View {
    let shell: ShellModel
    @FocusState private var isFocused: Bool

    var body: some View {
        let find = shell.find
        let isEmpty = find.text.isEmpty
        HStack(spacing: 2) {
            PromptField("Find in page", text: Bindable(find).text, prompt: "Find in page").accessibilityLabel(
                "Find in page"
            )
            .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.ink)
            .focused($isFocused)
            .autocorrectionDisabled()
            .onSubmit {
                shell.findNext(forward: !NSEvent.modifierFlags.contains(.shift))
                isFocused = true
            }
            .onExitCommand { shell.closeFind() }
            if let words = ShellModel.words(for: find.result), !isEmpty {
                Text(words).font(.system(size: 12)).monospacedDigit().fixedSize()
                    .foregroundStyle(find.result?.isFound == false ? Theme.warning : Theme.quiet).padding(.horizontal, 6)
            }
            IconButton(symbol: "chevron.up", label: "Find Previous", keys: shell.keys(.findPrevious), iconSize: 11) {
                shell.findNext(forward: false)
            }.disabled(
                isEmpty)
            IconButton(symbol: "chevron.down", label: "Find Next", keys: shell.keys(.findNext), iconSize: 11) {
                shell.findNext(forward: true)
            }.disabled(
                isEmpty)
            IconButton(symbol: "xmark", label: "Close Find", keys: "esc", iconSize: 11) { shell.closeFind() }
        }
        .padding(.leading, 14).padding(.trailing, 6)
        .frame(maxHeight: .infinity)
        .background(FloatingPanel(shape: RoundedRectangle(cornerRadius: 12, style: .continuous)))
        .onChange(of: find.text) { shell.findTyped() }
        .onChange(of: find.focus, initial: true) {
            isFocused = true
            // With the field in use already, typing replaces what is there.
            Task { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Find in page")
    }
}

/// The page waits for the answer. It is never given by a key that was meant for the page.
private struct QuestionCard: View {
    let shell: ShellModel
    let question: SiteQuestion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                // The site asks, and not Selancar.
                SiteIcon(site: URL(string: "https://\(question.site)")?.siteName ?? question.site, size: 20, store: shell.store)
                    .frame(width: 22).accessibilityHidden(true)
                Text(question.text).font(.system(size: 13)).foregroundStyle(Theme.ink).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .help(question.site)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                Spacer(minLength: 0)
                NoticeButton(title: "Don’t Allow", isMain: false) { shell.answer(question, false) }
                NoticeButton(title: "Allow", isMain: true) { shell.answer(question, true) }
            }
        }
        .padding(14)
        .frame(maxHeight: .infinity)
        .background(FloatingPanel(shape: RoundedRectangle(cornerRadius: 12, style: .continuous)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(question.text)
    }
}
