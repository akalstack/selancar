import AppKit
import SelancarCore
import SwiftUI

/// The one input: in the center of a new tab, below a chat, and in the side panel. The same view and the
/// same text the whole way.
final class InputBarView: SurfaceView {
    let text = InputTextView.make()
    private let shell: ShellModel
    private let leading: HostView<AnyView>
    private let trailing: HostView<AnyView>
    private let rows: HostView<AnyView>
    private let cards: HostView<AnyView>
    /// The light below follows this: nil without the keyboard, else how much is typed, from 0 to 1.
    var energyChanged: (Double?) -> Void = { _ in }
    private var isFocused = false { didSet { tellEnergy() } }
    private var model: InputModel?
    private var layout: ShellLayout?
    private var textHeight: CGFloat = 18

    private static let trailingWidth: CGFloat = 150
    private static let textLeft: CGFloat = 17
    /// The buttons sit in the corners of the input. Without AI there is one line, and the button fills more of it.
    fileprivate static func button(hasAI: Bool) -> (height: CGFloat, gap: CGFloat, radius: CGFloat) {
        let height: CGFloat = hasAI ? 30 : 36
        let gap = hasAI ? 8 : Corner.gap(of: height, in: ShellLayout.plainInputHeight)
        return (height, gap, Corner.radius(in: Theme.inputRadius, gap: gap))
    }

    init(shell: ShellModel) {
        self.shell = shell
        func host(_ view: some View) -> HostView<AnyView> { HostView(rootView: AnyView(view.stageEnvironment(shell.motion))) }
        leading = host(InputPills(shell: shell))
        trailing = host(InputActions(shell: shell))
        rows = host(InputRows(shell: shell))
        cards = host(SharedTabs(shell: shell))
        super.init(fill: Theme.input, border: Theme.hairline, radius: Theme.inputRadius)
        for view in [rows, cards, leading, trailing] { addSubview(view) }
        addSubview(text)
        text.changed = { [unowned self] in
            model?.text = text.string
            measure()
            tellEnergy()
        }
        text.cursorMoved = { [unowned self] in shell.mention(mention) }
        text.focusChanged = { [unowned self] in isFocused = $0 }
        text.command = { [unowned self] in handle($0) }
        text.setAccessibilityIdentifier("input")
        observe()
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func updateLayer() {
        super.updateLayer()
        layer?.shadowColor = NSColor(Theme.shadow).cgColor
        layer?.shadowOpacity = shell.motion.effects == .full ? 0.14 : 0
        layer?.shadowRadius = 18
        layer?.shadowOffset = CGSize(width: 0, height: 8)
    }

    private func tellEnergy() {
        energyChanged(isFocused ? min(1, 0.25 + Double(text.string.utf16.count) / 60) : nil)
    }

    // MARK: Following the model

    /// The text view is where text is typed. The model follows it, and only a change from elsewhere, such as
    /// sending or another tab, is written back.
    private func observe() {
        withObservationTracking {
            takeOver()
            describe()
            _ = shell.inputRows.count
            _ = shell.ai.isOn(.chat)
            hasCards = shell.ai.isOn(.chat) && !shell.sharedTabs.isEmpty
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.observe()
                self?.place(with: nil)
            }
        }
    }

    /// The text of the tab in view. Observation tells about another tab a moment later, and a letter typed in that
    /// moment would go to the old one. So every arrangement asks for this too.
    private func takeOver() {
        let model = shell.tab?.input
        if self.model !== model {
            self.model = model
            text.undoManager?.removeAllActions()
        }
        let wanted = model?.text ?? ""
        if text.string != wanted, !text.hasMarkedText() {
            text.string = wanted
            measure()
            tellEnergy()
        }
    }

    private func describe() {
        let asks = shell.view != .start
        text.placeholder =
            asks ? "Reply" : shell.ai.isOn(.chat) ? "Search, open a site or ask" : "Search or open a site"
        text.setAccessibilityLabel(asks ? "Message to AI" : text.placeholder)
        let destination = asks ? nil : shell.inputDestination
        let help = destination.map { "Return: \($0.kind.title). Tab changes it." } ?? ""
        text.setAccessibilityHelp(help)
        // In a chat this is an AI item like any other.
        setAccessibilityIdentifier(asks ? AIMark.prefix + "input" : "input.surface")
    }

