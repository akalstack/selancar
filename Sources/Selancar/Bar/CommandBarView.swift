import SelancarCore
import SwiftUI

/// The address bar and the command bar are one surface with two sizes.
struct CommandBarView: View {
    let shell: ShellModel

    @Environment(MotionSettings.self) private var motion
    @FocusState private var isFocused: Bool

    private static let rowHeight: CGFloat = 36
    private static let padding: CGFloat = 6
    @State private var isHovering = false

    private var bar: CommandBarModel { shell.bar }
    /// An address is typed where it was shown: same place, same size, same text.
    private var isAddress: Bool { bar.mode == .address }
    private var inputHeight: CGFloat { Self.inputHeight(bar.mode) }
    private var radius: CGFloat { isAddress ? 10 : 14 }
    private var button: CGFloat { isAddress ? 26 : 34 }
    private var buttonGap: CGFloat { Corner.gap(of: button, in: inputHeight) }

    private static func inputHeight(_ mode: CommandBarMode) -> CGFloat { mode == .address ? 34 : 50 }

    static func openFrame(in layout: ShellLayout, shell: ShellModel) -> CGRect {
        openFrame(in: layout, mode: shell.bar.mode, rows: shell.barItems.count)
    }

    private static func openFrame(in layout: ShellLayout, mode: CommandBarMode, rows: Int) -> CGRect {
        let height = inputHeight(mode) + (rows == 0 ? 0 : CGFloat(rows) * rowHeight + padding * 2)
        return mode == .address ? layout.openAddressBar(height: height) : layout.commandBar(height: height)
    }

    var body: some View {
        GeometryReader { window in
            surface(shell.layout(in: window.size))
                // In a new tab the input in the center is the bar.
                .opacity(shell.view == .start && !bar.isOpen ? 0 : 1)
                .accessibilityHidden(shell.view == .start && !bar.isOpen)
        }
    }

    private func surface(_ layout: ShellLayout) -> some View {
        let items = bar.isAtRest ? [] : shell.barItems
        let open = Self.openFrame(in: layout, mode: bar.mode, rows: items.count)
        return MorphSurface(
            progress: bar.progress, closed: layout.addressBar, open: open,
            closedRadius: 10, openRadius: radius,
            effects: motion.effects, isOpen: bar.isOpen
        ) { progress in
            ZStack(alignment: .topLeading) {
                closedContent(layout, progress: progress)
                openContent(items, width: open.width, progress: progress)
            }
        } surface: { progress, shape in
            BarSurface(
                shape: shape, progress: progress, isHovering: isHovering, isAddress: isAddress, hasRows: !items.isEmpty)
        }
        .animation(motion.move(.commandBarResults), value: items.count)
        // Another tab is there at once, also when it puts the bar elsewhere.
        .transaction(value: shell.store.tabs.activeID) { $0.animation = nil }
        .onChange(of: bar.isOpen) { _, isOpen in isFocused = isOpen }
        // The same bar opened for something else: select its text again.
        .onChange(of: bar.mode) { if bar.isOpen { isFocused = true } }
    }

