import AppKit
import SelancarCore
import SwiftUI

/// The one input: in the center of a new tab, below a chat, and in the side panel. The same view and the
/// same text the whole way.
final class InputBarView: SurfaceView, ShapesPointer {
    let text: InputTextView
    private let box: InputScrollView
    private let shell: ShellModel
    private let leading: HostView<AnyView>
    private let trailing: HostView<AnyView>
    private let rows: HostView<AnyView>
    private let cards: HostView<AnyView>
    private let drop: HostView<AnyView>
    private let dropModel = DropHint.Model()
    /// The light below follows this: nil without the keyboard, else how much is typed, from 0 to 1.
    var energyChanged: (Double?) -> Void = { _ in }
    private var isFocused = false { didSet { tellEnergy() } }
    private var model: InputModel?
    private var layout: ShellLayout?
    /// Of all the text, also what does not fit.
    private var fullHeight: CGFloat = InputTextView.lineHeight

    /// The button, and the words that say where it leads.
    private static let trailingWidth: CGFloat = 164
    private static let textLeft: CGFloat = 17
    /// The buttons sit in the corners of the input. Without AI there is one line, and the button fills more of it.
    fileprivate static func button(hasAI: Bool) -> (size: CGFloat, gap: CGFloat) { hasAI ? Theme.sendButton : Theme.lineButton }
    private static func radius(hasAI: Bool) -> CGFloat { hasAI ? Theme.inputRadius : Theme.lineRadius }

