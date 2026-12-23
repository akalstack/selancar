import SelancarCore
import SwiftUI

/// The address bar and the command bar are one surface with two sizes.
struct CommandBarView: View {
    let shell: ShellModel

    @Environment(MotionSettings.self) private var motion
    @FocusState private var isFocused: Bool

    private static let rowHeight: CGFloat = 36
    private static let padding: CGFloat = 6

    private var bar: CommandBarModel { shell.bar }
    /// An address is typed where it was shown: same place, same size, same text.
    private var isAddress: Bool { bar.mode == .address }
    private var inputHeight: CGFloat { Self.inputHeight(bar.mode) }
    private var radius: CGFloat { isAddress ? 10 : 14 }
    private var button: CGFloat { isAddress ? 26 : 34 }
    private var buttonGap: CGFloat { Corner.gap(of: button, in: inputHeight) }

    private static func inputHeight(_ mode: CommandBarMode) -> CGFloat { mode == .address ? AddressBarView.height : 50 }

    static func openFrame(in layout: ShellLayout, shell: ShellModel) -> CGRect {
        openFrame(in: layout, mode: shell.bar.mode, rows: shell.barItems.count)
    }

    private static func openFrame(in layout: ShellLayout, mode: CommandBarMode, rows: Int) -> CGRect {
        // A longer list scrolls. That a row is cut in half shows that there is more.
        let rows = rows > CommandBar.visible ? CGFloat(CommandBar.visible) + 0.5 : CGFloat(rows)
        let height = inputHeight(mode) + (rows == 0 ? 0 : rows * rowHeight + padding * 2)
        return mode == .address ? layout.openAddressBar(height: height) : layout.commandBar(height: height)
    }

    var body: some View {
        let _ = WorkCount.built("CommandBarView")
        GeometryReader { window in
            surface(shell.layout(in: window.size))
                // In a new tab the input in the center is the bar. At rest `AddressBarView` is there instead.
                .opacity(bar.isAtRest || (shell.view == .start && !bar.isOpen) ? 0 : 1)
                .accessibilityHidden(!bar.isOpen)
                .transaction { if bar.isAtRest { $0.animation = nil } }
        }
    }

    private func surface(_ layout: ShellLayout) -> some View {
        let items = shell.barItems
        let open = Self.openFrame(in: layout, mode: bar.mode, rows: items.count)
        return MorphSurface(
            progress: bar.progress, closed: layout.addressBar, open: open,
            closedRadius: 10, openRadius: radius,
            effects: motion.effects, isOpen: bar.isOpen
        ) { progress in
            ZStack(alignment: .topLeading) {
                Group {
                    if isAddress {
                        closedContent(layout).transition(.identity)
                    } else {
                        commandSymbol.opacity(progress.eased(from: 0.15, to: 0.75)).transition(.identity)
                    }
                    openContent(items, width: open.width, progress: progress)
                }
                // What is written there is for one or the other, never a mix of both.
                .transaction(value: bar.mode) { $0.animation = nil }
                if showsWarning {
                    let width = layout.addressBar.width + (open.width - layout.addressBar.width) * progress
                    warning(width).offset(x: width - AddressWarning.width(in: width))
                }
            }
        } surface: { progress, shape in
            BarSurface(
                shape: shape, progress: progress, isHovering: bar.isPointedAt, isAddress: isAddress)
        }
        .animation(motion.move(.commandBarResults), value: items.count)
        // Another tab is there at once, also when it puts the bar elsewhere.
        .transaction(value: shell.store.activeID) { $0.animation = nil }
        // On closing, the keyboard goes where the shell sends it. Letting go of it here would take it away again.
        .onChange(of: bar.isOpen) { if bar.isOpen { isFocused = true } }
        // Opened before it was ever shown: the field takes the keyboard as soon as there is one.
        .onAppear { if bar.isOpen { Task { isFocused = true } } }
        // The same bar opened for something else: select its text again.
        .onChange(of: bar.mode) { if bar.isOpen { isFocused = true } }
    }

