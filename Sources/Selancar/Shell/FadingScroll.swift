import SwiftUI

/// How much of the content lies beyond each edge, no more than the edge is soft.
private nonisolated struct HiddenEdges: Equatable {
    var top: CGFloat = 0
    var bottom: CGFloat = 0
}

/// For every small window, list and card: as high as what it shows, up to a limit. More than that scrolls, and then runs
/// out softly instead of being cut through a line.
struct FadingScroll<Content: View>: View {
    /// Nil fills the room it gets.
    var limit: CGFloat?
    let content: Content
    @State private var hidden = HiddenEdges()

    init(upTo limit: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.limit = limit
        self.content = content()
    }

    var body: some View {
        UpTo(limit: limit) {
            ScrollView(.vertical) {
                content
                    .onGeometryChange(for: HiddenEdges.self) { content in
                        guard let seen = content.bounds(of: .scrollView) else { return HiddenEdges() }
                        // Grows with what is hidden, so the edge never appears all at once.
                        func soft(_ beyond: CGFloat) -> CGFloat { min(FadingEdge.height, max(0, beyond.rounded())) }
                        return HiddenEdges(top: soft(seen.minY), bottom: soft(content.size.height - seen.maxY))
                    } action: {
                        hidden = $0
                    }
            }
            .slimScrollBar()
            .scrollBounceBehavior(.basedOnSize)
            .mask {
                VStack(spacing: 0) {
                    FadingEdge(hidden: hidden.top, isTop: true)
                    Rectangle()
                    FadingEdge(hidden: hidden.bottom, isTop: false)
                }
            }
        }
    }
}

/// The same sideways, for a table that is wider than its card. It keeps its whole height.
struct FadingRow<Content: View>: View {
    @ViewBuilder let content: Content
    /// As in `HiddenEdges`, with the left one as the top.
    @State private var hidden = HiddenEdges()

    var body: some View {
        ScrollView(.horizontal) {
            content
                .onGeometryChange(for: HiddenEdges.self) { content in
                    guard let seen = content.bounds(of: .scrollView) else { return HiddenEdges() }
                    func soft(_ beyond: CGFloat) -> CGFloat { min(FadingEdge.height, max(0, beyond.rounded())) }
                    return HiddenEdges(top: soft(seen.minX), bottom: soft(content.size.width - seen.maxX))
                } action: {
                    hidden = $0
                }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .mask {
            HStack(spacing: 0) {
                edge(hidden.top, from: .leading, to: .trailing)
                Rectangle()
                edge(hidden.bottom, from: .trailing, to: .leading)
            }
        }
    }

    private func edge(_ hidden: CGFloat, from start: UnitPoint, to end: UnitPoint) -> some View {
        LinearGradient(colors: [.black.opacity(1 - hidden / FadingEdge.height), .black], startPoint: start, endPoint: end)
            .frame(width: FadingEdge.height)
    }
}

private struct FadingEdge: View {
    nonisolated static let height: CGFloat = 18
    let hidden: CGFloat
    let isTop: Bool

    var body: some View {
        LinearGradient(
            colors: [.black.opacity(1 - hidden / Self.height), .black], startPoint: isTop ? .top : .bottom,
            endPoint: isTop ? .bottom : .top
        )
        .frame(height: Self.height)
    }
}

extension ScrollViewProxy {
    /// Keeps the chosen row in view together with the next one in this direction, so it never lies in the soft edge.
    func follow<ID: Hashable>(_ index: Int, from old: Int, id: (Int) -> ID?) {
        for row in [index, index < old ? index - 1 : index + 1] { if let id = id(row) { scrollTo(id) } }
    }
}

/// One view, as high as it wants to be, and never higher than the limit or the room there is.
private struct UpTo: Layout {
    let limit: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        guard let limit else { return view.sizeThatFits(proposal) }
        let wanted = view.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: wanted.width, height: min(wanted.height, limit, proposal.height ?? .infinity))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