    init(shell: ShellModel) {
        self.shell = shell
        text = InputTextView.make(shell.space.look.live)
        box = InputScrollView(text)
        func host(_ view: some View) -> HostView<AnyView> { .of(view, shell.motion, shell.space.look, isCalm: true) }
        leading = host(InputPills(shell: shell))
        trailing = host(InputActions(shell: shell))
        rows = host(InputRows(shell: shell))
        cards = host(SharedTabs(shell: shell))
        drop = host(DropHint(model: dropModel))
        super.init(fill: Theme.input, border: Theme.floatingEdge, radius: Self.radius(hasAI: shell.ai.isOn(.chat)))
        for view in [rows, cards, leading, trailing] { addSubview(view) }
        addSubview(box)
        addSubview(drop)
        drop.alphaValue = 0
        // It only says something. What is below it takes the clicks and has the shape of the pointer.
        drop.clickArea = { .zero }
        text.changed = { [unowned self] in
            isTyping = true
            model?.text = text.string
            isTyping = false
            shell.lookForStart()
            measure()
            tellEnergy()
            followTyping()
        }
        text.cursorMoved = { [unowned self] in shell.mention(mention) }
        text.focusChanged = { [unowned self] in isFocused = $0 }
        text.command = { [unowned self] in handle($0) }
        text.commandReturn = { [unowned self] in commandReturn(hasShift: $0) }
        // Files, pictures and long texts become cards.
        text.takesFiles = { [unowned shell] in shell.center != nil && shell.ai.isOn(.chat) }
        text.tookFiles = { [unowned shell] in shell.add($0) }
        text.setAccessibilityIdentifier("input")
        observe()
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func updateLayer() {
        super.updateLayer()
        layer?.shadowColor = Theme.shadow.cg(in: self)
        layer?.shadowOpacity = shell.motion.effects == .full ? 0.13 : 0
        layer?.shadowRadius = 16
        layer?.shadowOffset = CGSize(width: 0, height: 5)
    }

    private func tellEnergy() {
        energyChanged(isFocused ? min(1, 0.25 + Double(text.string.utf16.count) / 60) : nil)
    }

    // MARK: Following the model

    /// The text view is where text is typed. The model follows it, and only a change from elsewhere, such as
    /// sending or another tab, is written back.
    private func observe() {
        isObserving = true
        withObservationTracking {
            takeOver()
            describe()
            _ = shell.inputRows.count
            _ = shell.ai.isOn(.chat)
            isAtWork = shell.view != .start && shell.chat?.isRunning == true
            let input = shell.input
            hasCards =
                input?.editing == nil && shell.ai.isOn(.chat)
                && (!shell.sharedTabs.isEmpty || input?.drafts.isEmpty == false || input?.skill != nil
                    || input?.placeQuestion != nil)
        } onChange: { [weak self] in
            // It says so on the thread that changes something, and that is the main thread.
            MainActor.assumeIsolated {
                self?.isObserving = false
                guard self?.isTyping == false else { return }
                Task {
                    self?.observe()
                    self?.shell.lookForStart()
                    self?.place(with: nil)
                }
            }
        }
    }

    /// The letter comes from here, so nothing has to be written back, and what depends on it follows a frame later.
    private var isTyping = false
    private var isObserving = false
    private var isFollowing = false

    private func followTyping() {
        guard !isFollowing else { return }
        isFollowing = true
        Task {
            await Frame.isOnScreen()
            isFollowing = false
            if !isObserving { observe() }
        }
    }

    /// The text of the tab in view. Observation tells about another tab a moment later, and a letter typed in that
    /// moment would go to the old one. So every arrangement asks for this too.
    private func takeOver() {
        let model = shell.input
        if self.model !== model {
            self.model = model
            text.undoManager?.removeAllActions()
        }
        let wanted = model?.text ?? ""
        if text.string != wanted, !text.hasMarkedText() {
            text.string = wanted
            measure()
            text.showCursor()
            tellEnergy()
        }
    }

    private func describe() {
        let asks = shell.view != .start
        // Addresses would all be underlined.
        if text.isContinuousSpellCheckingEnabled != asks { text.isContinuousSpellCheckingEnabled = asks }
        text.placeholder =
            shell.input?.editing != nil
            ? say("Change the message")
            : asks
                ? (shell.isListOpen && shell.view == .page
                    ? (shell.input?.includesPage == true && shell.pageIsForAI
                        ? say("Ask about this page") : say("Give AI a new task"))
                    : shell.chat == nil
                        ? say("Ask about this page")
                        // It works for another app, and hears only that one.
                        : shell.chat.map { shell.chats?.outside[$0.id] != nil } == true
                            ? say("Ask your AI in a new chat") : say("Reply"))
                : shell.ai.isOn(.chat) ? say("Search, open a site or ask") : say("Search or open a site")
        text.setAccessibilityLabel(asks ? say("Message to AI") : text.placeholder)
        let destination = asks ? nil : shell.inputDestination
        if shell.inputKind != destination?.kind { shell.inputKind = destination?.kind }
        if let title = destination?.title, shell.inputTitle != title { shell.inputTitle = title }
        let help = destination.map { say("Return: \($0.title). Tab changes it.") } ?? ""
        text.setAccessibilityHelp(help)
        // In a chat this is an AI item like any other.
        setAccessibilityIdentifier(asks ? AIMark.prefix + "input" : "input.surface")
    }

    // MARK: Tabs that go with the question

    /// Stop and Send are both there then.
    private var isAtWork = false
    private var hasCards = false { didSet { if hasCards != oldValue { tellHeight() } } }

    /// The "@" that is being typed.
    private var mention: Mention? {
        let selected = text.selectedRange()
        guard selected.length == 0, !text.hasMarkedText(), window?.firstResponder === text else { return nil }
        return Mention(in: text.string, cursor: selected.location)
    }

    func insert(_ added: String) {
        let end = NSRange(location: text.string.utf16.count, length: 0)
        let gap = text.string.isEmpty || text.string.last?.isWhitespace == true ? "" : added.contains("\n") ? "\n" : " "
        guard text.shouldChangeText(in: end, replacementString: gap + added) else { return }
        text.replaceCharacters(in: end, with: gap + added)
        text.didChangeText()
    }

    /// Nothing covers the words, and all of them are in view.
    func isShowing(_ words: String) -> Bool {
        !isHidden && text.alphaValue == 1 && text.string.trimmingCharacters(in: .whitespacesAndNewlines) == words
            && text.textHeight <= textHeight
    }

    func empty() {
        model?.text = ""
        takeOver()
    }

    func removeMention() {
        guard let range = mention?.range else { return }
        let place = NSRange(location: range.lowerBound, length: range.count)
        guard text.shouldChangeText(in: place, replacementString: "") else { return }
        text.replaceCharacters(in: place, with: "")
        text.didChangeText()
    }

    // MARK: Keys

    /// While a list is open and the keyboard is here, the list has these keys.
    private func handleForPicker(_ selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)): shell.picker.move(by: 1)
        case #selector(NSResponder.moveUp(_:)): shell.picker.move(by: -1)
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
            // Nothing is called like that, so it is a message, unless the arrow keys went to the row below.
            if shell.picker.hasNoSkill, !shell.picker.followsSelection { return false }
            shell.pick(shell.picker.selection, addsWords: selector == #selector(NSResponder.insertTab(_:)))
        case #selector(NSResponder.cancelOperation(_:)): shell.refuseMention(mention)
        default: return false
        }
        return true
    }

    private static let forLists: Set<Selector> = [
        #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)), #selector(NSResponder.moveDown(_:)),
        #selector(NSResponder.moveUp(_:)), #selector(NSResponder.cancelOperation(_:)),
    ]

    private func handle(_ selector: Selector) -> Bool {
        if shell.picker.isOpen || shell.picker.search.hasKeysWaiting || !shell.picker.search.isReady,
            Self.forLists.contains(selector), !shell.picker.search.isReady
        {
            // The list is about to be there, or to go. Then it is known who the key is for.
            shell.picker.search.whenReady { [weak self] in _ = self?.handle(selector) }
            return true
        }
        if shell.picker.isOpen, handleForPicker(selector) { return true }
        let isUp = selector == #selector(NSResponder.moveUp(_:))
        if isUp || selector == #selector(NSResponder.moveDown(_:)), !shell.startSearch.isReady {
            shell.startSearch.whenReady { [weak self] in
                guard let self else { return }
                moveRow(by: isUp ? -1 : 1)
            }
            return true
        }
        let count = shell.inputRows.count
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            if makesNewLine { text.insertNewlineIgnoringFieldEditor(nil) } else { shell.submitInput() }
        case #selector(NSResponder.cancelOperation(_:)): shell.escapeInput()
        case #selector(NSResponder.insertTab(_:)) where shell.view == .start && !text.string.isEmpty:
            model?.cycle(shell.destinations(for: text.string))
        case #selector(NSResponder.insertBacktab(_:)) where shell.view == .start && !text.string.isEmpty:
            model?.cycle(shell.destinations(for: text.string), by: -1)
        case #selector(NSResponder.insertTab(_:)): window?.selectNextKeyView(nil)
        case #selector(NSResponder.insertBacktab(_:)): window?.selectPreviousKeyView(nil)
        case #selector(NSResponder.moveDown(_:)) where count > 0: moveRow(by: 1)
        case #selector(NSResponder.moveUp(_:)) where count > 0: moveRow(by: -1)
        case #selector(NSResponder.moveUp(_:)) where text.string.isEmpty: return shell.bringBackMessage()
        default: return false
        }
        return true
    }

    private func moveRow(by step: Int) {
        shell.pointerAtRest = shell.pointerPlace()
        let rows = shell.inputRows
        model?.moveRow(by: step, count: rows.count, from: rows.home(shell.inputDestination?.kind))
    }

    /// A new tab is for addresses too, so there Return always goes.
    private var makesNewLine: Bool { shell.look.returnMakesNewLine && shell.view != .start }

    private func commandReturn(hasShift: Bool) -> Bool {
        if !makesNewLine, hasShift { return false }
        shell.submitInput(inOtherWay: makesNewLine ? hasShift : true)
        return true
    }

    // MARK: Layout

    /// About eight lines, and the whole input never takes more than a third of the window. Two lines always fit.
    private var textHeight: CGFloat {
        let line = InputTextView.lineHeight
        let room = (layout?.window.height ?? 0) / 3 - (inputHeight(ofText: line))
        return min(fullHeight, line * 8, max(line * 2, room + line).rounded(.down))
    }

    private func measure() {
        let old = textHeight
        fullHeight = text.textHeight
        if textHeight != old { tellHeight() }
    }

    private func tellHeight() {
        place(with: nil)
        shell.inputHeight = inputHeight
    }

    /// The input came to another place, where it has other buttons.
    func dissolveButtons(over duration: Double = MotionToken.dissolve, _ pace: FadePace = .easeInOut) {
        for view in [leading, trailing] { view.dissolve(over: duration, pace) }
    }

    private var hasAI: Bool { shell.ai.isOn(.chat) }

    private var cardsHeight: CGFloat { hasCards ? SharedTabs.height + 8 : 0 }

    private var inputHeight: CGFloat { inputHeight(ofText: textHeight) }

    private func inputHeight(ofText height: CGFloat) -> CGFloat {
        let line = hasAI ? ShellLayout.inputHeight : ShellLayout.plainInputHeight
        return line + max(0, height - InputTextView.lineHeight) + cardsHeight
    }

    func arrange(_ layout: ShellLayout, with spring: LayerSpring?, fades: Bool) {
        let isShown = layout.view != .page || layout.isAssistantOpen
        self.layout = layout
        takeOver()
        // Not only when somebody noticed that something changed: that is one picture later.
        describe()
        if isShown { isHidden = false }
        let slides = shell.motion.effects != .reduced
        if !slides { fade(to: isShown ? 1 : 0, over: fades ? MotionToken.fade : nil) } else { alphaValue = 1 }
        place(with: spring, moves: true)
        if fades, isShown { fadeIn(over: MotionToken.fade) }
    }

    private func place(with spring: LayerSpring?, moves: Bool = false) {
        guard let layout else { return }
        let width = layout.input().width, room = max(40, width - Self.textLeft - (hasAI ? 14 : Self.trailingWidth))
        let boxWidth = room + InputTextView.side * 2
        if box.frame.width != boxWidth {
            box.setFrameSize(CGSize(width: boxWidth, height: box.frame.height))
            fullHeight = text.textHeight
        }
        if shell.inputHeight != inputHeight { shell.inputHeight = inputHeight }
        let below = layout.window.height - layout.input(height: inputHeight).maxY - InputRows.padding - 16
        let fitting = min(ShellModel.mostStartRows, max(2, Int(below / InputRows.rowHeight)))
        if layout.view == .start, shell.startRoom != fitting { shell.startRoom = fitting }
        let rowCount = shell.inputRows.count
        let extra = rowCount == 0 ? 0 : CGFloat(rowCount) * InputRows.rowHeight + InputRows.padding
        var target = layout.input(height: inputHeight, slidesOut: shell.motion.effects != .reduced)
        target.size.height += extra
        // Typing grows the input at once. It must not stop a movement that is playing.
        if moves || frame != target {
            if spring == nil, !moves { frame = target } else { move(to: target, with: spring) }
        }

        // With AI the text has a line of its own above the buttons, without it they share one.
        let button = Self.button(hasAI: hasAI)
        round(to: Self.radius(hasAI: hasAI), with: nil)
        let row = CGRect(x: 0, y: inputHeight - button.size - button.gap, width: target.width, height: button.size)
        let boxFrame = CGRect(
            x: Self.textLeft - InputTextView.side, y: hasAI ? 18 + cardsHeight : (inputHeight - textHeight) / 2,
            width: boxWidth, height: textHeight)
        if box.frame != boxFrame {
            let isOther = box.frame.size != boxFrame.size
            box.frame = boxFrame
            if isOther { text.showCursor() }
        }
        cards.isHidden = !hasCards
        // In the corner like the buttons below them, and on the same edge.
        cards.fill(CGRect(x: button.gap, y: button.gap, width: max(0, target.width - button.gap * 2), height: SharedTabs.height))
        leading.isHidden = !hasAI
        // In a chat only the send button is on the right.
        let right =
            layout.view == .start
            ? Self.trailingWidth : button.size * (isAtWork ? 2 : 1) + button.gap * 2 + (isAtWork ? SendButtons.gap : 0)
        leading.fill(CGRect(x: button.gap, y: row.minY, width: max(0, target.width - right - button.gap), height: row.height))
        rows.fill(CGRect(x: 0, y: inputHeight, width: target.width, height: extra))
        drop.fill(CGRect(origin: .zero, size: target.size))
        // Its place belongs to the right edge, so it moves with that edge.
        trailing.move(
            to: CGRect(x: target.width - Self.trailingWidth, y: row.minY, width: Self.trailingWidth, height: row.height),
            with: moves ? spring : nil)
        if textArea != textAreaBefore {
            textAreaBefore = textArea
            window?.invalidateCursorRects(for: self)
        }
    }

    // MARK: Something is held over the chat

    /// The input says what letting go would do, and the light below comes up. Nothing changes its size or place.
    func aim(_ next: ChatDrop?) {
        guard next?.title != dropModel.drop?.title || (next == nil) != (drop.alphaValue == 0) else { return }
        if let next { dropModel.drop = next }
        let isAimedAt = next != nil
        drop.fade(to: isAimedAt ? 1 : 0, over: MotionToken.fade)
        for view in [box, leading, trailing, cards, rows] { view.fade(to: isAimedAt ? 0 : 1, over: MotionToken.fade) }
        if isAimedAt { energyChanged(1) } else { tellEnergy() }
    }
    /// For tests.
    var aimedAt: String? { drop.alphaValue == 0 ? nil : dropModel.drop?.title }

    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(text) }
    /// The text and the empty room beside it. What lies above it and beside it has the arrow.
    private var textArea: CGRect {
        let top = cardsHeight
        return CGRect(x: 0, y: top, width: hasAI ? bounds.width : trailing.frame.minX, height: max(0, box.frame.maxY - top))
    }
    private var textAreaBefore = CGRect.zero
    var pointerShape: (area: CGRect, cursor: NSCursor)? { (textArea, .iBeam) }
    override func resetCursorRects() { addPointerShape() }
}

