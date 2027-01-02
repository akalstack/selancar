import NuaCore
import SwiftUI

/// The open address bar, and the command window in the middle. One is typed in where the address was shown, the other has a
/// place of its own.
struct CommandBarView: View {
    let shell: ShellModel

    @Environment(MotionSettings.self) private var motion
    @FocusState private var isFocused: Bool

    private static let rowHeight: CGFloat = 40
    private static let headingHeight: CGFloat = 30
    /// Where the text begins, in the box and in each row.
    static let textStart: CGFloat = 44
    private static let padding: CGFloat = 6

    private var bar: CommandBarModel { shell.bar }
    /// An address is typed where it was shown: same place, same size, same text.
    private var isAddress: Bool { bar.mode == .address }
    private var inputHeight: CGFloat { Self.inputHeight(bar.mode) }
    private var radius: CGFloat { isAddress ? Theme.sheetRadius : Theme.lineRadius }
    private var button: CGFloat { isAddress ? 26 : Theme.lineButton.size }
    private var buttonGap: CGFloat { Corner.gap(of: button, in: inputHeight) }

    private static func inputHeight(_ mode: CommandBarMode) -> CGFloat {
        mode == .address ? AddressBarView.height + ShellLayout.openBarEdge.height * 2 : ShellLayout.plainInputHeight
    }

    static func openFrame(in layout: ShellLayout, shell: ShellModel) -> CGRect {
        openFrame(in: layout, mode: shell.bar.mode, items: shell.barItems)
    }

    /// The box with the text alone, without the list below it.
    static func inputFrame(in layout: ShellLayout, shell: ShellModel) -> CGRect {
        var frame = openFrame(in: layout, shell: shell)
        frame.size.height = min(frame.height, inputHeight(shell.bar.mode))
        return frame
    }

    private static func contentHeight(_ items: [CommandBarItem]) -> CGFloat {
        guard !items.isEmpty else { return 0 }
        return CGFloat(items.count) * rowHeight + CGFloat(items.count { $0.heading != nil }) * headingHeight + padding * 2
    }

    private static func openFrame(in layout: ShellLayout, mode: CommandBarMode, items: [CommandBarItem]) -> CGRect {
        // A longer list scrolls. That a row is cut in half shows that there is more.
        let most = (CGFloat(CommandBar.visible) + 0.5) * rowHeight + padding * 2
        let list = items.count > CommandBar.visible ? most : contentHeight(items)
        if mode == .address { return layout.addressPanel(height: AddressBarView.height + list) }
        return layout.commandWindow(height: inputHeight(mode) + list)
    }

    var body: some View {
        let _ = WorkCount.built("CommandBarView")
        GeometryReader { window in
            surface(shell.layout(in: window.size))
                // In a new tab the input in the center is the bar. At rest `AddressBarView` is there instead.
                .opacity(bar.isAtRest || (shell.view == .start && !bar.isOpen && isAddress) ? 0 : 1)
                .accessibilityHidden(!bar.isOpen)
                .transaction { if bar.isAtRest { $0.animation = nil } }
        }
    }

    private func surface(_ layout: ShellLayout) -> some View {
        let items = shell.barItems
        let open = Self.openFrame(in: layout, mode: bar.mode, items: items)
        return MorphSurface(
            // The command window is about no address, so it does not grow out of one.
            progress: bar.progress, closed: isAddress ? layout.openAddressBar(height: AddressBarView.height) : open, open: open,
            closedRadius: isAddress ? AddressBarView.radius : radius, openRadius: radius,
            effects: motion.effects, isOpen: bar.isOpen, travels: isAddress
        ) { progress in
            ZStack(alignment: .topLeading) {
                Group {
                    if isAddress {
                        closedContent(layout)
                            .offset(x: layout.addressBar.minX - open.minX, y: layout.addressBar.minY - open.minY)
                            .transition(.identity)
                    } else {
                        commandSymbol.opacity(progress.eased(from: 0.15, to: 0.75)).transition(.identity)
                    }
                    openContent(items, size: open.size, progress: progress)
                }
                // What is written there is for one or the other, never a mix of both.
                .transaction(value: bar.mode) { $0.animation = nil }
            }
        } surface: { progress, shape in
            BarSurface(
                shape: shape, progress: progress, isHovering: bar.isPointedAt, isAddress: isAddress)
        }
        .animation(motion.move(.commandBarResults), value: open.height)
        // Another tab is there at once, also when it puts the bar elsewhere.
        .transaction(value: shell.store.activeID) { $0.animation = nil }
        // On closing, the keyboard goes where the shell sends it. Letting go of it here would take it away again.
        .onChange(of: bar.isOpen) { if bar.isOpen { isFocused = true } }
        // Opened before it was ever shown: the field takes the keyboard as soon as there is one.
        .onAppear { if bar.isOpen { Task { isFocused = true } } }
        // The same bar opened for something else: select its text again.
        .onChange(of: bar.mode) { if bar.isOpen { isFocused = true } }
    }

