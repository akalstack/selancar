import SwiftUI

/// The list of parts beside a page, in Settings and the Gallery. The arrow keys move in it.
struct SideList<Item: Hashable, Rows: View>: View {
    let label: String
    let items: [Item]
    /// Asked at the moment of a key. Two quick presses can come before the list is drawn again.
    let chosen: () -> Item?
    let open: (Item) -> Void
    /// Gets whether the chosen row shows the ring of the keyboard.
    @ViewBuilder let rows: (Bool) -> Rows
    @FocusState private var isInList: Bool

    static var width: CGFloat { 200 }
    /// Between two groups of rows. They stand together without a heading.
    static var gap: CGFloat { 11 }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) { rows(isInList && KeyboardRing.shared.isShown) }
            .focusable().focusEffectDisabled().focused($isInList)
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                let now = chosen().flatMap { items.firstIndex(of: $0) } ?? 0
                let next = now + (press.key == .downArrow ? 1 : -1)
                if items.indices.contains(next) { open(items[next]) }
                return .handled
            }
            .accessibilityElement(children: .contain).accessibilityLabel(label)
    }
}

struct SideListButton: View {
    let title: String
    /// Nil is a row below another one, that says more exactly what is shown.
    var symbol: String?
    var count = 0
    let isChosen: Bool
    /// The keyboard is in the list, and was used to move there.
    var hasRing = false
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        let shape = Rounded(Theme.buttonRadius)
        Button(action: action) {
            HStack(spacing: 10) {
                Group {
                    if let symbol { Sign(symbol).font(.system(size: 13)) } else { Color.clear.frame(height: 1) }
                }
                .frame(width: 18).foregroundStyle(isChosen ? Theme.ink : Theme.symbol)
                Text(title).words(symbol == nil ? 12.5 : 13, isChosen ? .medium : .regular).lineLimit(1)
                    .foregroundStyle(isChosen || symbol != nil ? Theme.ink : Theme.quiet)
                Spacer(minLength: 0)
                if count > 0 { Text("\(count)").words(11).monospacedDigit().foregroundStyle(Theme.quiet) }
            }
            .padding(.horizontal, 9).frame(height: symbol == nil ? 28 : 32)
            .background { if isChosen { QuietField() } else if isHovering { shape.fill(Theme.hover) } }
            .overlay { if isChosen, hasRing { shape.strokeBorder(Theme.accent, lineWidth: 2) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel(count > 0 ? "\(title), \(count)" : title).accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