/// What letting go does, in the place of the text.
private struct DropHint: View {
    @Observable final class Model { var drop: ChatDrop? }
    let model: Model

    var body: some View {
        HStack(spacing: 8) {
            Sign(model.drop?.symbol ?? "plus").font(.system(size: 13, weight: .medium))
            Text(model.drop?.title ?? "").words(14, .medium).lineLimit(1)
        }
        .foregroundStyle(Theme.accent)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Rounded(Theme.inputRadius).fill(Theme.accent.opacity(0.12)))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// What a question comes with, who answers it and what that one may do. Where there is little room the names go
/// away, one after the other.
private struct InputPills: View {
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let _ = WorkCount.built("InputPills")
        ViewThatFits(in: .horizontal) {
            pills(names: 3)
            pills(names: 2)
            pills(names: 1)
            pills(names: 0)
        }
        .buttonStyle(PressStyle(scale: 0.96))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        // What belongs to another tab is there at once.
        .transaction(value: shell.store.activeID) { $0.animation = nil }
        .animation(motion.fade, value: shell.hasPages)
    }

    /// The list of the +, or one that it leads to.
    private var isAdding: Bool {
        let picker = shell.picker
        return [.add, .tabs, .connectors].contains(picker.kind) || picker.searchesSkills
    }