    /// `AddressHead` shows the site above it. On its way back the bar can be opened again.
    private func closedContent(_ layout: ShellLayout) -> some View {
        Button {
            shell.openBar(.address, from: .pointer)
        } label: {
            Color.clear.frame(width: layout.addressBar.width, height: layout.addressBar.height).contentShape(Rectangle())
        }
        .buttonStyle(StillStyle())
        .pointed { if !bar.isOpen, !bar.isAtRest { bar.isPointedAt = $0 } }
        .allowsHitTesting(!bar.isOpen)
        .accessibilityLabel(say("Address and commands"))
        .accessibilityValue(page?.url?.absoluteString ?? "")
        .accessibilityHidden(bar.isOpen)
    }

    private var page: PageModel? { shell.view == .page ? shell.store.activePage : nil }

    private var commandSymbol: some View {
        Sign("magnifyingglass").font(.system(size: 15)).foregroundStyle(Theme.symbol)
            .frame(width: 20, height: inputHeight).padding(.leading, 16).accessibilityHidden(true)
    }

    private func openContent(_ items: [CommandBarItem], size: CGSize, progress: CGFloat) -> some View {
        // Only the surface changes on every frame. What lies on it is built once.
        Steady(OpenState(items: items, size: size, mode: bar.mode)) { fieldAndRows(items, size: size) }
            .equatable()
            // The rows below an address are uncovered by the growing surface. The list of commands comes as a whole.
            .opacity(isAddress ? 1 : progress.eased(from: 0.15, to: 0.75))
            .allowsHitTesting(bar.isOpen)
            .accessibilityHidden(!bar.isOpen)
            .disabled(!bar.isOpen)
    }

    private struct OpenState: Equatable {
        var items: [CommandBarItem]
        var size: CGSize
        var mode: CommandBarMode
    }

    private func fieldAndRows(_ items: [CommandBarItem], size: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                PromptField(placeholder, text: Bindable(bar).text, prompt: isAddress ? "" : placeholder)
                    .textFieldStyle(.plain)
                    .words(isAddress ? 13 : 16, isAddress ? .medium : .regular)
                    .foregroundStyle(Theme.ink)
                    .focused($isFocused)
                    .autocorrectionDisabled()
                    .onSubmit { shell.submitBar(from: .keyboard) }
                    .onKeyPress(keys: [.downArrow, .upArrow, .tab, .backTab], phases: [.down, .repeat]) { press in
                        // An input method uses them to choose a word.
                        if Composing.isActive { return .ignored }
                        shell.pressInBar(press.key)
                        return .handled
                    }
                    .onExitCommand { shell.closeBar(from: .keyboard) }
                    .accessibilityLabel(isAddress ? say("Address and search") : say("Commands"))
                    .accessibilityHint(bar.kind == nil ? "" : say("Return: \(bar.title). Tab changes it."))
                let row = bar.selection.flatMap { items.indices.contains($0) ? items[$0] : nil }
                if bar.isEdited, row != nil || bar.kind != nil {
                    let now = shell.returnButton(row, bar.kind, bar.title)
                    DestinationButton(face: now.face, title: now.title, size: button, hasAI: true) {
                        shell.submitBar(from: .pointer)
                    }
                    .contextMenu { ReturnChoices(shell: shell) }
                    // The text gives way, not the name.
                    .layoutPriority(1)
                }
            }
            .padding(.leading, isAddress ? addressTextStart(in: size.width) : Self.textStart)
            .padding(.trailing, buttonGap)
            // There or not, never in between: the domain and the title change places with it.
            .opacity((isAddress && !bar.isOpen) || bar.hasSent ? 0 : 1)
            .frame(height: inputHeight)
            let chosen = shell.markedIndex
            rows(items, height: size.height - inputHeight) { index, item in
                CommandBarRow(
                    shell: shell, item: item, isSelected: index == chosen,
                    keys: items.keys(of: index, now: bar.kind, chosen: chosen), isWide: isAddress,
                    // The same rows as below an input. In the rounder command window they would be capsules.
                    radius: Corner.radius(in: min(radius, Theme.inputRadius), gap: Self.padding)
                ) {
                    shell.run(item.action, from: .pointer)
                }
                .equatable()
                .frame(height: Self.rowHeight)
            }
            // Results change with every letter, so they switch at once. Only the surface resizes.
            .animation(nil, value: items)
        }
        .frame(width: size.width, alignment: .topLeading)
    }

    private func addressTextStart(in width: CGFloat) -> CGFloat {
        let edge = ShellLayout.openBarEdge.width
        return edge + shell.addressTextStart(in: min(width - edge * 2, shell.addressWidth))
    }

    @ViewBuilder
    private func rows(
        _ items: [CommandBarItem], height: CGFloat, @ViewBuilder row: @escaping (Int, CommandBarItem) -> some View
    ) -> some View {
        let list = ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
            if let heading = item.heading {
                Text(heading).words(12, .medium).foregroundStyle(Theme.quiet)
                    .padding(.leading, 10).padding(.bottom, 6)
                    .frame(maxWidth: .infinity, alignment: .bottomLeading).frame(height: Self.headingHeight, alignment: .bottom)
                    .accessibilityAddTraits(.isHeader)
            }
            row(index, item)
        }
        if Self.contentHeight(items) > height {
            ScrollViewReader { scroll in
                // Only the rows in view are built.
                FadingScroll { LazyVStack(spacing: 0) { list }.padding(Self.padding) }
                    .frame(height: max(0, height))
                    .onChange(of: bar.selection) { old, new in
                        if let new, !bar.isPointed {
                            scroll.follow(new, from: old ?? new) { items.indices.contains($0) ? items[$0].id : nil }
                        }
                    }
                    .onChange(of: items.first?.id) { _, first in if let first { scroll.scrollTo(first, anchor: .top) } }
            }
        } else {
            VStack(spacing: 0) { list }.padding(Self.padding)
        }
    }

    private var placeholder: String {
        switch bar.mode {
        case .address: AddressSite.placeholder
        case .commands: say("Run a command")
        }
    }
}

