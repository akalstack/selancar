import SelancarAssistant
import SelancarCore
import SwiftUI

/// Around the input of a new tab: the logo above it, pinned sites and suggestions below. The input itself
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
            let tab = shell.space.look.look.newTab
            let isOnPicture = tab.background == .picture && shell.space.look.picture != nil
            let isTyping = !(shell.tab?.input.isEmpty ?? true)
            ZStack(alignment: .top) {
                if !tab.showsLogo {
                    Color.clear.frame(height: 1).accessibilityElement().accessibilityLabel("New Tab")
                        .accessibilityAddTraits(.isHeader)
                }
                if tab.showsLogo {
                    LogoView(motion: shell.view == .start ? .sway : .still)
                        .frame(width: ShellLayout.startLogo, height: ShellLayout.startLogo)
                        .accessibilityElement()
                        .accessibilityLabel("New Tab")
                        .accessibilityAddTraits(.isHeader)
                        .offset(y: input.minY - ShellLayout.startGap - ShellLayout.startLogo)
                }

                VStack(spacing: 28) {
                    if shell.space.isPrivate {
                        Text(
                            "Private window. History, cookies and searches are forgotten when it closes. Downloads and bookmarks stay."
                        )
                        .font(.system(size: 13)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center)
                        .frame(width: min(input.width, 440))
                    }
                    if shell.hasStartSites, card.size.height > 480 { StartSites(shell: shell, isOnPicture: isOnPicture) }
                    if tab.showsSuggestions, let chats = shell.chats {
                        AIItem(.suggestions, "suggestions", shell.ai) {
                            Suggestions(shell: shell, chats: chats).frame(width: min(input.width, 640))
                        }
                    }
                }
                .offset(y: input.maxY + 28)
                // Matches appear here while typing.
                .opacity(isTyping ? 0 : 1)
                .allowsHitTesting(!isTyping)
                .accessibilityHidden(isTyping)
                .transaction(value: shell.store.activeID) { $0.animation = nil }
                .animation(motion.fade, value: isTyping)

                if !shell.space.look.isFixed {
                    CustomizeButton(shell: shell, isOnPicture: isOnPicture)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(14)
                        .opacity(shell.customizer.isOpen ? 0 : 1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
        }
    }
}

private struct Suggestions: View {
    let shell: ShellModel
    let chats: ChatController

    var body: some View {
        let _ = WorkCount.built("Suggestions")
        let made = StartSuggestion.make(
            tabs: shell.tabsForAI, chats: chats.closedChats.map { ($0.id, $0.title) },
            samples: chats.core == nil ? DemoAssistant.suggestions : StartSuggestion.first, areDemo: chats.core == nil)
        ChipFlow(spacing: 8) {
            ForEach(made) { suggestion in
                Chip(title: suggestion.title, isSample: suggestion.isSample) { choose(suggestion) }
                    .contextMenu { HideSuggestions(shell: shell) }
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

extension ShellModel {
    /// Without any, no gap stays.
    fileprivate var hasStartSites: Bool {
        let tab = space.look.look.newTab
        guard tab.showsSites else { return false }
        return switch tab.sites {
        case .pinned: !store.tabs.pinned.isEmpty
        case .chosen: !tab.chosen.isEmpty
        case .visited: !visitedMost.isEmpty
        }
    }

    /// A private window has no history, so nothing of it can get here.
    fileprivate var visitedMost: [URL] {
        guard !space.isPrivate else { return [] }
        return space.library.frequentSites.prefix(NewTabLook.mostSites).compactMap { URL(string: "https://\($0)/") }
    }
}

/// In the menu of every suggestion, where it can be turned off at once.
struct HideSuggestions: View {
    let shell: ShellModel
    var body: some View { Button("Hide Suggestions") { shell.hideSuggestions() } }
}

extension ShellModel {
    /// The same switch as in Settings.
    func hideSuggestions() {
        withAnimation(motion.fade) { ai.set(.suggestions, false) }
        notify(Notice(text: "Suggestions are hidden. Settings > AI brings them back.", kind: "suggestions"))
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

/// A row of sites, large enough to hit without looking: pinned tabs, chosen by hand, or visited most.
private struct StartSites: View {
    let shell: ShellModel
    /// Quiet words could not be read there.
    let isOnPicture: Bool

    var body: some View {
        let _ = WorkCount.built("Apps")
        let tab = shell.space.look.look.newTab
        HStack(spacing: 8) {
            switch tab.sites {
            case .pinned:
                ForEach(shell.store.tabs.pinned.prefix(NewTabLook.mostSites)) { tab in
                    let name = (tab.home ?? tab.url)?.siteName ?? tab.title
                    StartSite(name: name, isOnPicture: isOnPicture, unread: shell.store.models[tab.id]?.page?.unread) {
                        shell.run(.switchTo(tab.id), from: .pointer)
                    } icon: {
                        if let icon = shell.store.icon(of: tab.id) {
                            SitePicture(icon: icon, size: 24)
                        } else {
                            SiteTile(name: name, size: 26)
                        }
                    }
                }
            case .chosen: ForEach(tab.chosen) { site($0.url, $0.name) }
            case .visited: ForEach(shell.visitedMost, id: \.self) { url in site(url, url.siteName) }
            }
        }
    }

    private func site(_ url: URL, _ name: String) -> some View {
        StartSite(name: name, isOnPicture: isOnPicture) {
            shell.openSite(url)
        } icon: {
            StartSiteIcon(shell: shell, url: url, name: name, size: 24)
        }
    }
}

private struct StartSite<Icon: View>: View {
    let name: String
    let isOnPicture: Bool
    var unread: Unread?
    let open: () -> Void
    @ViewBuilder let icon: Icon

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: open) {
            VStack(spacing: 7) {
                icon.frame(width: 44, height: 44)
                    .background(shape.fill(Theme.field)).background { if isOnPicture { shape.fill(Theme.surface.opacity(0.75)) } }
                    .overlay(alignment: .topTrailing) { if let unread { UnreadBadge(unread: unread).offset(x: 4, y: -4) } }
                Text(name).font(.system(size: 11)).foregroundStyle(isOnPicture ? Theme.ink : Theme.quiet).lineLimit(1)
            }
            .frame(width: 66)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.94))
        .accessibilityLabel(name)
    }
}

/// The icon the profile has already. Nothing is fetched for it.
struct StartSiteIcon: View {
    let shell: ShellModel
    let url: URL
    let name: String
    let size: CGFloat

    var body: some View {
        if let icon = shell.space.icons[url.siteName] {
            SitePicture(icon: icon, size: size)
        } else {
            SiteTile(name: name, size: size + 2)
        }
    }
}

/// Quiet, in the corner of a new tab.
private struct CustomizeButton: View {
    let shell: ShellModel
    let isOnPicture: Bool

    var body: some View {
        IconButton(symbol: "paintpalette", label: "Customize") { shell.customize(from: .pointer) }
            .background { if isOnPicture { Circle().fill(Theme.surface.opacity(0.75)).padding(3) } }
    }
}