    /// The name of the AI goes last: it says where the words are sent.
    private func pills(names: Int) -> some View {
        HStack(spacing: 2) {
            AIItem(.chat, "add", shell.ai) {
                Button {
                    shell.togglePicker(.add)
                } label: {
                    Pill(title: nil, isOpen: isAdding) {
                        Sign("plus").font(.system(size: 14))
                    }
                }
                .hoverLabel(say("Add"), detail: say("Files, tabs, skills or connectors"))
                .accessibilityLabel(say("Add to the question"))
            }
            if shell.pageIsForAI, shell.center != nil, let input = shell.input, !shell.worksElsewhere {
                AIItem(.chat, "thisPage", shell.ai) {
                    Button {
                        input.includesPage.toggle()
                    } label: {
                        Pill(title: names > 2 ? say("This page") : nil, isOpen: false, isOn: input.includesPage) {
                            Sign(input.includesPage ? "doc.text.fill" : "doc.text").font(
                                .system(size: 12.5))
                        }
                    }
                    .hoverLabel(
                        input.includesPage ? say("This page is shared") : say("This page is not shared"),
                        detail: input.includesPage ? say("Click to leave it out") : say("Click to add it")
                    )
                    .accessibilityLabel(say("This page"))
                    .accessibilityValue(input.includesPage ? say("Shared") : say("Not shared"))
                }
            }
            let connectors = shell.chosenConnectors
            if !connectors.isEmpty {
                AIItem(.connectors, "connectors", shell.ai) {
                    let title = connectors.count == 1 ? connectors[0].name : say("\(connectors.count) connectors")
                    Button {
                        shell.togglePicker(.connectors)
                    } label: {
                        Pill(title: names > 2 ? title : nil, isOpen: shell.picker.kind == .connectors) {
                            HStack(spacing: 3) {
                                ForEach(connectors.prefix(3)) {
                                    ConnectorIcon(connectors: shell.center?.connectors, id: $0.id, size: 14)
                                }
                            }
                        }
                    }
                    .help(say("This chat may use \(say(all: connectors.map(\.name)))"))
                    .accessibilityLabel(say("Connectors of this chat: \(say(all: connectors.map(\.name)))"))
                }
            }
            AIItem(.chat, "choice", shell.ai) {
                Button {
                    shell.togglePicker(.providers)
                } label: {
                    Pill(
                        title: names > 0 ? shell.currentAIName : nil,
                        isOpen: shell.picker.kind == .providers && shell.picker.setting == nil
                    ) {
                        ProviderIcon(provider: shell.currentProvider, size: 14)
                    }
                }
                .help(say("Who answers"))
                .accessibilityLabel(say("AI that answers: \(shell.currentAIName)"))
            }
            if shell.center != nil {
                AIItem(.browsing, "permission", shell.ai) {
                    let permission = shell.permission
                    Button {
                        shell.togglePicker(.permission)
                    } label: {
                        Pill(
                            title: names > 1 ? permission.short : nil, isOpen: shell.picker.kind == .permission,
                            isOn: permission == .fullAccess
                        ) {
                            Sign(permission.symbol).font(.system(size: 12))
                        }
                    }
                    .hoverLabel(permission.title, detail: permission.summary)
                    .accessibilityLabel(say("What AI may do: \(permission.title)"))
                }
            }
        }
        .fixedSize()
    }
}