    // MARK: Tabs that go with the question

    private var hasCards = false { didSet { if hasCards != oldValue { tellHeight() } } }

    /// The "@" that is being typed.
    private var mention: Mention? {
        let selected = text.selectedRange()
        guard selected.length == 0, !text.hasMarkedText(), window?.firstResponder === text else { return nil }
        return Mention(in: text.string, cursor: selected.location)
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
            shell.pick(shell.picker.selection)
        case #selector(NSResponder.cancelOperation(_:)): shell.refuseMention(mention)
        default: return false
        }
        return true
    }

    private func handle(_ selector: Selector) -> Bool {
        if shell.picker.isOpen, handleForPicker(selector) { return true }
        let count = shell.inputRows.count
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): shell.submitInput()
        case #selector(NSResponder.cancelOperation(_:)): shell.escapeInput()
        case #selector(NSResponder.insertTab(_:)) where shell.view == .start && !text.string.isEmpty:
            model?.cycle(shell.destinations(for: text.string))
        case #selector(NSResponder.insertBacktab(_:)) where shell.view == .start && !text.string.isEmpty:
            model?.cycle(shell.destinations(for: text.string), by: -1)
        case #selector(NSResponder.insertTab(_:)): window?.selectNextKeyView(nil)
        case #selector(NSResponder.insertBacktab(_:)): window?.selectPreviousKeyView(nil)
        case #selector(NSResponder.moveDown(_:)) where count > 0: model?.moveRow(by: 1, count: count)
        case #selector(NSResponder.moveUp(_:)) where count > 0: model?.moveRow(by: -1, count: count)
        default: return false
        }
        return true
    }

    // MARK: Layout

    private func measure() {
        let height = min(text.textHeight, 20 * 7)
        guard height != textHeight else { return }
        textHeight = height
        tellHeight()
    }

    private func tellHeight() {
        place(with: nil)
        shell.inputHeight = inputHeight
    }

    private var hasAI: Bool { shell.ai.isOn(.chat) }

    private var cardsHeight: CGFloat { hasCards ? SharedTabs.height + 8 : 0 }

    private var inputHeight: CGFloat {
        let line = hasAI ? ShellLayout.inputHeight : ShellLayout.plainInputHeight
        return line + max(0, textHeight - InputTextView.lineHeight) + cardsHeight
    }

    func arrange(_ layout: ShellLayout, with spring: LayerSpring?, fades: Bool) {
        let isShown = layout.view != .page || layout.isAssistantOpen
        self.layout = layout
        takeOver()
        if isShown { isHidden = false }
        let slides = shell.motion.effects != .reduced
        if !slides { fade(to: isShown ? 1 : 0, over: MotionToken.fade) } else { alphaValue = 1 }
        place(with: spring, moves: true)
        if fades, isShown { fadeIn(over: MotionToken.fade) }
    }

    private func place(with spring: LayerSpring?, moves: Bool = false) {
        guard let layout else { return }
        if shell.inputHeight != inputHeight { shell.inputHeight = inputHeight }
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
        let row = CGRect(x: 0, y: inputHeight - button.height - button.gap, width: target.width, height: button.height)
        let textFrame = CGRect(
            x: Self.textLeft, y: hasAI ? 16 + cardsHeight : (inputHeight - textHeight) / 2,
            width: max(40, target.width - Self.textLeft - (hasAI ? 14 : Self.trailingWidth)), height: textHeight)
        if text.frame != textFrame { text.frame = textFrame }
        cards.isHidden = !hasCards
        cards.frame = CGRect(x: 10, y: 10, width: max(0, target.width - 20), height: SharedTabs.height)
        leading.isHidden = !hasAI
        // In a chat only the send button is on the right.
        let right = layout.view == .start ? Self.trailingWidth : button.height + button.gap * 2
        leading.frame = CGRect(x: button.gap, y: row.minY, width: max(0, target.width - right - button.gap), height: row.height)
        rows.frame = CGRect(x: 0, y: inputHeight, width: target.width, height: extra)
        // Its place belongs to the right edge, so it moves with that edge.
        trailing.move(
            to: CGRect(x: target.width - Self.trailingWidth, y: row.minY, width: Self.trailingWidth, height: row.height),
            with: moves ? spring : nil)
    }

    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(text) }
    override func resetCursorRects() {
        addCursorRect(CGRect(x: 0, y: 0, width: bounds.width, height: text.frame.maxY), cursor: .iBeam)
    }
}