private struct StillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

struct CommandBarRow: View, Equatable {
    /// What a click does follows from the item.
    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.item == b.item && a.isSelected == b.isSelected && a.keys == b.keys && a.isWide == b.isWide && a.radius == b.radius
    }

    let shell: ShellModel
    let item: CommandBarItem
    let isSelected: Bool
    /// Only for a row that says where the text goes.
    var keys: String?
    /// Below the address, which can be as wide as the window: all words stay together at the left.
    var isWide = false
    let radius: CGFloat
    let action: () -> Void
    /// Where the pointer was when the row appeared. A row that comes to a pointer at rest was not pointed at.
    @State private var restingPointer: CGPoint?
    /// Over the row or its button.
    @State private var isInside = false

    var body: some View {
        let _ = WorkCount.built("CommandBarRow")
        if case .addQuickLink(let link) = item.action {
            HStack(spacing: 4) {
                row
                Button(say("Not Now")) {
                    shell.answerQuickLink(link, adds: false)
                    shell.lookForBar(again: true)
                }
                .buttonStyle(.quiet).padding(.trailing, 4)
                // VoiceOver and the keyboard find it in any case.
                .opacity(!isWide || isSelected || isInside ? 1 : 0)
            }
            .pointed { isInside = $0 }
            .accessibilityElement(children: .contain)
        } else {
            row
        }
    }

    private var row: some View {
        Button(action: action) {
            // Icon and text stand exactly below the site's icon and the address: 16 and 44 points from the edge.
            HStack(spacing: 8) {
                icon.frame(width: 20)
                title.words(13).foregroundStyle(Theme.ink).lineLimit(1).layoutPriority(1)
                if case .go = item.action {
                    // Where it goes is never cut for the sake of a long text.
                    Text(item.detail).words(13).foregroundStyle(Theme.quiet).lineLimit(1).fixedSize().layoutPriority(2)
                } else if let site {
                    Text(site).words(13).foregroundStyle(Theme.quiet).lineLimit(1)
                }
                if isWide {
                    kind.fixedSize().layoutPriority(2)
                    Spacer(minLength: 0)
                } else {
                    Spacer(minLength: 12)
                    end.fixedSize()
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Rounded(radius).fill(
                    isSelected ? Theme.hover : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.985))
        .onContinuousHover { phase in
            switch phase {
            case .active:
                guard let restingPointer, shell.pointerPlace() != restingPointer, shell.pointerMoved() else { return }
                shell.point(at: item, isInside: true)
            case .ended: shell.point(at: item, isInside: false)
            }
        }
        .onAppear { restingPointer = shell.pointerPlace() }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(isAI ? AIMark.prefix + "row" : "row")
    }

    /// Of a suggestion, what the search engine added is bold. The typed part is known already.
    private var title: Text {
        guard let typed = item.typedPart, item.title.lowercased().hasPrefix(typed.lowercased()) else { return Text(item.title) }
        let rest = item.title.index(item.title.startIndex, offsetBy: min(typed.count, item.title.count))
        return Text("\(Text(item.title[..<rest]))\(Text(item.title[rest...]).fontWeight(.semibold))")
    }

    private var isAI: Bool {
        switch item.action {
        case .go(let destination): destination.kind == .ask
        case .run(let command): command.feature != nil
        case .openChat, .useSkill, .makeRoutine: true
        case .openSettings(let place): place == .ai
        case .switchTo, .openPage, .runMacro, .pressExtension, .moveToGroup, .switchProfile, .searchWith, .addQuickLink: false
        case .askAbout: true
        }
    }

    /// Where a page is from stands beside its title, so two pages with one title can be told apart.
    private var site: String? {
        switch item.action {
        // Settings and the other pages of Nua have a name and no site.
        case .switchTo(let id): shell.store.tabs[id]?.url.flatMap { $0.isOwnPage ? nil : $0.siteName }
        case .openPage(let url): url.isOwnPage ? nil : url.siteName
        default: nil
        }
    }

    /// What the row is, right behind its name: "Chat", "Open tab", or the keys that lead there.
    @ViewBuilder private var kind: some View {
        switch item.action {
        case .go, .run: end
        case .openPage(let url) where url.siteName == item.detail: EmptyView()
        default:
            HStack(spacing: 8) {
                Text(verbatim: "·").words(13).opacity(Theme.presence(0.6)).accessibilityHidden(true)
                if case .switchTo = item.action { Text(say("Open tab")).words(13).lineLimit(1) } else { detail }
            }
            .foregroundStyle(Theme.quiet)
        }
    }

    /// The keys of a command, a sign for what is open already, or in a word what it is.
    @ViewBuilder private var end: some View {
        switch item.action {
        case .go: KeyCaps(keys: keys ?? "")
        case .run: KeyCaps(keys: item.detail)
        case .switchTo where isSelected: detail
        case .switchTo:
            Sign("square.on.square").font(.system(size: 11)).foregroundStyle(Theme.symbol).accessibilityLabel(item.detail)
        case .openPage(let url) where url.siteName == item.detail: EmptyView()
        default: detail
        }
    }

    private var detail: some View { Text(item.detail).words(12).foregroundStyle(Theme.quiet).lineLimit(1) }

    @ViewBuilder private var icon: some View {
        switch item.action {
        case .go(let destination):
            if case .link(let match) = destination {
                SiteIcon(site: match.url.siteName, size: 16, store: shell.store)
            } else if destination.kind == .search {
                EngineIcon(engine: shell.space.search.engine, size: 16)
            } else {
                symbol(destination.kind.symbol)
            }
        case .searchWith(let engine): EngineIcon(engine: engine, size: 16)
        case .addQuickLink(let link): SiteIcon(site: link.example?.siteName ?? link.host, size: 16, store: shell.store)
        case .askAbout: symbol(Destination.Kind.ask.symbol)
        case .switchTo(let id): TabIcon(shell: shell, id: id, name: shell.store.tabs[id]?.url?.siteName ?? item.title, size: 16)
        case .openPage(let url): SiteIcon(site: url.siteName, size: 16, store: shell.store)
        case .run(let command): symbol(command.symbol)
        case .makeRoutine: symbol(BrowserCommand.newRoutine.symbol)
        case .openChat: symbol(Destination.Kind.ask.symbol)
        case .runMacro: symbol(BrowserCommand.showMacros.symbol)
        case .pressExtension: symbol("puzzlepiece.extension")
        case .useSkill: symbol(BrowserCommand.showSkills.symbol)
        case .openSettings: symbol("gearshape")
        case .switchProfile(let id):
            if let profile = shell.windows?.profiles[id] { ProfileMark(profile: profile, size: 16) }
        case .moveToGroup(let id):
            Rounded(3.5)
                .fill(Theme.group(shell.store.tabs[group: id]?.color ?? .blue)).frame(width: 10, height: 10)
        }
    }

    private func symbol(_ name: String) -> some View {
        Sign(name).font(.system(size: 14)).foregroundStyle(Theme.symbol)
    }
}

/// A shortcut as the keys to press, each on a small field of its own. Nothing without one.
struct KeyCaps: View {
    let keys: String

    var body: some View {
        if !keys.isEmpty {
            HStack(spacing: 3) {
                ForEach(Array(Self.caps(keys).enumerated()), id: \.offset) { _, key in
                    Text(key).words(11, .medium).foregroundStyle(Theme.quiet)
                        .padding(.horizontal, 4).frame(minWidth: 20).frame(height: 20)
                        .background { QuietField(radius: 5) }
                }
            }
            .accessibilityElement(children: .ignore).accessibilityLabel(keys)
        }
    }

    /// "⇧⌘F5" is three keys. Letters and digits side by side are the name of one.
    static func caps(_ keys: String) -> [String] {
        keys.reduce(into: []) { caps, key in
            let isWord = key.isASCII && (key.isLetter || key.isNumber)
            if isWord, let last = caps.last?.last, last.isASCII, last.isLetter || last.isNumber {
                caps[caps.count - 1].append(key)
            } else if key != " " {
                caps.append(String(key))
            }
        }
    }
}