/// Quiet words in the input. What they stand on shows only for the pointer and while their list is open.
private struct Pill<Icon: View>: View {
    let title: String?
    let isOpen: Bool
    /// Something that is switched on.
    var isOn = false
    @ViewBuilder let icon: Icon
    @State private var isHovering = false

    var body: some View {
        let height = InputBarView.button(hasAI: true).size
        HStack(spacing: 6) {
            icon
            if let title { Text(title).words(12.5).lineLimit(1).frame(maxWidth: 170).fixedSize() }
        }
        .foregroundStyle(isOn ? Theme.accent : isHovering || isOpen ? Theme.ink : Theme.quiet)
        .padding(.horizontal, title == nil ? 0 : 8)
        .frame(minWidth: height).frame(height: height)
        .background(
            Rounded(Theme.buttonRadius)
                .fill(isHovering || isOpen ? Theme.hover : .clear)
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
    }
}

/// The tabs, files and pictures that go with the question. More than three tabs are one card, and what does not fit
/// can be scrolled to.
private struct SharedTabs: View {
    static let height: CGFloat = 28
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion
    /// The card that is looked at.
    @State private var looksAt: AnyHashable?
    @State private var look = DraftPreview.Look.nothing

    var body: some View {
        let _ = WorkCount.built("SharedTabs")
        let tabs = shell.sharedTabs
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                if let question = shell.input?.placeQuestion {
                    PlaceAnswers(shell: shell, question: question).transition(.opacity)
                } else if let skill = shell.input?.skill {
                    card(title: skill.title, remove: say("Remove the skill \(skill.title)")) {
                        withAnimation(motion.morph(.entry)) { shell.input?.follow(nil) }
                    } icon: {
                        SkillIcon(
                            sites: skill.sites, id: shell.skills?[skill.id]?.galleryID ?? "", size: 14, color: Theme.accent)
                    } more: {
                        SkillPlaceMenu(shell: shell, skill: skill)
                    }
                    .help(skill.about)
                    .transition(.opacity)
                }
                if tabs.count > 3 {
                    card(title: say("\(tabs.count) tabs"), remove: say("Remove all tabs"), action: shell.removeShared) {
                        Sign("square.on.square").font(.system(size: 11)).foregroundStyle(Theme.symbol)
                    } open: {
                        shell.togglePicker(.tabs)
                    }
                } else {
                    ForEach(tabs) { tab in
                        card(title: tab.displayTitle, remove: say("Remove \(tab.displayTitle)")) {
                            shell.toggleShared(tab.id)
                        } icon: {
                            TabIcon(shell: shell, id: tab.id, name: tab.url?.siteName ?? tab.title, size: 14)
                        } open: {
                            looksAt = tab.id
                        }
                        .popover(isPresented: isLooking(at: tab.id), arrowEdge: .top) { TabPreview(shell: shell, tab: tab) }
                        .transition(.opacity)
                    }
                }
                ForEach(shell.input?.drafts ?? []) { draft in
                    let problem = shell.problem(of: draft)
                    card(title: draft.name, note: problem, remove: say("Remove \(draft.name)")) {
                        shell.remove(draft)
                    } icon: {
                        DraftIcon(draft: draft)
                    } open: {
                        Task { (look, looksAt) = (await DraftPreview.read(draft), draft.id) }
                    }
                    .popover(isPresented: isLooking(at: draft.id), arrowEdge: .top) { DraftPreview(draft: draft, look: look) }
                    .transition(.opacity)
                }
            }
        }
        .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
        .transaction(value: shell.store.activeID) { $0.animation = nil }
        .animation(motion.fade, value: shell.input?.skill)
        .animation(motion.fade, value: tabs.map(\.id))
        .animation(motion.fade, value: shell.input?.drafts.map(\.id))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("What the question comes with"))
        .accessibilityIdentifier(AIMark.prefix + "sharedTabs")
    }

    private func isLooking(at id: AnyHashable) -> Binding<Bool> {
        Binding(get: { looksAt == id }, set: { if !$0, looksAt == id { looksAt = nil } })
    }

    private func card(
        title: String, note: String? = nil, remove: String, action: @escaping () -> Void, @ViewBuilder icon: () -> some View,
        @ViewBuilder more: () -> some View = { EmptyView() }, open: (() -> Void)? = nil
    ) -> some View {
        let short = title.count > 26 ? title.prefix(25).trimmingCharacters(in: .whitespaces) + "…" : title
        return HStack(spacing: 6) {
            HStack(spacing: 6) {
                icon()
                Text(short).words(12).foregroundStyle(note == nil ? Theme.ink : Theme.quiet).lineLimit(1)
                if let note { Text(note).words(11).foregroundStyle(Theme.warning).lineLimit(1) }
            }
            .contentShape(Rectangle())
            .onTapGesture { open?() }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(open == nil ? [] : .isButton)
            .accessibilityAction { open?() }
            more()
            RowButton(symbol: "xmark", label: remove, size: RowButton.compact, action: action)
        }
        .padding(.leading, 8).padding(.trailing, 5).frame(height: Self.height)
        .background(
            Rounded(8).fill(Theme.field)
                .strokeBorder(DisplayNeeds.shared.increasesContrast ? Theme.hairline : .clear)
        )
        .help(note.map { "\(title). \($0)" } ?? title)
        .fixedSize()
    }
}

