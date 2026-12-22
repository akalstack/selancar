import SelancarAssistant
import SelancarCore
import SwiftUI

/// Around the input of a new tab: the logo and a greeting above it, suggestions and Apps below. The input itself
/// belongs to the stage, because it travels.
struct StartView: View {
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let _ = WorkCount.built("StartView")
        GeometryReader { card in
            // The same place the stage gives the input.
            let layout = ShellLayout(
                window: CGSize(width: card.size.width + ShellLayout.margin * 2, height: card.size.height + 60),
                isSidebarOpen: false, isAssistantOpen: false, view: .start, hasPage: false)
            let input = layout.input(height: shell.inputHeight).offsetBy(dx: -ShellLayout.margin, dy: -ShellLayout.toolbarHeight)
            let isTyping = !(shell.tab?.input.text.isEmpty ?? true)
            ZStack(alignment: .top) {
                VStack(spacing: 15) {
                    LogoView(motion: shell.view == .start ? .sway : .still).frame(width: 46, height: 46).accessibilityHidden(true)
                    // The hour, not the minute, so it is written once an hour at most.
                    TimelineView(.everyMinute) { time in
                        GreetingText(
                            greeting: Greeting(hour: LaunchOptions.hour ?? Calendar.current.component(.hour, from: time.date)))
                    }
                }
                .frame(height: 100)
                .padding(.horizontal, 20)
                .offset(y: input.minY - 100 - min(48, input.minY * 0.18))

                VStack(spacing: 28) {
                    if shell.space.isPrivate {
                        Text(
                            "Private window. History, cookies and searches are forgotten when it closes. Downloads and bookmarks stay."
                        )
                        .font(.system(size: 13)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center)
                        .frame(width: min(input.width, 440))
                    }
                    if let chats = shell.chats { Suggestions(shell: shell, chats: chats).frame(width: min(input.width, 640)) }
                    if !shell.store.tabs.pinned.isEmpty, card.size.height > 480 { Apps(shell: shell) }
                }
                .offset(y: input.maxY + 28)
                // Matches appear here while typing.
                .opacity(isTyping ? 0 : 1)
                .allowsHitTesting(!isTyping)
                .accessibilityHidden(isTyping)
                .animation(motion.fade, value: isTyping)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
            .onChange(of: shell.tab?.input.text) { shell.space.library.look(for: shell.tab?.input.text ?? "") }
        }
    }
}

private struct Suggestions: View {
    let shell: ShellModel
    let chats: ChatController

    var body: some View {
        let _ = WorkCount.built("Suggestions")
        let made = StartSuggestion.make(
            tabs: shell.store.tabs.tabs, chats: chats.closedChats.map { ($0.id, $0.title) },
            samples: chats.core == nil ? DemoAssistant.suggestions : StartSuggestion.first, areDemo: chats.core == nil)
        AIItem(.chat, "suggestions", shell.ai) {
            ChipFlow(spacing: 8) {
                ForEach(made) { suggestion in
                    Chip(title: suggestion.title, isSample: suggestion.isSample) { choose(suggestion) }
                }
            }
        }
    }

    private func choose(_ suggestion: StartSuggestion) {
        switch suggestion.action {
        case .ask(let question, let tabs): shell.ask(question, sharing: tabs)
        case .openChat(let id): shell.openChat(id, from: .pointer)
        }
    }
}

private struct Chip: View {
    let title: String
    let isSample: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Circle().fill(Theme.accent).frame(width: 7, height: 7)
                Text(title).font(.system(size: 13)).foregroundStyle(Theme.ink).lineLimit(1)
                if isSample { DemoTag() }
            }
            .padding(.leading, 13).padding(.trailing, isSample ? 8 : 13).frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.surface.opacity(0.6)))
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(isHovering ? Theme.hover : Theme.field))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .onHover { isHovering = $0 }
    }
}

/// Puts what fits into centered rows.
private struct ChipFlow: Layout {
    let spacing: CGFloat

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> [[(index: Int, size: CGSize)]] {
        var rows: [[(Int, CGSize)]] = [[]]
        var used: CGFloat = 0
        for (index, view) in subviews.enumerated() {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if used > 0, used + spacing + size.width > width {
                rows.append([])
                used = 0
            }
            rows[rows.count - 1].append((index, size))
            used += size.width + (used > 0 ? spacing : 0)
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 640
        let rows = rows(width, subviews)
        let heights = rows.map { $0.map(\.size.height).max() ?? 0 }
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(bounds.width, subviews) {
            var x = bounds.midX - (row.map(\.size.width).reduce(0, +) + spacing * CGFloat(max(0, row.count - 1))) / 2
            for (index, size) in row {
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += (row.map(\.size.height).max() ?? 0) + spacing
        }
    }
}

/// Pinned tabs, large enough to hit without looking.
private struct Apps: View {
    let shell: ShellModel

    var body: some View {
        let _ = WorkCount.built("Apps")
        HStack(spacing: 8) {
            ForEach(shell.store.tabs.pinned.prefix(8)) { tab in
                Button {
                    shell.run(.switchTo(tab.id), from: .pointer)
                } label: {
                    VStack(spacing: 7) {
                        icon(tab).frame(width: 44, height: 44)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.field))
                            .overlay(alignment: .topTrailing) {
                                if let unread = shell.store.models[tab.id]?.page?.unread {
                                    UnreadBadge(unread: unread).offset(x: 4, y: -4)
                                }
                            }
                        Text(name(tab)).font(.system(size: 11)).foregroundStyle(Theme.quiet).lineLimit(1)
                    }
                    .frame(width: 66)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.94))
                .accessibilityLabel(name(tab))
            }
        }
    }

    private func name(_ tab: BrowserTab) -> String { (tab.home ?? tab.url)?.siteName ?? tab.title }

    @ViewBuilder private func icon(_ tab: BrowserTab) -> some View {
        if let icon = shell.store.icon(of: tab.id) {
            Image(nsImage: icon).resizable().interpolation(.high).scaledToFit().frame(width: 24, height: 24)
        } else {
            SiteTile(name: name(tab), size: 26)
        }
    }
}

private struct GreetingText: View {
    let greeting: Greeting
    @Environment(\.colorSchemeContrast) private var contrast
    private static let size: CGFloat = 33

    var body: some View {
        let isStrong = contrast == .increased
        HStack(alignment: .firstTextBaseline, spacing: Self.size * 0.27) {
            Theme.title(greeting.hello, size: Self.size).foregroundStyle(isStrong ? Theme.ink : Theme.hello)
            Theme.title(greeting.question, size: Self.size).foregroundStyle(
                isStrong
                    ? AnyShapeStyle(Theme.ink)
                    : AnyShapeStyle(
                        LinearGradient(
                            stops: [
                                .init(color: Theme.questionStart, location: 0.25), .init(color: Theme.questionEnd, location: 1),
                            ],
                            startPoint: .leading, endPoint: .trailing)))
        }
        .lineLimit(1).fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(greeting.text)
        .accessibilityAddTraits(.isHeader)
    }
}
