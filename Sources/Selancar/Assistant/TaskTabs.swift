import SelancarCore
import SwiftUI

/// From a chat in the panel to the list. A dot says that another task has something to tell.
struct AllTasksButton: View {
    let shell: ShellModel
    let chats: ChatController

    var body: some View {
        let others = AssistantSign(chats.tasks.filter { $0.id != shell.chatID })
        let calls = if case .needsAnswer = others { true } else { others == .news }
        IconButton(symbol: "list.bullet", label: calls ? say("All tasks. Another one has news") : say("All tasks")) {
            shell.openList(from: .pointer)
        }
        .overlay(alignment: .topTrailing) {
            // On the corner of the symbol, as on the letter of the profile.
            Circle().fill(Theme.accent).frame(width: 7, height: 7)
                .padding(.top, 5.5).padding(.trailing, 5).opacity(calls ? 1 : 0)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// The tabs AI opened for a task, in one line of its chat. They are not in the list of tabs, which is the person's own.
struct TaskTabs: View {
    let shell: ShellModel
    let chats: ChatController
    let chat: ChatModel
    @Environment(MotionSettings.self) private var motion
    @State private var isHovering = false

    private static let fold = "tabs"
    private static let rowHeight: CGFloat = 32

    var body: some View {
        let _ = WorkCount.built("TaskTabs")
        let tabs = chats.openedTabs(of: chat.id)
        if !tabs.isEmpty {
            let isOpen = chat.folds.isOpen(Self.fold)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    line(tabs, isOpen: isOpen).fixedSize().layoutPriority(1)
                    Spacer(minLength: 0)
                    if shell.view == .page, let page = shell.ownPage { WayBack(shell: shell, page: page) }
                }
                if isOpen {
                    FadingScroll {
                        VStack(spacing: 1) { ForEach(tabs, id: \.self) { TaskTabRow(shell: shell, chats: chats, id: $0) } }
                    }
                    .frame(height: min(CGFloat(tabs.count), 5.5) * (Self.rowHeight + 1))
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 8).padding(.bottom, 4)
            .frame(maxWidth: shell.view == .page ? .infinity : TranscriptView.columnWidth + 32)
            .animation(motion.morph(.entry), value: isOpen)
        } else if let page = chats.closedPage(of: chat.id) {
            Button {
                shell.reopenPage(of: chat.id, from: .pointer)
            } label: {
                Label(say("Open page again"), sign: "arrow.clockwise").words(12, .medium)
                    .foregroundStyle(Theme.accent).padding(.horizontal, 8).frame(height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.97))
            .help(say("Open \(page.siteName) again"))
            .frame(maxWidth: shell.view == .page ? .infinity : TranscriptView.columnWidth + 32, alignment: .leading)
            .padding(.horizontal, 8).padding(.bottom, 4)
        }
    }

    private func line(_ tabs: [TabID], isOpen: Bool) -> some View {
        Button {
            chat.folds.toggle(Self.fold)
        } label: {
            HStack(spacing: 6) {
                HStack(spacing: -4) {
                    ForEach(tabs.prefix(3), id: \.self) { id in
                        SiteIcon(site: shell.profile.tab(id)?.url?.siteName ?? "", size: 15, store: shell.store)
                    }
                }
                Text(say(tabs.count, "1 tab", "\(tabs.count) tabs")).words(12, .medium)
                    .foregroundStyle(Theme.quiet)
                Sign("chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.symbol)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
            }
            .padding(.horizontal, 8).frame(height: 26)
            .background(Rounded(8).fill(isHovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.98))
        .onHover { isHovering = $0 }
        .accessibilityLabel(say(tabs.count, "1 tab of this task", "\(tabs.count) tabs of this task"))
        .accessibilityValue(isOpen ? say("Open") : say("Closed"))
    }
}

/// From AI's page to the one the person came from. It says which one that is.
struct WayBack: View {
    let shell: ShellModel
    let page: BrowserTab

    /// Written by the page, so without signs that turn text around.
    private var name: String {
        let site = page.url?.siteName ?? ""
        return AddressTitle.shown(page.displayTitle, beside: site) ?? site
    }

    var body: some View {
        Button {
            shell.showOwnPage(from: .pointer)
        } label: {
            HStack(spacing: 6) {
                TabIcon(shell: shell, id: page.id, name: name, size: 15)
                Text(say("Back to \(name)")).words(12, .medium).foregroundStyle(Theme.accent).lineLimit(1)
            }
            .padding(.horizontal, 8).frame(height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .help(say("The task goes on beside it"))
    }
}

private struct TaskTabRow: View {
    let shell: ShellModel
    let chats: ChatController
    let id: TabID
    @State private var isHovering = false
    /// Where a drag began that Escape ended.
    @State private var cancelled: CGPoint?
    @State private var isHeld = false

    var body: some View {
        if let tab = shell.profile.tab(id) {
            HStack(spacing: 8) {
                Button {
                    shell.showPage(ofTask: id, from: .pointer)
                } label: {
                    HStack(spacing: 8) {
                        SiteIcon(site: tab.url?.siteName ?? "", size: 16, store: shell.store)
                        Text(tab.displayTitle).words(13).foregroundStyle(Theme.ink).lineLimit(1)
                        Spacer(minLength: 0)
                        if let mark = chats.marks[id] { AgentMarkView(mark: mark, size: 13) }
                    }
                    .frame(maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 1))
                .accessibilityLabel(tab.displayTitle)
                .accessibilityHint(say("Shows the page"))
                .accessibilityActions { menu }
                if isMuted {
                    RowButton(
                        symbol: "speaker.slash.fill", label: say("Muted. Turn on the sound"), reach: .around(2)
                    ) { setMuted(false) }
                }
                // Their room is always there, so the marks beside them stay where they are.
                HStack(spacing: 0) {
                    RowButton(symbol: "plus.square.on.square", label: say("Keep as tab"), reach: .around(2)) {
                        keepTab()
                    }
                    RowButton(symbol: "xmark", label: say("Close tab"), reach: .around(2)) { close() }
                }
                .opacity(isHovering ? 1 : 0).allowsHitTesting(isHovering).accessibilityHidden(!isHovering)
            }
            .padding(.leading, 8).padding(.trailing, 4).frame(height: 32)
            .background(
                Rounded(8)
                    .fill(id == shell.store.activeID ? Theme.selected : isHovering ? Theme.hover : .clear)
            )
            .opacity(isHeld ? 0.4 : 1)
            .onHover { isHovering = $0 }
            .contextMenu { menu }
            .gesture(drag)
        }
    }

    @ViewBuilder private var menu: some View {
        Button(say("Show Page")) { shell.showPage(ofTask: id, from: .pointer) }
        Button(say("Keep as Tab")) { keepTab() }
        Button(isMuted ? say("Turn On Sound") : say("Mute")) { setMuted(!isMuted) }
        Divider()
        Button(say("Close Tab")) { close() }
    }

    private var isMuted: Bool { shell.profile.shell(of: id)?.store.isMuted(id) == true }
    private func setMuted(_ mutes: Bool) {
        shell.profile.shell(of: id)?.store.setMuted(mutes, id)
        shell.announce(mutes ? say("Muted") : say("Sound is on"))
    }

    private func keepTab() {
        chats.keepTabs([id], from: .pointer)
        shell.announce(say("Kept as a tab"))
    }

    private func close() { shell.profile.shell(of: id)?.closeTabs([id], from: .pointer) }

    /// Onto the list of tabs it becomes one of the person's, and over the page it opens beside it.
    private var drag: some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named("chat"))
            .onChanged { value in
                guard cancelled != value.startLocation, let stage = shell.stage as? StageView,
                    shell.store.tabs[id] != nil, let chat = stage.chat
                else { return }
                isHeld = true
                stage.hold(.tabs([id]), lead: id, at: stage.convert(chat.onStage(value.location), to: nil))
                shell.cancelHold = {
                    cancelled = value.startLocation
                    isHeld = false
                    shell.cancelHold = nil
                    stage.letGo(drops: false)
                }
            }
            .onEnded { _ in
                guard isHeld else { return }
                isHeld = false
                shell.stage?.letGo(drops: true)
            }
    }
}
