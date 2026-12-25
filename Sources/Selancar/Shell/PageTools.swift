import SelancarCore
import SwiftUI

/// In the corner over the page: find, what a site asks for, and saving a password.
struct PageTools: View {
    let shell: ShellModel
    private static let width = PageCardSize.width
    private static let findHeight: CGFloat = 44

    /// A card stands over the page it is about. Beside a very narrow one it may reach over the next.
    private static func place(in area: CGRect, _ layout: ShellLayout) -> (right: CGFloat, width: CGFloat) {
        let width = max(0, min(Self.width, max(area.width - 24, min(300, layout.page.width - 24))))
        return (max(area.maxX - 12, layout.page.minX + 12 + width), width)
    }

    /// Of another page in view than the active one.
    private static func questionElsewhere(_ shell: ShellModel) -> SiteQuestion? {
        shell.question.flatMap { $0.tab == shell.store.activeID ? nil : $0 }
    }

    /// Where it takes clicks.
    static func frames(in layout: ShellLayout, shell: ShellModel) -> [CGRect] {
        var frames = [frame(in: layout, shell: shell)]
        if let question = questionElsewhere(shell) {
            let area = shell.pageForTools(layout, question.tab), place = place(in: area, layout)
            frames.append(
                CGRect(
                    x: place.right - place.width, y: area.minY + 12, width: place.width, height: QuestionCard.height(question)))
        }
        return frames
    }

    /// Those of the active page.
    static func frame(in layout: ShellLayout, shell: ShellModel) -> CGRect {
        let area = shell.pageForTools(layout, shell.store.activeID)
        let hasFind = shell.find.isOpen && shell.view == .page
        let question = questionElsewhere(shell) == nil ? shell.question : nil
        let asked = shell.passwordQuestion?.question
        let height = max(0, area.height - 24)
        let heights =
            [
                hasFind ? findHeight : nil, shell.showsReaderPanel ? ReaderCard.height : nil,
                shell.showsTranslation ? min(TranslationCard.height(shell), height) : nil,
                shell.selectedTranslation.map { min(SelectedTranslationCard.height($0), height) },
                question.map(QuestionCard.height),
                shell.shareQuestion.map { _ in ShareCard.height },
                shell.playbackOfferInView.map(PlaybackCard.height), asked.map(PasswordCard.height),
                shell.formQuestion.map { FormCard.height($0.question) },
                shell.sheetInView.map { min(SheetCard.height($0.sheet.shown), height) },
                shell.applePairing.map(AppleCodeCard.height),
                shell.extensionQuestion.map { min(ExtensionCard.height($0), height) },
            ].compactMap { $0 } + MacroCards.heights(shell, limit: height)
        guard !heights.isEmpty else { return .zero }
        let sum = heights.reduce(0, +) + CGFloat(heights.count - 1) * 8
        let place = place(in: area, layout)
        return CGRect(x: place.right - place.width, y: area.minY + 12, width: place.width, height: min(sum, height))
    }

    var body: some View {
        let _ = WorkCount.built("PageTools")
        GeometryReader { window in
            let layout = shell.layout(in: window.size), elsewhere = Self.questionElsewhere(shell)
            let area = shell.pageForTools(layout, shell.store.activeID), place = Self.place(in: area, layout)
            if let elsewhere {
                let area = shell.pageForTools(layout, elsewhere.tab), place = Self.place(in: area, layout)
                QuestionCard(shell: shell, question: elsewhere).frame(height: QuestionCard.height(elsewhere)).id(elsewhere.id)
                    .transition(enters).keepingPeopleSafe().frame(width: place.width)
                    .offset(x: place.right - place.width, y: area.minY + 12)
            }
            VStack(spacing: 8) {
                if shell.find.isOpen, shell.view == .page {
                    FindBar(shell: shell).frame(height: Self.findHeight).transition(enters)
                }
                if shell.showsReaderPanel {
                    ReaderCard(shell: shell).frame(height: ReaderCard.height).transition(enters)
                }
                if shell.showsTranslation {
                    TranslationCard(shell: shell).frame(height: min(TranslationCard.height(shell), max(0, area.height - 24)))
                        .transition(enters)
                }
                MacroCards(shell: shell, limit: max(0, area.height - 24)).transition(enters)
                if let asked = shell.selectedTranslation {
                    SelectedTranslationCard(shell: shell, asked: asked)
                        .frame(height: min(SelectedTranslationCard.height(asked), max(0, area.height - 24)))
                        .transition(enters)
                }
                if elsewhere == nil, let question = shell.question {
                    QuestionCard(shell: shell, question: question).frame(height: QuestionCard.height(question)).id(question.id)
                        .transition(enters)
                }
                if let asked = shell.shareQuestion {
                    ShareCard(shell: shell, asked: asked).frame(height: ShareCard.height).id(asked.id).transition(enters)
                }
                if let offer = shell.playbackOfferInView {
                    PlaybackCard(shell: shell, offer: offer).frame(height: PlaybackCard.height(offer)).id(offer.place)
                        .transition(enters)
                }
                if let (page, question) = shell.passwordQuestion {
                    PasswordCard(shell: shell, page: page, question: question).frame(height: PasswordCard.height(question))
                        .id(question.id).transition(enters)
                }
                if let (page, question) = shell.formQuestion {
                    FormCard(shell: shell, page: page, question: question).frame(height: FormCard.height(question))
                        .id(question.id).transition(enters)
                }
                if let (page, sheet) = shell.sheetInView {
                    SheetCard(shell: shell, page: page, sheet: sheet)
                        .frame(height: min(SheetCard.height(sheet.shown), max(0, area.height - 24)))
                        .id(sheet.id).transition(enters)
                }
                if let pairing = shell.applePairing {
                    AppleCodeCard(shell: shell, pairing: pairing).frame(height: AppleCodeCard.height(pairing)).transition(enters)
                }
                if let question = shell.extensionQuestion {
                    ExtensionCard(question: question) { shell.answer(question, $0) }
                        .frame(height: min(ExtensionCard.height(question), max(0, area.height - 24)))
                        .id(question.id).transition(enters)
                }
            }
            .keepingPeopleSafe()
            .frame(width: place.width)
            // Another tab asks something else, or nothing, at once.
            .transaction(value: shell.store.activeID) { $0.animation = nil }
            .offset(x: place.right - place.width, y: area.minY + 12)
        }
    }

