import SelancarCore
import SwiftUI

/// A small card over the page that waits for an answer: what a site asks for, a password to save, an extension to add.
/// Who asks stands on top, the answers below. It is always solid, and no theme changes its words.
struct PageCard<Icon: View, Content: View, Buttons: View>: View {
    let title: String
    var detail = ""
    /// What the pointer shows, such as the whole address.
    var help = ""
    /// The end of a long address says whose site it is.
    var cutsTitle = Text.TruncationMode.tail
    @ViewBuilder let icon: Icon
    @ViewBuilder let content: Content
    @ViewBuilder let buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                icon.frame(width: PageCardSize.icon, height: PageCardSize.icon).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).words(13, .semibold).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(cutsTitle)
                    if !detail.isEmpty {
                        Text(detail).font(Font(PageCardSize.font)).foregroundStyle(Theme.quiet)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(minHeight: PageCardSize.icon)
            }
            .help(help)
            content
            Spacer(minLength: PageCardSize.gap)
            HStack(spacing: 8) { buttons }
        }
        .padding(PageCardSize.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.isFloating, true)
        .background(FloatingPanel(shape: Rounded(Theme.sheetRadius)))
        .accessibilityElement(children: .contain)
    }
}

/// The page has to know where the card takes clicks before it is drawn, so its height is counted.
enum PageCardSize {
    static let width: CGFloat = 360
    static let inset: CGFloat = 16
    static let icon: CGFloat = 36
    static let gap: CGFloat = 14
    static let button: CGFloat = 28
    static let font = NSFont.systemFont(ofSize: 12.5)

    /// With what lies between the words and the buttons.
    static func height(detail: String, content: CGFloat = 0) -> CGFloat {
        let words = 18 + text(detail, width: width - inset * 2 - icon - 12)
        return inset * 2 + max(icon, words) + content + gap + button
    }

    static func text(_ text: String, width: CGFloat) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let size = (text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
        return ceil(size.height)
    }
}

/// The sign of a card that Selancar itself shows, and not a site.
struct PageCardSign: View {
    let symbol: String

    var body: some View {
        Sign(symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.accent)
            .frame(width: PageCardSize.icon, height: PageCardSize.icon)
            .background(Rounded(10).fill(Theme.accent.opacity(0.13)))
    }
}