    /// The site, as `AddressBarView` shows it. Only its name gives way to the whole address, in one step.
    private func closedContent(_ layout: ShellLayout) -> some View {
        Button {
            shell.openBar(.address, from: .pointer)
        } label: {
            AddressSite(shell: shell, showsName: !bar.isOpen, isSeen: !bar.isAtRest)
                .padding(.trailing, bar.isOpen || !isInsecure ? 0 : AddressWarning.width(in: layout.addressBar.width))
                .frame(width: layout.addressBar.width, height: layout.addressBar.height)
                .contentShape(Rectangle())
        }
        // It does not shrink when it is pressed: the text stays where it is while the bar opens.
        .buttonStyle(StillStyle())
        .onHover { if !bar.isOpen, !bar.isAtRest { bar.isPointedAt = $0 } }
        .allowsHitTesting(!bar.isOpen)
        .accessibilityLabel("Address and commands")
        .accessibilityValue(page?.url?.absoluteString ?? "")
        .accessibilityHidden(bar.isOpen)
    }

    private var page: PageModel? { shell.view == .page ? shell.store.activePage : nil }
    private var isInsecure: Bool { page?.url?.isInsecure == true && page?.failure == nil }
    /// About the page in view. It leaves when something else is typed.
    private var showsWarning: Bool { isAddress && isInsecure && !(bar.isOpen && bar.isEdited) }

    private func warning(_ width: CGFloat) -> some View {
        AddressWarning(shell: shell).frame(width: AddressWarning.width(in: width), height: inputHeight)
    }

    private var commandSymbol: some View {
        Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.quiet)
            .frame(width: 20, height: inputHeight).padding(.leading, 10).accessibilityHidden(true)
    }

    private func openContent(_ items: [CommandBarItem], width: CGFloat, progress: CGFloat) -> some View {
        // Only the surface changes on every frame. What lies on it is built once.
        Steady(OpenState(items: items, width: width, mode: bar.mode)) { fieldAndRows(items, width: width) }
            .equatable()
            // The rows below an address are uncovered by the growing surface. The list of commands comes as a whole.
            .opacity(isAddress ? 1 : progress.eased(from: 0.15, to: 0.75))
            .allowsHitTesting(bar.isOpen)
            .accessibilityHidden(!bar.isOpen)
            .disabled(!bar.isOpen)
    }

    private struct OpenState: Equatable {
        var items: [CommandBarItem]
        var width: CGFloat
        var mode: CommandBarMode
    }

    private func fieldAndRows(_ items: [CommandBarItem], width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                PromptField(placeholder, text: Bindable(bar).text, prompt: placeholder)
                    .textFieldStyle(.plain)
                    .font(.system(size: isAddress ? 13 : 16, weight: isAddress ? .medium : .regular))
                    .foregroundStyle(Theme.ink)
                    .focused($isFocused)
                    .autocorrectionDisabled()
                    .onSubmit { shell.submitBar(from: .keyboard) }
                    .onKeyPress(keys: [.downArrow, .upArrow, .tab], phases: [.down, .repeat]) { press in
                        // An input method uses them to choose a word.
                        if Composing.isActive { return .ignored }
                        shell.pressInBar(press.key)
                        return .handled
                    }
                    .onExitCommand { shell.closeBar(from: .keyboard) }
                    .accessibilityLabel(isAddress ? "Address and search" : "Commands")
                    .accessibilityHint(bar.kind.map { "Return: \($0.title). Tab changes it." } ?? "")
                if bar.isEdited, bar.selection == nil, let kind = bar.kind {
                    DestinationPill(
                        kind: kind, height: button, radius: Corner.radius(in: radius, gap: buttonGap)
                    ) { shell.submitBar(from: .pointer) }
                }
            }
            .padding(.leading, 38)
            .padding(.trailing, showsWarning ? AddressWarning.width(in: width) : buttonGap)
            // There or not, never in between: the name of the site changes places with it.
            .opacity(isAddress && !bar.isOpen ? 0 : 1)
            .frame(height: inputHeight)
            rows(items) { index, item in
                CommandBarRow(
                    shell: shell, item: item, isSelected: index == bar.selection,
                    radius: Corner.radius(in: radius, gap: Self.padding)
                ) {
                    shell.run(item.action, from: .pointer)
                }
                .equatable()
                .frame(height: Self.rowHeight)
            }
            // Results change with every letter, so they switch at once. Only the surface resizes.
            .animation(nil, value: items)
        }
        .frame(width: width, alignment: .topLeading)
    }

    @ViewBuilder
    private func rows(_ items: [CommandBarItem], @ViewBuilder row: @escaping (Int, CommandBarItem) -> some View) -> some View {
        let list = ForEach(Array(items.enumerated()), id: \.element.id) { index, item in row(index, item) }
        if items.count > CommandBar.visible {
            ScrollViewReader { scroll in
                // Only the rows in view are built.
                ScrollView { LazyVStack(spacing: 0) { list }.padding(Self.padding) }
                    .scrollIndicators(.never)
                    .frame(height: (CGFloat(CommandBar.visible) + 0.5) * Self.rowHeight + Self.padding * 2)
                    .onChange(of: bar.selection) { _, index in
                        if let index, items.indices.contains(index) { scroll.scrollTo(items[index].id) }
                    }
                    .onChange(of: items.first?.id) { _, first in if let first { scroll.scrollTo(first, anchor: .top) } }
            }
        } else {
            VStack(spacing: 0) { list }.padding(Self.padding)
        }
    }

    private var placeholder: String {
        switch bar.mode {
        case .address: "Search or enter address"
        case .commands: "Run a command"
        }
    }
}