    private func closedContent(_ layout: ShellLayout, progress: CGFloat) -> some View {
        let page = shell.view == .page ? shell.store.activePage : nil
        let top = (layout.addressBar.height - 20) / 2
        return Button {
            shell.openBar(.address, from: .pointer)
        } label: {
            HStack(spacing: 8) {
                LoadingGlyph(
                    icon: page?.favicon, fallback: page == nil ? "magnifyingglass" : "globe",
                    isLoading: page?.isLoading ?? false, progress: page?.progress ?? 0,
                    hasFailed: page?.failure != nil
                )
                .offset(y: progress * ((inputHeight - 20) / 2 - top))
                Text(page?.url?.siteName ?? "Search or enter address")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(page == nil ? Theme.quiet : Theme.ink)
                    .lineLimit(1)
                    .opacity(1 - progress.eased(from: 0, to: 0.35))
                Spacer(minLength: 0)
                // Said also while nobody uses the bar.
                if page?.url?.isInsecure == true, page?.failure == nil {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.slash").font(.system(size: 11, weight: .semibold))
                        if layout.addressBar.width > 260 {
                            Text("Not secure").font(.system(size: 12, weight: .medium)).fixedSize()
                        }
                    }
                    .foregroundStyle(Theme.warning)
                    .help("This site sends everything without protection. Others on the network can read and change it.")
                    .accessibilityLabel("Not secure")
                    .opacity(1 - progress.eased(from: 0, to: 0.35))
                }
            }
            .padding(.horizontal, 10)
            .frame(width: layout.addressBar.width, height: layout.addressBar.height)
            .contentShape(Rectangle())
        }
        // It does not shrink when it is pressed: the text stays where it is while the bar opens.
        .buttonStyle(StillStyle())
        .onHover { isHovering = $0 }
        .allowsHitTesting(!bar.isOpen)
        .accessibilityHidden(bar.isOpen)
        .accessibilityLabel("Address and commands")
        .accessibilityValue(page?.url?.absoluteString ?? "")
    }

    private func openContent(_ items: [CommandBarItem], width: CGFloat, progress: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                TextField(placeholder, text: Bindable(bar).text)
                    .textFieldStyle(.plain)
                    .font(.system(size: isAddress ? 13 : 16, weight: isAddress ? .medium : .regular))
                    .foregroundStyle(Theme.ink)
                    .focused($isFocused)
                    .autocorrectionDisabled()
                    .onSubmit { shell.submitBar(from: .keyboard) }
                    .onKeyPress(.downArrow) {
                        bar.moveSelection(by: 1, count: items.count); return .handled
                    }
                    .onKeyPress(.upArrow) {
                        bar.moveSelection(by: -1, count: items.count); return .handled
                    }
                    .onKeyPress(.tab) {
                        bar.cycle(shell.destinations(for: bar.text)); return .handled
                    }
                    .onExitCommand { shell.closeBar(from: .keyboard) }
                    .accessibilityHint(shell.barDestination.map { "Return: \($0.kind.title). Tab changes it." } ?? "")
                if bar.isEdited, bar.selection == nil, let destination = shell.barDestination {
                    DestinationPill(
                        kind: destination.kind, height: button, radius: Corner.radius(in: radius, gap: buttonGap)
                    ) { shell.submitBar(from: .pointer) }
                }
            }
            .padding(.leading, 38)
            .padding(.trailing, buttonGap)
            .frame(height: inputHeight)
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    CommandBarRow(
                        item: item, isSelected: index == bar.selection, radius: Corner.radius(in: radius, gap: Self.padding)
                    ) {
                        shell.run(item.action, from: .pointer)
                    }
                    .frame(height: Self.rowHeight)
                    .onHover { if $0 { bar.selection = index } }
                }
            }
            .padding(Self.padding)
            // Results change with every letter, so they switch at once. Only the surface resizes.
            .animation(nil, value: items)
        }
        .frame(width: width, alignment: .topLeading)
        .opacity(progress.eased(from: 0.15, to: 0.75))
        .allowsHitTesting(bar.isOpen)
        .accessibilityHidden(!bar.isOpen)
        .disabled(!bar.isOpen)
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

struct CommandBarRow: View {
    let item: CommandBarItem
    let isSelected: Bool
    let radius: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.quiet)
                    .frame(width: 20)
                Text(item.title).font(.system(size: 13)).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 12)
                Text(item.detail).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(isSelected ? Theme.hover : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.985))
        .accessibilityIdentifier(isAI ? AIMark.prefix + "row" : "row")
    }

    private var isAI: Bool {
        switch item.action {
        case .go(let destination): destination.kind == .ask
        case .run(let command): command.feature != nil
        case .openChat: true
        case .switchTo: false
        }
    }

    private var symbol: String {
        switch item.action {
        case .go(let destination): destination.kind.symbol
        case .switchTo: "square.on.square"
        case .run: "command"
        case .openChat: Destination.Kind.ask.symbol
        }
    }
}
