import SelancarCore
import SwiftUI

/// Where the rows of one turn are, as they were laid out last. The layout writes it, and the scroll position follows it in
/// the same frame.
nonisolated final class TurnGeometry: @unchecked Sendable {
    struct Row { var id: Int, y: CGFloat, height: CGFloat }
    /// SwiftUI may measure away from the main thread.
    private let lock = NSLock()
    private var state = State()

    struct State {
        var rows: [Row] = []
        /// The end of the words.
        var end: CGFloat = 0
        /// How far down in the turn the view begins once the question is near the top.
        var leadOffset: CGFloat = 0
        var size = CGSize.zero
        var viewport: CGFloat = 0
        var hasRoomToFollow = false
        /// Where the line about the work stands. It keeps its place while it fades out.
        var work: CGFloat?
    }

    var now: State { lock.withLock { state } }
    func set(_ next: State) { lock.withLock { state = next } }
    func row(_ id: Int) -> Row? { lock.withLock { state.rows.first { $0.id == id } } }
}

nonisolated struct RowID: LayoutValueKey {
    /// What stands below the words, with its room kept from the start.
    static let ways = -2
    /// The line that says what AI does. It has no room of its own: the answer begins where it stood.
    static let work = -3
    /// The card about AI on pages, which is no part of the chat.
    static let card = -4
    static let defaultValue = ways
}

/// A question with everything until the next one. Below the newest one there is room for the answer, as high as the view, so
/// new lines fill what is empty and nothing has to scroll. The room never gets smaller while the turn is the newest, or the
/// end of the chat would come up and push what is being read.
nonisolated struct TurnLayout: Layout {
    static let spacing: CGFloat = 18
    /// From the top of the view to a question that went there: below the soft edge.
    static let lead = spacing

    /// Covered by the input and what stands above it.
    var bottom: CGFloat = 0
    var viewport: CGFloat = 0
    /// The row that goes near the top.
    var leadRow: Int?
    var isNewest = false
    /// The view keeps up with the newest text and needs room for its next step.
    var follows = false
    var showsWork = false
    let geometry: TurnGeometry

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        measure(proposal.width ?? 640, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let state = measure(bounds.width, subviews)
        for (index, row) in state.rows.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + row.y), proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
        geometry.set(state)
    }

    private func measure(_ width: CGFloat, _ subviews: Subviews) -> TurnGeometry.State {
        var next = TurnGeometry.State(viewport: viewport)
        var y: CGFloat = 0
        for view in subviews {
            let id = view[RowID.self]
            let height = view.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
            if id == RowID.work {
                next.rows.append(TurnGeometry.Row(id: id, y: 0, height: height))
                continue
            }
            if height > 0 { y += id == RowID.ways ? 8 : Self.spacing }
            next.rows.append(TurnGeometry.Row(id: id, y: y, height: height))
            y += height
            if id != RowID.ways { next.end = y }
        }
        var height = y
        if let index = next.rows.firstIndex(where: { $0.id == RowID.work }) {
            let place = showsWork ? next.end + Self.spacing : geometry.now.work ?? next.end + Self.spacing
            next.rows[index].y = place
            next.work = place
            if showsWork {
                next.end = place + next.rows[index].height
                height = max(height, next.end)
            }
        }
        if isNewest {
            height += bottom
            if let leadRow, let row = next.rows.first(where: { $0.id == leadRow }) {
                // Of a very long question only the end stays in view.
                let shown = max(0, viewport - bottom) * 0.4
                next.leadOffset = max(0, row.y - Self.lead + max(0, row.height - shown))
                height = max(height, next.leadOffset + viewport)
            }
            if follows {
                height = max(height, next.end + bottom + viewport / 2)
                next.hasRoomToFollow = true
            }
            let old = geometry.now
            if old.size.width == width, old.viewport == viewport { height = max(height, old.size.height) }
        }
        next.size = CGSize(width: width, height: height)
        return next
    }
}

/// Says where a turn is in the scrolled document.
struct TurnMark: NSViewRepresentable {
    let turn: Int
    let reading: Reading

    final class Mark: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override var isFlipped: Bool { true }
    }

    func makeNSView(context: Context) -> Mark { Mark() }
    func updateNSView(_ view: Mark, context: Context) { reading.marks[turn] = Reading.Weak(view: view) }
}