private struct StillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

struct CommandBarRow: View, Equatable {
    /// What a click does follows from the item.
    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.item == b.item && a.isSelected == b.isSelected && a.radius == b.radius
    }

    let shell: ShellModel
    let item: CommandBarItem
    let isSelected: Bool
    let radius: CGFloat
    let action: () -> Void
    /// Where the pointer was when the row appeared. A row that comes to a pointer at rest was not pointed at.
    @State private var restingPointer = NSEvent.mouseLocation
    @State private var isHovering = false

    var body: some View {
        let _ = WorkCount.built("CommandBarRow")
        Button(action: action) {
            // Icon and text stand exactly below the site's icon and the address: 10 and 38 points from the edge.
            HStack(spacing: 8) {
                icon.frame(width: 20)
                Text(item.title).font(.system(size: 13)).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 12)
                Text(item.detail).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1).fixedSize()
            }
            .padding(.leading, 4).padding(.trailing, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(
                    isSelected ? Theme.hover : isHovering ? Theme.field : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.985))
        // Pointing at a row only lights it up. Return keeps going where the input says.
        .onContinuousHover { phase in
            let pointer = NSEvent.mouseLocation
            if case .active = phase, pointer != restingPointer, pointer != shell.bar.pointerAtOpening { isHovering = true }
            if case .ended = phase { isHovering = false }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(isAI ? AIMark.prefix + "row" : "row")
    }

    private var isAI: Bool {
        switch item.action {
        case .go(let destination): destination.kind == .ask
        case .run(let command): command.feature != nil
        case .openChat, .useSkill, .makeRoutine: true
        case .openSettings(let place): place == .ai
        case .switchTo, .openPage, .moveToGroup, .switchProfile: false
        }
    }

    @ViewBuilder private var icon: some View {
        switch item.action {
        case .go(let destination): symbol(destination.kind.symbol)
        case .switchTo(let id): TabIcon(shell: shell, id: id, name: shell.store.tabs[id]?.url?.siteName ?? item.title, size: 16)
        case .openPage(let url): SiteIcon(site: url.siteName, size: 16, store: shell.store)
        case .run(let command): symbol(command.symbol)
        case .makeRoutine: symbol(BrowserCommand.newRoutine.symbol)
        case .openChat: symbol(Destination.Kind.ask.symbol)
        case .useSkill: symbol(BrowserCommand.showSkills.symbol)
        case .openSettings: symbol("gearshape")
        case .switchProfile(let id):
            if let profile = shell.windows?.profiles[id] { ProfileMark(profile: profile, size: 16) }
        case .moveToGroup(let id):
            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                .fill(Theme.group(shell.store.tabs[group: id]?.color ?? .blue)).frame(width: 10, height: 10)
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.quiet)
    }
}