/// What a question comes with, and who answers it. Where there is little room the names go away, one after the other.
private struct InputPills: View {
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        ViewThatFits(in: .horizontal) {
            pills(showsAdd: true, showsAI: true)
            pills(showsAdd: false, showsAI: true)
            pills(showsAdd: false, showsAI: false)
        }
        .buttonStyle(PressStyle(scale: 0.96))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .animation(motion.fade, value: shell.hasPages)
    }

    private func pills(showsAdd: Bool, showsAI: Bool) -> some View {
        HStack(spacing: 7) {
            // With no page open there is nothing to add.
            if shell.hasPages {
                AIItem(.chat, "addTabs", shell.ai) {
                    Button {
                        shell.togglePicker(.tabs)
                    } label: {
                        Pill(title: showsAdd ? "Add tabs" : nil, isOpen: shell.picker.kind == .tabs) {
                            Image(systemName: "plus").font(.system(size: 10, weight: .semibold))
                        }
                    }
                    .help("Open tabs the question comes with")
                    .accessibilityLabel("Add tabs")
                }
                .transition(.opacity)
            }
            AIItem(.chat, "choice", shell.ai) {
                Button {
                    shell.togglePicker(.providers)
                } label: {
                    Pill(title: showsAI ? AIProvider.demo.title : nil, isOpen: shell.picker.kind == .providers) {
                        ProviderIcon(provider: .demo, size: 14)
                    }
                }
                .help("Who answers")
                .accessibilityLabel("AI that answers: \(AIProvider.demo.title)")
            }
        }
        .fixedSize()
    }
}

private struct Pill<Icon: View>: View {
    let title: String?
    let isOpen: Bool
    @ViewBuilder let icon: Icon
    @State private var isHovering = false

    var body: some View {
        let button = InputBarView.button(hasAI: true)
        HStack(spacing: 6) {
            icon
            if let title { Text(title).font(.system(size: 12.5)).fixedSize() }
        }
        .foregroundStyle(Theme.quiet)
        .padding(.horizontal, title == nil ? 0 : 10)
        .frame(minWidth: button.height).frame(height: button.height)
        .background(
            RoundedRectangle(cornerRadius: button.radius, style: .continuous)
                .fill(isHovering || isOpen ? Theme.hover : Theme.field)
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
    }
}

/// The tabs that go with the question: up to three by name, more as a number.
private struct SharedTabs: View {
    static let height: CGFloat = 28
    let shell: ShellModel