/// "Where is your mail?" with an answer for each service. Nothing was sent to an AI yet.
private struct PlaceAnswers: View {
    let shell: ShellModel
    let question: InputModel.PlaceQuestion

    var body: some View {
        let words = question.need?.question ?? SkillService.question(question.services)
        HStack(spacing: 6) {
            Text(words).words(12.5, .medium).foregroundStyle(Theme.ink).fixedSize()
            ForEach(question.services) { service in
                Button {
                    shell.answerPlace(service)
                } label: {
                    HStack(spacing: 5) {
                        SkillIcon(sites: service.sites, size: 14)
                        Text(service.name).words(12).lineLimit(1)
                    }
                }
                .buttonStyle(.quiet).fixedSize()
            }
            if question.need?.isRole == true { Button(say("None")) { shell.answerNone() }.buttonStyle(.quiet).fixedSize() }
            RowButton(symbol: "xmark", label: say("Not now"), size: RowButton.compact) { shell.answerPlace(nil) }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("\(question.skill.title). \(words)")
        .onAppear { AccessibilityNotification.Announcement(words).post() }
    }
}

/// Where the skill will work, and a click chooses another place. Nothing for a skill that works everywhere.
private struct SkillPlaceMenu: View {
    let shell: ShellModel
    let skill: SkillItem

