import SelancarCore
import SwiftUI

/// The pages AI works on in one task, small: the icon of each site with a mark for what goes on there. Each mark has a
/// shape of its own. They keep their order while they work.
struct PageIcons: View {
    nonisolated static let height: CGFloat = 32
    private static let slot: CGFloat = 28

    let shell: ShellModel
    let chats: ChatController
    let chat: ChatID
    /// The one that is shown now.
    let current: TabID?
    /// More than that become a number.
    var most = TaskPages.shown
    let choose: (TabID) -> Void

    /// For the arrow keys: all icons are one stop for Tab.
    @State private var cursor: TabID?
    @FocusState private var hasKeys: Bool

    var body: some View {
        let _ = WorkCount.built("PageIcons")
        let all = chats.taskPages[chat] ?? []
        // A number that says "+1" takes as much room as the icon.
        let shown = Array(all.prefix(all.count > most ? most - 1 : most)), rest = all.dropFirst(shown.count)
        HStack(spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, page in
                let name = name(of: page.id), doing = page.doing.words
                Button {
                    choose(page.id)
                } label: {
                    PageIcon(site: site(of: page.id), doing: page.doing, isCurrent: page.id == current, store: shell.store)
                        .overlay { if hasKeys, KeyboardRing.shared.isShown, cursor == page.id { ring } }
                        .frame(width: Self.slot, height: PageIcons.height).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.94)).focusable(false)
                .help("\(name): \(doing)")
                .accessibilityLabel(say("Page \(index + 1) of \(all.count), \(name), \(doing)"))
                .accessibilityAddTraits(page.id == current ? .isSelected : [])
            }
            if !rest.isEmpty { more(Array(rest), after: shown.count, of: all.count) }
        }
        .fixedSize()
        .focusable(interactions: .activate).focusEffectDisabled().focused($hasKeys)
        .onChange(of: hasKeys) { cursor = shown.contains { $0.id == current } ? current : shown.first?.id }
        .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { press in
            guard !shown.isEmpty else { return .ignored }
            let index = shown.firstIndex { $0.id == cursor } ?? 0
            cursor = shown[min(max(index + (press.key == .leftArrow ? -1 : 1), 0), shown.count - 1)].id
            return .handled
        }
        .onKeyPress(keys: [.space, .return]) { _ in
            guard let cursor, shown.contains(where: { $0.id == cursor }) else { return .ignored }
            choose(cursor)
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("Pages of this task"))
    }

    private var ring: some View { Rounded(8).strokeBorder(Theme.accent, lineWidth: 2).frame(width: 26, height: 26) }

    private func more(_ pages: [TaskPage], after count: Int, of all: Int) -> some View {
        Menu {
            ForEach(pages) { page in Button("\(name(of: page.id)): \(page.doing.words)") { choose(page.id) } }
        } label: {
            Text("+\(pages.count)").words(11, .medium).monospacedDigit().foregroundStyle(Theme.quiet)
                .overlay(alignment: .topTrailing) {
                    if pages.contains(where: { $0.doing == .needsAnswer }) { PageMark(doing: .needsAnswer).offset(x: 9, y: -5) }
                }
                .frame(width: Self.slot, height: PageIcons.height).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(PressStyle(scale: 0.94)).menuIndicator(.hidden).fixedSize()
        .help(say("\(pages.count) more"))
        .accessibilityLabel(
            pages.contains { $0.doing == .needsAnswer }
                ? say("\(pages.count) more pages, one needs an answer") : say("\(pages.count) more pages"))
    }

    private func name(of tab: TabID) -> String { shell.nameOfPage(tab) }
    private func site(of tab: TabID) -> String { shell.siteOfPage(tab) }
}

extension ShellModel {
    func nameOfPage(_ tab: TabID) -> String { profile.model(tab)?.page?.displayTitle ?? say("Page") }
    func siteOfPage(_ tab: TabID) -> String { profile.model(tab)?.page?.url?.siteName ?? "" }
}

/// An icon with its mark in the corner.
struct PageIcon: View {
    let site: String
    let doing: TaskPage.Doing
    var isCurrent = false
    let store: BrowserStore

    var body: some View {
        SiteIcon(site: site, size: 16, store: store)
            .frame(width: 26, height: 26)
            .background { if isCurrent { Rounded(8).fill(Theme.field) } }
            .overlay(alignment: .bottomTrailing) { PageMark(doing: doing) }
    }
}

struct PageMark: View {
    let doing: TaskPage.Doing

    var body: some View {
        Group {
            switch doing {
            case .reading, .acting: AgentMarkView(mark: .working, size: 10)
            case .needsAnswer: AgentMarkView(mark: .needsAnswer, size: 10)
            case .paused: Sign("pause.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.accent)
            case .done: Sign("checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.quiet)
            }
        }
        .frame(width: 11, height: 11)
        .background(Circle().fill(Theme.input))
        .accessibilityHidden(true)
    }
}

/// Below the live picture: the icons, and the way to all pages at once.
struct PageIconsBelowPicture: View {
    let shell: ShellModel

    var body: some View {
        if let chats = shell.chats, let id = shell.chatWithPages {
            ViewThatFits(in: .horizontal) {
                row(chats, id, most: TaskPages.shown) { showAll(id, isShort: false) }
                row(chats, id, most: TaskPages.shown) { showAll(id, isShort: true) }
                row(chats, id, most: 4) { showAll(id, isShort: true) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func row(_ chats: ChatController, _ id: ChatID, most: Int, @ViewBuilder button: () -> some View) -> some View {
        HStack(spacing: 6) {
            PageIcons(shell: shell, chats: chats, chat: id, current: shell.pictured ?? shell.store.activeID, most: most) { tab in
                chats.keepPicture(on: tab, of: id)
                // Without a picture the person looks at one of the pages itself.
                if shell.pictured != tab, shell.view == .page, shell.allPages == nil, shell.store.activeID != tab,
                    chats.taskPages[id]?.contains(where: { $0.id == shell.store.activeID }) == true
                {
                    shell.showPage(ofTask: tab, from: .pointer)
                }
            }
            button()
        }
    }

    @ViewBuilder private func showAll(_ id: ChatID, isShort: Bool) -> some View {
        let isOpen = shell.allPages == id
        let run = { isOpen ? shell.closeAllPages() : shell.showAllPages(of: id, from: .pointer) }
        if isShort {
            IconButton(
                symbol: isOpen ? "xmark" : "square.grid.2x2", label: isOpen ? say("Show one page") : say("Show all"),
                iconSize: 12,
                action: run)
        } else {
            NoticeButton(title: isOpen ? say("Show one") : say("Show all"), isMain: false, action: run)
        }
    }
}
