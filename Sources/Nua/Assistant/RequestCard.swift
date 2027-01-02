import QuartzCore
import NuaCore
import NuaEngine
import SwiftUI

/// What the buttons of a card do. The cards know nothing of the chat behind them.
struct CardActions {
    /// One of the options, or the person's own words.
    var answer: (String) -> Void = { _ in }
    /// An answer to AI's question leaves the card and becomes a message, from this place in the chat.
    var leaves: (String, CGRect) -> Void = { _, _ in }
    /// Whether the person did what the card asks for.
    var turnDone: (Bool) -> Void = { _ in }
    /// - Returns: Why it did not work.
    var fill: (String) async -> String? = { _ in nil }
    /// The saved names for this site.
    var logins: () async -> [SavedLogin] = { [] }
    /// For how long the person can allow it on this page.
    var scopes: () -> [SignInForAI.Scope] = { SignInForAI.Scope.allCases }
    /// - Returns: Why nothing was tried.
    var signIn: (SavedLogin, SignInForAI.Scope) async -> String? = { _, _ in nil }
    var setUp: (_ key: String) async -> String? = { _ in nil }
    /// The page of a service that makes a key.
    var openPage: (URL) -> Void = { _ in }
    /// Opens a site's test for people over the page in view.
    var solve: () -> Void = {}
    var showTab: () -> Void = {}
    /// The page of one form of several, by its tab.
    var showPage: (String) -> Void = { _ in }
    /// For the icons of the sites on a card.
    var icons: BrowserStore?
    /// The page it is about is in view, beside the card.
    var isTabShown: () -> Bool = { false }
}

struct CardLanding {
    let flights: Flights
    let key: FlightKey
}

/// Which page of several a question is about.
struct RequestPage {
    let name: String
    let site: String
    let store: BrowserStore
}

/// The task waits for the person. What Nua itself asks has a frame and a mark that nothing else in a chat has, and
/// what AI asks looks different, so words of a page or of an AI cannot pass for a permission.
struct RequestCard: View {
    let request: ChatRequest
    let actions: CardActions
    /// For the icon of the one it is about.
    var connectors: Connectors?
    /// The page it is about, when the task works on several.
    var page: RequestPage?
    /// Where an answer lands. Nil without a chat around the card.
    var landing: CardLanding?
    /// It just came in. A draft then opens downward from its first line.
    var isNew = false
    @Environment(\.look) private var look
    @State private var showsAll = false

    init(
        request: ChatRequest, actions: CardActions, connectors: Connectors? = nil, page: RequestPage? = nil,
        landing: CardLanding? = nil, isNew: Bool = false
    ) {
        self.request = request
        self.actions = actions
        self.connectors = connectors
        self.page = page
        self.landing = landing
        self.isNew = isNew
    }

    init(request: ChatRequest, answer: @escaping (String) -> Void) {
        self.init(request: request, actions: CardActions(answer: answer))
    }

    var body: some View {
        if request.kind.isOfAI {
            VStack(alignment: .leading, spacing: 8) {
                if request.answer == nil, page != nil || request.waiting > 0 { place }
                AskCard(request: request, actions: actions, landing: landing)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if let answer = request.answer { answered(answer) }
                if request.answer == nil || showsAll { card.modifier(Unrolls(isOn: isNew && request.draft != nil && !showsAll)) }
            }
            .modifier(FoldsAway(isAnswered: request.answer != nil, isOn: request.draft != nil) { card })
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(heading): \(request.text)")
            // The same in every theme, so nobody has to wonder who asks.
            .themed(nil).environment(\.look, look)
        }
    }

    /// The card is always Nua's. It says for whom, when that is another app.
    private var heading: String { request.asker.map { say("Nua asks for \($0)") } ?? say("Nua asks") }