    var body: some View {
        if let place = shell.place(of: skill) {
            let words = words(place)
            Menu {
                if !skill.needs.isEmpty {
                    needs(routes(of: place))
                } else if case .all = place {
                    ForEach(skill.services) { service in
                        // Only what they are. AI opens them when it needs them.
                        Label(service.name, sign: isOpen(service) ? "checkmark" : "globe")
                    }
                } else {
                    ForEach(shell.tabs(for: skill).prefix(12)) { tab in
                        choice(
                            tab.id == shell.store.activeID && shell.view == .page ? say("This page") : tab.displayTitle,
                            place == .tab(tab.id)
                        ) { shell.input?.skillPlace = .tab(tab.id) }
                    }
                    if shell.ai.isOn(.browsing) {
                        Divider()
                        ForEach(skill.services) { service in
                            choice(say("Open \(service.name)"), place == .opens(service.start)) { shell.choosePlace(service) }
                        }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    ForEach(routes(of: place).filter(\.isUsed)) { route in
                        if let service = route.service { SkillIcon(sites: service.sites, size: 13) }
                    }
                    Text(words).words(11.5).lineLimit(1)
                    Sign("chevron.down").font(.system(size: 7, weight: .semibold))
                }
                .foregroundStyle(Theme.quiet).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help(say("Where this skill works. Click to choose another place."))
            .accessibilityLabel(say("Where it works")).accessibilityValue(words)
        }
    }

    private func routes(of place: SkillPlace) -> [SkillRoute] { if case .uses(let routes) = place { routes } else { [] } }

    /// Every service it works with, and how it gets there. Each can be left out of this message.
    @ViewBuilder private func needs(_ routes: [SkillRoute]) -> some View {
        ForEach(skill.needs) { need in
            let route = routes.first { $0.id == need.id }
            Section(need.isRole ? need.title : skill.needs.count == 1 ? say("Where it works") : need.title) {
                ForEach(need.services) { service in
                    choice(way(service, route), route?.isUsed == true && route?.service?.id == service.id) {
                        shell.input?.leftOut.remove(need.id)
                        if need.isRole { shell.choose(service, for: need) } else { shell.choosePlace(service) }
                    }
                }
                if skill.needs.count == 1 {
                    ForEach(shell.tabs(for: skill).prefix(12)) { tab in
                        choice(tab.displayTitle, shell.input?.skillPlace == .tab(tab.id)) {
                            shell.input?.skillPlace = .tab(tab.id)
                        }
                    }
                } else if !need.isNeeded {
                    choice(say("Not this time"), shell.input?.leftOut.contains(need.id) == true) {
                        if shell.input?.leftOut.remove(need.id) == nil { shell.input?.leftOut.insert(need.id) }
                    }
                }
            }
        }
    }

    private func way(_ service: SkillService, _ route: SkillRoute?) -> String {
        if let id = service.connector, shell.readyConnectors[id] != nil { return say("\(service.name), with its connector") }
        return say("\(service.name), on its page")
    }

    private func isOpen(_ service: SkillService) -> Bool { shell.tabs(for: skill).contains { service.has($0.url) } }

    private func choice(_ title: String, _ isOn: Bool, _ choose: @escaping () -> Void) -> some View {
        Toggle(title, isOn: Binding(get: { isOn }, set: { _ in choose() }))
    }

    private func words(_ place: SkillPlace) -> String {
        switch place {
        case .opens(let url): return say("opens \(skill.services.first { $0.start == url }?.name ?? url.siteName)")
        case .all: return say(skill.services.count, "1 site", "\(skill.services.count) sites")
        case .unclear, .asks: return say("choose a site")
        case .missing(let names): return say("needs \(say(all: names))")
        case .uses(let routes):
            let used = routes.filter(\.isUsed)
            guard used.count == 1 else { return say("\(used.count) services") }
            if let tab = used[0].tab { return self.words(.tab(tab)) }
            return used[0].way == .page ? say("opens \(used[0].name)") : say("uses \(used[0].name)")
        case .closed(let services):
            return say("open \(skill.opensAll ? say(all: services.map(\.name)) : say(oneOf: services.map(\.name))) first")
        case .tab(let id) where id == shell.store.activeID && shell.view == .page: return say("this page")
        case .tab(let id):
            let title = shell.store.tabs[id]?.displayTitle ?? ""
            return title.count > 22 ? title.prefix(21).trimmingCharacters(in: .whitespaces) + "…" : title
        }
    }
}

/// A small look at a picture, or the kind of a file.
private struct DraftIcon: View {
    let draft: Draft
    @State private var picture: NSImage?

    var body: some View {
        Group {
            if let picture {
                Image(nsImage: picture).resizable().scaledToFill().frame(width: 18, height: 18)
                    .clipShape(Rounded(4))
            } else {
                Sign(draft.isPicture ? "photo" : draft.mime == "application/pdf" ? "doc.richtext" : "doc.text")
                    .font(.system(size: 11)).foregroundStyle(Theme.symbol).frame(width: 18)
            }
        }
        .accessibilityHidden(true)
        .task { if draft.isPicture { picture = await Picture.small(draft.content) } }
    }
}

extension Destination.Kind {
    var symbol: String {
        switch self {
        case .open: "globe"
        case .search: "magnifyingglass"
        case .ask: "bubble.left"
        }
    }
}

/// Where Enter goes, and the way to change it. In a chat, the button that sends or stops.
private struct InputActions: View {
    let shell: ShellModel

    var body: some View {
        let _ = WorkCount.built("InputActions")
        let button = InputBarView.button(hasAI: shell.ai.isOn(.chat))
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            if shell.view == .start {
                let row = shell.input?.row.flatMap { row in
                    let rows = shell.inputRows
                    return rows.indices.contains(row) ? rows[row] : nil
                }
                let now = shell.returnButton(row, shell.inputKind, shell.inputTitle)
                DestinationButton(face: now.face, title: now.title, size: button.size, hasAI: shell.ai.isOn(.chat)) {
                    shell.submitInput()
                }
            } else {
                AIItem(.chat, "send", shell.ai) { SendButtons(shell: shell, size: button.size) }
            }
        }
        .padding(.trailing, button.gap)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Goes where Return goes, and says where that is: "Google ↩", "Open ↩", or the round arrow for AI. Its right edge and its
/// height stay where they are. It only takes the accent color once there is something to send.
struct DestinationButton: View {
    let face: ReturnFace
    /// What it does, in full.
    let title: String
    let size: CGFloat
    /// Without AI there is only searching and opening.
    let hasAI: Bool
    let action: () -> Void

    var body: some View {
        let _ = WorkCount.built("DestinationButton")
        Button(action: action) {
            label
                .contentShape(Rectangle())
                // Another place is there in one step. Only pressing moves.
                .transaction(value: face) { $0.animation = nil }
        }
        .buttonStyle(PressStyle(scale: 0.96))
        .disabled(face == .quiet)
        .help(face == .quiet ? "" : say("Tab changes where Return goes"))
        .accessibilityLabel(title)
        .accessibilityHidden(face == .quiet)
        .accessibilityIdentifier(face == .arrow || (face == .quiet && hasAI) ? AIMark.prefix + "destination" : "destination")
    }

    @ViewBuilder private var label: some View {
        switch face {
        case .quiet: Sign(hasAI ? "arrow.up" : "magnifyingglass").modifier(SendLook(size: size, isActive: false, isMain: true))
        case .arrow: Sign("arrow.up").modifier(SendLook(size: size, isActive: true, isMain: true))
        case .sign: Sign("return").modifier(SendLook(size: size, isActive: true, isMain: true))
        case .place(let name):
            HStack(spacing: 5) {
                Text(name).words(size < 28 ? 12 : 13, .semibold).lineLimit(1)
                Sign("return").font(.system(size: 10, weight: .semibold)).opacity(Theme.presence(0.75))
            }
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, size * 0.4)
            .frame(height: size)
            .background(Rounded.circle(size).fill(Theme.accent))
        }
    }
}

/// Send, or Stop while AI works. With something typed both are there: Stop stays where it is, and Send comes beside it.
struct SendButtons: View {
    static let gap: CGFloat = 6
    let shell: ShellModel
    let size: CGFloat
    @Environment(MotionSettings.self) private var motion
    /// Send is where Stop just was. A click meant for Stop must not send.
    @State private var stoppedAt = -1.0

    var body: some View {
        let _ = WorkCount.built("SendButtons")
        let isEditing = shell.input?.editing != nil
        let hasText = shell.input.map { !$0.isEmpty || !$0.drafts.isEmpty || $0.skill != nil } ?? false
        let stops = shell.chat?.isRunning == true
        HStack(spacing: Self.gap) {
            if stops, hasText {
                SendWhileWorking(shell: shell, size: size, isEditing: isEditing).transition(.opacity)
            }
            Button {
                if stops {
                    shell.stopAnswer()
                } else if CACurrentMediaTime() - stoppedAt > 0.5 {
                    shell.submitInput()
                }
            } label: {
                ZStack {
                    Sign(isEditing ? "checkmark" : "arrow.up").opacity(stops ? 0 : 1).scaleEffect(stops ? 0.5 : 1)
                    Rounded(2.5).frame(width: 10, height: 10)
                        .opacity(stops ? 1 : 0).scaleEffect(stops ? 1 : 0.5)
                }
                .modifier(SendLook(size: size, isActive: stops || hasText, isMain: !stops || !hasText))
            }
            .buttonStyle(PressStyle())
            .disabled(!stops && !hasText)
            .hoverLabel(
                stops ? say("Stop") : isEditing ? say("Save") : say("Send"),
                keys: stops ? shell.keys(.stopAnswer) : shell.look.returnMakesNewLine ? "⌘↩" : "↩"
            )
            .accessibilityLabel(stops ? say("Stop") : isEditing ? say("Save the message") : say("Send"))
        }
        .onChange(of: stops) { if !stops { stoppedAt = CACurrentMediaTime() } }
        .transaction(value: shell.store.activeID) { $0.animation = nil }
        .animation(motion.fade, value: stops)
        .animation(motion.fade, value: hasText)
    }
}

private struct SendLook: ViewModifier {
    let size: CGFloat
    let isActive: Bool
    /// The one that Return is for.
    let isMain: Bool

    func body(content: Content) -> some View {
        content.words(14, .semibold)
            .foregroundStyle(isActive ? isMain ? Theme.onAccent : Theme.ink : Theme.quiet)
            .frame(width: size, height: size)
            .background(
                Rounded.circle(size).fill(isActive && isMain ? Theme.accent : Theme.field)
            )
            .contentShape(Rectangle())
    }
}

/// A click does what Return does. Holding it or a right click offers both ways.
private struct SendWhileWorking: View {
    let shell: ShellModel
    let size: CGFloat
    let isEditing: Bool

    var body: some View {
        if isEditing {
            Button {
                shell.submitInput()
            } label: {
                face("checkmark")
            }.buttonStyle(PressStyle())
                .hoverLabel(say("Save")).accessibilityLabel(say("Save the message"))
        } else {
            let waits = shell.look.sendsWhenDone, line = shell.look.returnMakesNewLine
            Menu {
                ways
            } label: {
                face("arrow.up")
            } primaryAction: {
                shell.submitInput()
            }
            .menuStyle(.button).buttonStyle(PressStyle()).menuIndicator(.hidden).fixedSize()
            .contextMenu { ways }
            .hoverLabel(
                waits ? say("Send when done") : say("Send now"), keys: line ? "⌘↩" : "↩",
                detail: waits
                    ? say("Send now: \(line ? "⇧⌘↩" : "⌘↩"), or hold") : say("Send when done: \(line ? "⇧⌘↩" : "⌘↩"), or hold")
            )
            .accessibilityLabel(waits ? say("Send when done") : say("Send now"))
            .accessibilityHint(say("Opens a choice when held"))
        }
    }

    @ViewBuilder private var ways: some View {
        let waits = shell.look.sendsWhenDone
        Button(say("Send Now")) { shell.submitInput(inOtherWay: waits) }
        Button(say("Send When Done")) { shell.submitInput(inOtherWay: !waits) }
    }

    private func face(_ symbol: String) -> some View {
        Sign(symbol).modifier(SendLook(size: size, isActive: true, isMain: true))
    }
}

/// Open tabs and commands that match what is typed in a new tab.
private struct InputRows: View {
    static let rowHeight: CGFloat = 36
    static let padding: CGFloat = 8
    let shell: ShellModel

    var body: some View {
        let _ = WorkCount.built("InputRows")
        let rows = shell.inputRows, kind = shell.inputKind
        let selected = shell.markedIndex
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                CommandBarRow(
                    shell: shell, item: item, isSelected: index == selected,
                    keys: rows.keys(of: index, now: kind, chosen: selected),
                    radius: Corner.radius(in: Theme.inputRadius, gap: Self.padding)
                ) { shell.run(item.action, from: .pointer) }
                .equatable()
                .frame(height: Self.rowHeight)
            }
        }
        .padding(.horizontal, Self.padding)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
