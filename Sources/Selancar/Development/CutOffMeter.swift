import SwiftUI

/// Notices words of the browser that do not fit in their place, for looking at every screen in another language. Only a
/// check of the language has it on.
struct CutOffMeter: ViewModifier {
    static let isOn = LaunchOptions.languages != nil

    /// The height of all words in the width there is, and the width of them on one line.
    @State private var height: CGFloat = 0
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        if Self.isOn {
            content.background {
                content.lineLimit(nil).fixedSize(horizontal: false, vertical: true).hidden()
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        height = $0
                    }
                    .accessibilityHidden(true)
            }
            .background {
                content.lineLimit(1).fixedSize().hidden()
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.width
                    } action: {
                        width = $0
                    }
                    .accessibilityHidden(true)
            }
            .background { Place(wanted: CGSize(width: width, height: height)).accessibilityHidden(true) }
        } else {
            content
        }
    }

    private struct Place: NSViewRepresentable {
        let wanted: CGSize

        func makeNSView(context: Context) -> Mark { Mark() }
        func updateNSView(_ view: Mark, context: Context) { view.wanted = wanted }
        func sizeThatFits(_ proposal: ProposedViewSize, nsView: Mark, context: Context) -> CGSize? {
            CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
        }
    }

    final class Mark: NSView {
        var wanted = CGSize.zero
        var isSeen: Bool { bounds.width > 0 && wanted.width > 0 && !visibleRect.isEmpty }
        /// Too long for one line, and without the height for more of them.
        var isCut: Bool { isSeen && wanted.width > bounds.width + 1.5 && wanted.height > bounds.height + 4 }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    /// How many words were measured, so that a check knows that it looked at something.
    static func count(in view: NSView) -> Int {
        ((view as? Mark)?.isSeen == true ? 1 : 0) + view.subviews.reduce(0) { $0 + count(in: $1) }
    }

    /// The places in a window where words are cut, on the screen.
    static func cuts(in view: NSView) -> [CGRect] {
        if view.isHidden || view.alphaValue == 0 { return [] }
        if let mark = view as? Mark {
            return mark.isCut ? [mark.window?.convertToScreen(mark.convert(mark.bounds, to: nil)) ?? .zero] : []
        }
        return view.subviews.flatMap(cuts)
    }
}