    private var enters: AnyTransition {
        shell.motion.effects == .reduced ? .opacity : .opacity.combined(with: .offset(y: -8))
    }
}

extension ShellModel {
    /// The page the cards are about: the one in front, or one of several side by side.
    fileprivate func pageForTools(_ layout: ShellLayout, _ tab: TabID?) -> CGRect {
        let page = layout.page
        if peek != nil { return LinkPeekView.page(in: page.size).offsetBy(dx: page.minX, dy: page.minY) }
        return tab.flatMap { layout.split?.frames(in: page)[$0] } ?? page
    }
}

private struct FindBar: View {
    let shell: ShellModel
    @FocusState private var isFocused: Bool

    var body: some View {
        let find = shell.find
        let isEmpty = find.text.isEmpty
        HStack(spacing: 2) {
            PromptField(say("Find in page"), text: Bindable(find).text, prompt: say("Find in page")).accessibilityLabel(
                say("Find in page")
            )
            .textFieldStyle(.plain).words(13).foregroundStyle(Theme.ink)
            .focused($isFocused)
            .autocorrectionDisabled()
            .onSubmit {
                shell.findNext(forward: !NSEvent.modifierFlags.contains(.shift))
                isFocused = true
            }
            .onExitCommand { shell.closeFind() }
            if let words = ShellModel.words(for: find.result), !isEmpty {
                Text(words).words(12).monospacedDigit().fixedSize()
                    .foregroundStyle(find.result?.isFound == false ? Theme.warning : Theme.quiet).padding(.horizontal, 6)
            }
            IconButton(symbol: "chevron.up", label: say("Find Previous"), keys: shell.keys(.findPrevious), iconSize: 11) {
                shell.findNext(forward: false)
            }.disabled(
                isEmpty)
            IconButton(symbol: "chevron.down", label: say("Find Next"), keys: shell.keys(.findNext), iconSize: 11) {
                shell.findNext(forward: true)
            }.disabled(
                isEmpty)
            IconButton(symbol: "xmark", label: say("Close Find"), keys: "esc", iconSize: 11) { shell.closeFind() }
        }
        .padding(.leading, 14).padding(.trailing, 6)
        .frame(maxHeight: .infinity)
        .background(FloatingPanel(shape: Rounded(Theme.sheetRadius)))
        .onChange(of: find.text) { shell.findTyped() }
        .onChange(of: find.focus, initial: true) {
            isFocused = true
            // With the field in use already, typing replaces what is there.
            Task { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("Find in page"))
    }
}

/// The page waits for the answer. It is never given by a key that was meant for the page. Both answers look the same:
/// Selancar does not say which one is right.
private struct QuestionCard: View {
    let shell: ShellModel
    let question: SiteQuestion

    static func height(_ question: SiteQuestion) -> CGFloat {
        PageCardSize.height(detail: detail(question), content: question.devices?.height ?? 0)
    }

    private static func detail(_ question: SiteQuestion) -> String { say("wants to \(SitePermission.phrase(question.kinds))") }

    var body: some View {
        PageCard(title: question.name, detail: Self.detail(question), help: question.site, cutsTitle: .head) {
            // The site asks, and not Selancar.
            if let icon {
                SitePicture(icon: icon, size: 32)
            } else {
                SiteTile(name: question.name, size: PageCardSize.icon)
            }
        } content: {
            if let devices = question.devices { QuestionDevicesView(devices: devices) }
        } buttons: {
            Button {
                shell.answer(question, false)
            } label: {
                Text(say("Don’t Allow")).frame(maxWidth: .infinity)
            }
            Button {
                shell.answer(question, true)
            } label: {
                Text(say("Allow")).frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.quiet)
        .accessibilityLabel(question.text)
    }

    /// The icon of the page only when the page itself asks, and not something of another site inside it.
    private var icon: NSImage? {
        let isPage = shell.store.tabs[question.tab]?.url?.host() == URL(string: question.site)?.host()
        return isPage ? shell.store.icon(of: question.tab) : shell.space.icons[question.name]
    }
}
