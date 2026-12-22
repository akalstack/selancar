import SelancarCore
import SwiftUI

/// The address bar and the command bar are one surface with two sizes.
struct CommandBarView: View {
    let shell: ShellModel
    let layout: ShellLayout

    @Environment(MotionSettings.self) private var motion
    @FocusState private var isFocused: Bool

    private static let inputHeight: CGFloat = 50
    private static let rowHeight: CGFloat = 36
    private static let padding: CGFloat = 6

    private var bar: CommandBarModel { shell.bar }

    static func height(rows: Int) -> CGFloat {
        inputHeight + (rows == 0 ? 0 : CGFloat(rows) * rowHeight + padding * 2)
    }

    var body: some View {
        let items = shell.barItems
        let open = layout.commandBar(height: Self.height(rows: items.count))
        MorphSurface(
            progress: bar.progress, closed: layout.addressBar, open: open,
            closedRadius: 10, openRadius: 14,
            effects: motion.effects, isOpen: bar.isOpen
        ) { progress in
            ZStack(alignment: .topLeading) {
                closedContent(progress: progress)
                openContent(items, width: open.width, progress: progress)
            }
        }
        .animation(motion.move(.commandBarResults), value: items.count)
        .onChange(of: bar.isOpen) { _, isOpen in isFocused = isOpen }
        // The same bar opened for something else: select its text again.
        .onChange(of: bar.mode) { if bar.isOpen { isFocused = true } }
    }

    private func closedContent(progress: CGFloat) -> some View {
        let page = shell.store.activePage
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
                .offset(y: progress * ((Self.inputHeight - 20) / 2 - top))
                Text(page?.url?.siteName ?? "Search or enter address")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(page == nil ? Theme.quiet : Theme.ink)
                    .lineLimit(1)
                    .opacity(1 - progress.eased(from: 0, to: 0.35))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(width: layout.addressBar.width, height: layout.addressBar.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.985))
        .allowsHitTesting(!bar.isOpen)
        .accessibilityHidden(bar.isOpen)
        .accessibilityLabel("Address and commands")
        .accessibilityValue(page?.url?.absoluteString ?? "")
    }

    private func openContent(_ items: [CommandBarItem], width: CGFloat, progress: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField(placeholder, text: Bindable(bar).text)
                .textFieldStyle(.plain)
                .font(.system(size: 16))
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
                .onExitCommand { shell.closeBar(from: .keyboard) }
                .padding(.leading, 38)
                .padding(.trailing, 14)
                .frame(height: Self.inputHeight)
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    CommandBarRow(item: item, isSelected: index == bar.selection) {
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
        case .address, .newTab: "Search or enter address"
        case .commands: "Run a command"
        }
    }
}

private struct CommandBarRow: View {
    let item: CommandBarItem
    let isSelected: Bool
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
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isSelected ? Theme.hover : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.985))
    }

    private var symbol: String {
        switch item.action {
        case .open: "globe"
        case .search: "magnifyingglass"
        case .switchTo: "square.on.square"
        case .run: "command"
        }
    }
}