    var body: some View {
        let tabs = shell.sharedTabs
        HStack(spacing: 6) {
            if tabs.count > 3 {
                card(title: "\(tabs.count) tabs", remove: "Remove all tabs", action: shell.removeShared) {
                    Image(systemName: "square.on.square").font(.system(size: 11)).foregroundStyle(Theme.quiet)
                } open: {
                    shell.togglePicker(.tabs)
                }
            } else {
                ForEach(tabs) { tab in
                    card(title: tab.displayTitle, remove: "Remove \(tab.displayTitle)") {
                        shell.toggleShared(tab.id)
                    } icon: {
                        TabIcon(shell: shell, id: tab.id, name: tab.url?.siteName ?? tab.title, size: 14)
                    }
                    .transition(.opacity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs the question comes with")
        .accessibilityIdentifier(AIMark.prefix + "sharedTabs")
    }

    private func card(
        title: String, remove: String, action: @escaping () -> Void, @ViewBuilder icon: () -> some View,
        open: (() -> Void)? = nil
    ) -> some View {
        // Its natural width, and shorter only when three of them need the room.
        let short = title.count > 28 ? title.prefix(27).trimmingCharacters(in: .whitespaces) + "…" : title
        return HStack(spacing: 6) {
            HStack(spacing: 6) {
                icon()
                Text(short).font(.system(size: 12)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.tail)
            }
            .contentShape(Rectangle())
            .onTapGesture { open?() }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(open == nil ? [] : .isButton)
            IconButton(symbol: "xmark", label: remove, size: 18, iconSize: 8, radius: 5, reach: 0, action: action)
        }
        .padding(.leading, 8).padding(.trailing, 5).frame(height: Self.height)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.field).strokeBorder(Theme.hairline))
        .help(title)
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
        let button = InputBarView.button(hasAI: shell.ai.isOn(.chat))
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            if shell.view == .start {
                if let destination = shell.inputDestination {
                    DestinationPill(kind: destination.kind, height: button.height, radius: button.radius) { shell.submitInput() }
                } else {
                    // Nothing to send yet, so it stays quiet.
                    Text((shell.ai.isOn(.chat) ? Destination.Kind.ask : .search).title)
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.quiet)
                        .padding(.horizontal, 12).frame(height: button.height)
                        .background(RoundedRectangle(cornerRadius: button.radius, style: .continuous).fill(Theme.field))
                        .accessibilityHidden(true)
                        .accessibilityIdentifier(shell.ai.isOn(.chat) ? AIMark.prefix + "destination" : "destination")
                }
            } else {
                AIItem(.chat, "send", shell.ai) { SendButton(shell: shell, size: button.height, radius: button.radius) }
            }
        }
        .padding(.trailing, button.gap)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct DestinationPill: View {
    let kind: Destination.Kind
    let height: CGFloat
    let radius: CGFloat
    let action: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("Tab").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.quiet)
                .padding(.horizontal, 5).frame(height: 18)
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Theme.hairline))
                .help("Tab changes where Return goes")
                .accessibilityHidden(true)
            Button(action: action) {
                Text(kind.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 12).frame(height: height)
                    .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.accent))
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.96))
            .accessibilityIdentifier(kind == .ask ? AIMark.prefix + "destination" : "destination")
        }
        .fixedSize()
    }
}

private struct SendButton: View {
    let shell: ShellModel
    let size: CGFloat
    let radius: CGFloat
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let hasText = !(shell.tab?.input.text.isEmpty ?? true)
        // A new question interrupts the answer, so with text in the input it sends.
        let stops = shell.chat?.isRunning == true && !hasText
        let isActive = hasText || stops
        Button {
            if stops { shell.stopAnswer() } else { shell.submitInput() }
        } label: {
            ZStack {
                Image(systemName: "arrow.up").opacity(stops ? 0 : 1).scaleEffect(stops ? 0.5 : 1)
                RoundedRectangle(cornerRadius: 2.5, style: .continuous).frame(width: 10, height: 10)
                    .opacity(stops ? 1 : 0).scaleEffect(stops ? 1 : 0.5)
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(isActive ? Theme.onAccent : Theme.quiet)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(isActive ? Theme.accent : Theme.field))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(!isActive)
        .animation(motion.fade, value: stops)
        .help(stops ? "Stop" : "Send")
        .accessibilityLabel(stops ? "Stop" : "Send")
    }
}

/// Open tabs and commands that match what is typed in a new tab.
private struct InputRows: View {
    static let rowHeight: CGFloat = 36
    static let padding: CGFloat = 8
    let shell: ShellModel

    var body: some View {
        let selected = shell.tab?.input.row
        VStack(spacing: 0) {
            ForEach(Array(shell.inputRows.enumerated()), id: \.element.id) { index, item in
                CommandBarRow(
                    shell: shell, item: item, isSelected: index == selected,
                    radius: Corner.radius(in: Theme.inputRadius, gap: Self.padding)
                ) { shell.run(item.action, from: .pointer) }
                .frame(height: Self.rowHeight)
            }
        }
        .padding(.horizontal, Self.padding)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