    /// Which page asks, and how many questions there are.
    private var place: some View {
        HStack(spacing: 7) {
            if let page {
                SiteIcon(site: page.site, size: 16, store: page.store)
                // The site comes first. The title is words of the page, so they are shown as such.
                Text(page.site).words(12, .semibold).foregroundStyle(Theme.ink).lineLimit(1).layoutPriority(1)
                Text("“\(page.name)”").words(12).foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 0)
            if request.waiting > 0 {
                Text(say("1 of \(request.waiting + 1)")).words(12, .medium).monospacedDigit().foregroundStyle(Theme.quiet)
                    .accessibilityLabel(say("Question 1 of \(request.waiting + 1)"))
            }
        }
    }

    private static let radius = Theme.sheetRadius
    /// The few distances every card has: inside its edge, between two parts, above its buttons, and between a heading and
    /// its line.
    static let inset: CGFloat = 16, part: CGFloat = 12, foot: CGFloat = 16, line: CGFloat = 4

    /// It stands out from everything else in a chat: a surface of its own that is nearer, and the shield of Nua.
    private var card: some View {
        let isOpen = request.answer == nil
        return VStack(alignment: .leading, spacing: Self.part) {
            if isOpen, page != nil || request.waiting > 0 { place }
            HStack(alignment: .top, spacing: Self.part) {
                // No set of a theme changes this one.
                Image(systemName: "checkmark.shield.fill").font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isOpen ? Theme.onAccent : Theme.accent).frame(width: 30, height: 30)
                    .background(Rounded(Theme.buttonRadius).fill(isOpen ? Theme.accent : Theme.accent.opacity(0.13)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Self.line) {
                    Text(heading).words(12, .semibold).foregroundStyle(Theme.accent).accessibilityHidden(true)
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        if let id = request.connector {
                            ConnectorIcon(connectors: connectors, id: id, size: 16).alignmentGuide(.firstTextBaseline) {
                                $0.height - 3
                            }
                        }
                        Text(request.text).words(14, .semibold).foregroundStyle(Theme.ink)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            // What the AI says and what Nua says are two parts.
            if !request.detail.isEmpty {
                Text(isTask ? say("AI says: “\(request.detail)”") : request.detail).words(13).foregroundStyle(Theme.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Self.inset)
        .background {
            let shape = Rounded(Self.radius)
            if isOpen {
                FloatingPanel(shape: shape)
                shape.strokeBorder(DisplayNeeds.shared.increasesContrast ? Theme.accent : Theme.hairline)
            } else {
                shape.fill(Theme.field)
            }
        }
    }

    /// What was decided is one line. A click shows all of it again.
    private func answered(_ answer: String) -> some View {
        Button {
            showsAll.toggle()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "checkmark.shield.fill").font(.system(size: 13)).foregroundStyle(Theme.accent).frame(width: 16)
                Text(answer).words(13, .medium).foregroundStyle(Theme.ink).lineLimit(1).layoutPriority(1)
                Text(request.text).words(13).foregroundStyle(Theme.quiet).lineLimit(1)
                Sign("chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.quiet)
                    .rotationEffect(.degrees(showsAll ? 90 : 0))
            }
            .frame(height: 24).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.985))
        .help(request.detail.isEmpty ? request.text : "\(request.text)\n\(request.detail)")
        .accessibilityLabel(say("You answered: \(answer)"))
        .accessibilityValue(showsAll ? say("Open") : say("Folded"))
    }

    private var isTask: Bool { request.kind == .yourTurn }

    @ViewBuilder private var content: some View {
        switch request.kind {
        case .skill(let old, let new):
            if old == nil {
                Text("\(new.title)\(new.about.isEmpty ? "" : "\n")\(Text(new.about).foregroundStyle(Theme.quiet))")
                    .words(13).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
            SkillCompare(old: old, new: new)
            SkillPowers()
            choices
        case .words(let old, let new):
            SkillCompare(
                old: old.map { SkillWords(title: "", about: "", text: $0) }, new: SkillWords(title: "", about: "", text: new),
                label: old == nil ? say("What is saved") : say("Old and new text"))
            choices
        case .yourTurn: YourTurnContent(actions: actions)
        case .personCheck(let words): PersonCheckContent(words: words, actions: actions)
        case .privateEntry(let field): PrivateContent(field: field, actions: actions)
        case .signIn(let words): SignInContent(words: words, actions: actions)
        case .connector(let words):
            ConnectorContent(
                words: words, mark: connectors?.mark(name: words.name, address: words.address) ?? .letter(words.name),
                ask: connectors?.keyAsk(at: words.address) ?? KeyAsk(service: words.name), actions: actions)
        case .approval:
            if let draft = request.draft { SendDraftView(draft: draft) }
            choices
        case .forms(let forms):
            FormLinesView(forms: forms, icons: actions.icons, show: actions.showPage)
            choices
        case .question, .questions: choices
        }
    }

    @ViewBuilder private var choices: some View {
        if let answer = request.answer {
            Label(answer, sign: "checkmark").words(13, .medium).foregroundStyle(Theme.accent)
                .accessibilityLabel(say("You answered: \(answer)"))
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

/// The foot of a card: see `ButtonFoot`.
struct CardButtons<Buttons: View>: View {
    @ViewBuilder let buttons: Buttons

    var body: some View {
        // Together with the space between two parts.
        FootLayout { buttons }.environment(\.isInFoot, true).padding(.top, RequestCard.foot - RequestCard.part)
    }
}

extension EnvironmentValues {
    /// Its button is as wide as its place there.
    @Entry var isInFoot = false
}

nonisolated struct IsMainButton: LayoutValueKey { static let defaultValue = false }

private nonisolated struct FootLayout: Layout {
    private func places(_ buttons: Subviews, _ room: CGFloat?) -> [ButtonFoot.Place] {
        ButtonFoot.places(
            buttons.map { $0.sizeThatFits(.unspecified).width.rounded(.up) }, main: buttons.firstIndex { $0[IsMainButton.self] },
            in: room ?? .infinity)
    }

    private func height(_ buttons: Subviews) -> CGFloat {
        buttons.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let places = places(subviews, proposal.width), rows = CGFloat((places.map(\.row).max() ?? -1) + 1)
        return CGSize(
            width: places.map { $0.x + $0.width }.max() ?? 0,
            height: rows * height(subviews) + max(0, rows - 1) * ButtonFoot.gap)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let height = height(subviews)
        for place in places(subviews, proposal.width) {
            subviews[place.index].place(
                at: CGPoint(x: bounds.minX + place.x, y: bounds.minY + CGFloat(place.row) * (height + ButtonFoot.gap)),
                proposal: ProposedViewSize(width: place.width, height: height))
        }
    }
}

private struct CardNote: View {
    let text: String
    var isWarning = false

    var body: some View {
        Text(text).words(12).foregroundStyle(isWarning ? Theme.warning : Theme.quiet)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - AI asks

/// A question of the AI. What the person answers moves out of the card and stays as what they said.
private struct AskCard: View {
    let request: ChatRequest
    let actions: CardActions
    let landing: CardLanding?
    @State private var chosen: Set<String> = []
    @State private var own = ""
    /// It is on its way, and nobody answers twice.
    @State private var isSent = false
    @State private var isHovering: String?
    /// Of the options, in the chat. Its own words have the name "".
    @State private var places: [String: CGRect] = [:]

    private var many: Bool { request.kind == .questions }

    var body: some View {
        VStack(alignment: .trailing, spacing: TurnLayout.spacing) {
            // The question stays where it was.
            card(isOpen: request.answer == nil)
                .overlay(alignment: .top) {
                    // Only when somebody saw it asked: the rest of the card fades, and nothing below moves.
                    if let said = request.answer, !places.isEmpty {
                        card(isOpen: true, without: said).fixedSize(horizontal: false, vertical: true).modifier(FadesOut())
                    }
                }
            if let said = request.answer { answered(said) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("AI asks: \(request.text)"))
    }

    @ViewBuilder private func answered(_ said: String) -> some View {
        let bubble = BubbleText(text: said).textSelection(.enabled).accessibilityLabel(say("You answered: \(said)"))
        if let landing {
            bubble.landing(landing.key, said, landing.flights).padding(.leading, BubbleText.room)
        } else {
            bubble.padding(.leading, BubbleText.room)
        }
    }

    /// - Parameter said: On its way out of the card already, together with the question, which stays.
    private func card(isOpen: Bool, without said: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: RequestCard.part) {
            VStack(alignment: .leading, spacing: RequestCard.line) {
                Label(say("AI asks"), sign: "bubble.left").words(12, .medium).foregroundStyle(Theme.quiet)
                    .accessibilityHidden(true)
                Text(request.text).words(14, .semibold).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .opacity(said == nil ? 1 : 0)
            if isOpen {
                if !request.options.isEmpty {
                    VStack(spacing: 4) { ForEach(request.options, id: \.self) { option($0).opacity($0 == said ? 0 : 1) } }
                }
                ownWords
            }
        }
        .padding(RequestCard.inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Rounded(Theme.cardRadius).fill(Theme.field))
        .disabled(isSent)
    }

    private var ownWords: some View {
        HStack(spacing: 8) {
            PromptField(
                say("Your answer"), text: $own, prompt: request.options.isEmpty ? say("Your answer") : say("Something else"),
                axis: .vertical
            )
            .textFieldStyle(.plain).words(13).foregroundStyle(Theme.ink).lineLimit(1...6).onSubmit(send)
            .accessibilityLabel(say("Your answer"))
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(
                Rounded(Theme.buttonRadius).fill(Theme.highlight)
            )
            .modifier(Placed(name: "", places: $places))
            if many || !own.trimmed.isEmpty {
                ChoiceButton(title: say("Send"), isMain: true, action: send).disabled(words.isEmpty)
                    .opacity(words.isEmpty ? 0.5 : 1)
            }
        }
    }

    private func option(_ title: String) -> some View {
        let isChosen = chosen.contains(title)
        return Button {
            if many {
                if isChosen { chosen.remove(title) } else { chosen.insert(title) }
            } else {
                chosen = [title]
                leave(title, from: title)
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                if many {
                    Sign(isChosen ? "checkmark.square.fill" : "square").font(.system(size: 13))
                        .foregroundStyle(isChosen ? Theme.accent : Theme.symbol)
                }
                Text(title).words(14).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(
                Rounded(Theme.buttonRadius).fill(
                    isChosen ? Theme.bubble : isHovering == title ? Theme.hover : Theme.highlight)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.99))
        .pointed { isHovering = $0 ? title : nil }
        .modifier(Placed(name: title, places: $places))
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
        leave(words, from: "")
    }

    private func leave(_ words: String, from place: String) {
        isSent = true
        actions.leaves(words, places[place] ?? .zero)
        actions.answer(words)
    }
}

/// Remembers where something is in the chat.
struct Placed: ViewModifier {
    let name: String
    @Binding var places: [String: CGRect]

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGRect.self) {
            $0.frame(in: .named("chat"))
        } action: {
            places[name] = $0
        }
    }
}

// MARK: - The person does something

private struct YourTurnContent: View {
    let actions: CardActions
    /// Done is where Show the Page just was. A second click meant for that one must not say that it is done.
    @State private var shownAt = -1.0

    var body: some View {
        let isShown = actions.isTabShown()
        CardNote(text: say("AI does not see this tab until you press Done, and never what you type there."))
        CardButtons {
            // The next thing to do is the main one.
            if !isShown { ChoiceButton(title: say("Show the Page"), isMain: true, action: actions.showTab) }
            ChoiceButton(title: say("Done"), isMain: isShown) {
                if CACurrentMediaTime() - shownAt > 0.5 { actions.turnDone(true) }
            }
            ChoiceButton(title: say("I Can’t"), isMain: false) { actions.turnDone(false) }
        }
        // The chat may be made anew beside the page.
        .onAppear { if isShown { shownAt = CACurrentMediaTime() } }
        .onChange(of: isShown) { if isShown { shownAt = CACurrentMediaTime() } }
    }
}

/// Only the person can do it, and nobody has to say that it is done.
private struct PersonCheckContent: View {
    let words: PersonCheckWords
    let actions: CardActions

    var body: some View {
        CardNote(text: say("\(words.maker) checks this. AI cannot do it, and goes on by itself when you have done it."))
        CardButtons {
            ChoiceButton(title: say("Solve"), isMain: true, action: actions.solve)
            ChoiceButton(title: say("Open Page"), isMain: false, action: actions.showTab)
            ChoiceButton(title: say("Skip This Site"), isMain: false) { actions.turnDone(false) }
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
            CardNote(text: say("You did not bring this site into the chat. Check that it is the right one."), isWarning: true)
        }
        VStack(alignment: .leading, spacing: 4) {
            if !field.label.isEmpty { CardNote(text: say("The page calls it “\(field.label)”")) }
            PromptField(say("Private"), text: $text, prompt: say("Only the page gets it"), isSecret: true)
                .textFieldStyle(.plain).words(13).foregroundStyle(Theme.ink).onSubmit(fill)
                .padding(.horizontal, 10).frame(height: 32)
                .background(Rounded(Theme.buttonRadius).fill(Theme.input).strokeBorder(Theme.hairline))
                .accessibilityLabel(say("Private: \(field.label)"))
        }
        CardNote(text: problem ?? say("AI does not see it, and Nua does not keep it."), isWarning: problem != nil)
        CardButtons {
            ChoiceButton(title: say("Fill In"), isMain: true, action: fill).disabled(text.isEmpty || isBusy)
                .opacity(text.isEmpty ? 0.5 : 1)
            ChoiceButton(title: say("Cancel"), isMain: false) { actions.turnDone(false) }
            ChoiceButton(title: say("Show the Page"), isMain: false, action: actions.showTab)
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

/// Nua signs in for AI. It names the site as the app sees it, and macOS asks who is there after any of the buttons.
private struct SignInContent: View {
    let words: SignInWords
    let actions: CardActions
    @State private var logins: [SavedLogin]?
    @State private var scopes: [SignInForAI.Scope] = [.once]
    @State private var chosen: SavedLogin.ID?
    @State private var problem: String?
    @State private var isBusy = false

    var body: some View {
        if !words.isKnown {
            CardNote(text: say("You did not bring this site into the chat. Check that it is the right one."), isWarning: true)
        }
        if let logins {
            if logins.isEmpty {
                CardNote(text: say("The page went to another site."), isWarning: true)
            } else if logins.count == 1 {
                HStack(spacing: 8) {
                    Sign("key").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.symbol).accessibilityHidden(true)
                    Text(name(logins[0])).words(13, .medium).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                }
                .accessibilityElement(children: .combine)
            } else {
                ChoiceMenu(say("Login"), selection: $chosen) {
                    ForEach(logins) { Text(name($0)).tag(Optional($0.id)) }
                }
            }
        }
        CardNote(text: problem ?? note, isWarning: problem != nil)
        CardButtons {
            Group {
                ChoiceButton(title: say("Sign In Once"), isMain: true) { use(.once) }
                if scopes.contains(.task) { ChoiceButton(title: say("For This Task"), isMain: false) { use(.task) } }
                if scopes.contains(.always) { ChoiceButton(title: say("Always Here"), isMain: false) { use(.always) } }
            }
            .disabled(isBusy || login == nil).opacity(isBusy || login == nil ? 0.5 : 1)
            ChoiceButton(title: say("Don’t Sign In"), isMain: false) { actions.turnDone(false) }.disabled(isBusy)
        }
        .task {
            let found = await actions.logins()
            scopes = actions.scopes()
            (logins, chosen) = (found, found.first?.id)
        }
    }

    private var note: String {
        logins != nil && scopes == [.once]
            ? say("Much is at stake on this site, so it is better to sign in yourself. Nua can do it only once.")
            : say("AI can sign in for you without ever seeing your password.")
    }
    private var login: SavedLogin? { logins?.first { $0.id == chosen } }
    private func name(_ login: SavedLogin) -> String { login.username.isEmpty ? say("No username") : login.username }

    private func use(_ scope: SignInForAI.Scope) {
        guard let login, !isBusy else { return }
        isBusy = true
        Task {
            problem = await actions.signIn(login, scope)
            isBusy = false
        }
    }
}

private struct ConnectorContent: View {
    let words: ConnectorWords
    let mark: ServiceMark
    let ask: KeyAsk
    let actions: CardActions
    @State private var key = ""
    @State private var problem: String?
    @State private var isBusy = false

    var body: some View {
        VStack(alignment: .leading, spacing: RequestCard.line) {
            HStack(spacing: 8) {
                ServiceIcon(mark: mark, size: 18)
                Text(words.name).words(13, .semibold).foregroundStyle(Theme.ink).lineLimit(1)
                if !words.isReviewed { NotReviewed() }
            }
            Text(words.address).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink).textSelection(.enabled)
                .lineLimit(3)
            if !words.about.isEmpty { CardNote(text: words.isReviewed ? words.about : say("AI says: “\(words.about)”")) }
        }
        if words.needsKey {
            PromptField(ask.title, text: $key, prompt: ask.prompt, isSecret: true)
                .textFieldStyle(.plain).words(13).foregroundStyle(Theme.ink).onSubmit(setUp).accessibilityLabel(ask.title)
                .padding(.horizontal, 10).frame(height: 32)
                .background(Rounded(Theme.buttonRadius).fill(Theme.input).strokeBorder(Theme.hairline))
            if ask.ways.isEmpty { CardNote(text: KeyWords.general) } else { KeyHelpLines(ask: ask, open: actions.openPage) }
        }
        CardNote(
            text: problem
                ?? (isBusy
                    ? say("Setting it up. If it asks you to sign in, that is in a tab of its own.")
                    : words.needsKey
                        ? say("The key goes to the Mac’s Keychain. AI does not see it.")
                        : say("If it needs a sign-in, its own page opens in a tab.")),
            isWarning: problem != nil)
        CardButtons {
            ChoiceButton(title: say("Set Up"), isMain: true, action: setUp).disabled(isBusy || words.needsKey && key.isEmpty)
                .opacity(isBusy || words.needsKey && key.isEmpty ? 0.5 : 1)
            ChoiceButton(title: say("Not Now"), isMain: false) { actions.turnDone(false) }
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

/// It has its full size from the start, and is uncovered from its first line down. Nothing is laid out again meanwhile.
private struct Unrolls: ViewModifier {
    let isOn: Bool
    @State private var part: CGFloat = 0
    @State private var isDone = false
    @Environment(MotionSettings.self) private var motion

    func body(content: Content) -> some View {
        if !isOn || isDone || motion.effects == .reduced {
            content
        } else {
            content.modifier(Uncovered(part: part))
                .onAppear {
                    withAnimation(motion.move(.message)) {
                        part = 1
                    } completion: {
                        isDone = true
                    }
                }
        }
    }
}

/// The answered card is one line at once, and what follows comes up. The card folds into that line over it.
struct FoldsAway<Card: View>: ViewModifier {
    let isAnswered: Bool
    let isOn: Bool
    @ViewBuilder let card: Card
    @State private var part: CGFloat?
    @Environment(MotionSettings.self) private var motion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topLeading) {
                if let part {
                    card.fixedSize(horizontal: false, vertical: true)
                        .modifier(Uncovered(part: part)).opacity(part)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .onChange(of: isAnswered) { _, isAnswered in
                guard isAnswered, isOn, motion.effects != .reduced else { return }
                part = 1
                withAnimation(motion.move(.message)) {
                    part = 0
                } completion: {
                    part = nil
                }
            }
    }
}

private struct Uncovered: ViewModifier, Animatable {
    var part: CGFloat
    var animatableData: CGFloat {
        get { part }
        set { part = newValue }
    }

    func body(content: Content) -> some View {
        content.mask(alignment: .top) {
            GeometryReader { area in
                // Its shadow is around it.
                Rounded(Theme.cardRadius).padding(.horizontal, -24).padding(.top, -24)
                    .frame(height: 24 + (area.size.height + 24) * max(0, part))
            }
        }
    }
}
