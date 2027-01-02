import AppKit
import NuaCore
import SwiftUI

/// The name of a group. A click folds it, a double click changes its name, and dragging it moves the group.
struct GroupHeading: View {
    @Environment(\.tabCorner) private var corner
    let shell: ShellModel
    let id: TabGroup.ID
    let name: String
    let isFolded: Bool
    let count: Int
    /// In the sidebar there is room for the arrow, right after the name.
    let isRow: Bool
    let reach: EdgeReach
    @Environment(MotionSettings.self) private var motion
    @Environment(\.profileColor) private var profileColor
    @State private var isHovering = false
    /// Around the label on top.
    static let labelEdge: CGFloat = 4
    /// Of the dot, from the left end of the row. The line of the group stands below it.
    static let dotMiddle: CGFloat = 19

    /// How wide each name is on top, so the first tab follows its label as closely as one tab the other.
    static func widths(in shell: ShellModel) -> [TabGroup.ID: CGFloat] {
        let groups = shell.store.tabs.groups
        guard !groups.isEmpty else { return [:] }
        let font = Typeface.font(12, .semibold, in: shell.space.look.style.font)
        return Dictionary(
            groups.map { group in
                // While it gets a new one there is room to write.
                if shell.store.renamedGroup == group.id { return (group.id, 128) }
                return (group.id, (group.name as NSString).size(withAttributes: [.font: font]).width.rounded(.up) + 1)
            }, uniquingKeysWith: { first, _ in first })
    }

    private var group: TabGroup? { shell.store.tabs[group: id] }
    private var mark: AgentMark? { shell.chats?.mark(in: id) }

    var body: some View {
        let _ = WorkCount.built("GroupHeading")
        let color = Theme.group(group?.color ?? .blue)
        HStack(spacing: isRow ? 8 : 6) {
            if isRow { Circle().fill(color).frame(width: 8, height: 8).frame(width: 20) }
            if !isRow, shell.store.renamedGroup != id {
                // On top it is a small label in the color of the group.
                HStack(spacing: 5) {
                    Text(name).words(12, .semibold).lineLimit(1)
                    if isFolded { Text("\(count)").words(11, .medium).monospacedDigit().fixedSize().opacity(0.85) }
                }
                .foregroundStyle(Theme.onAccent)
                .padding(.horizontal, 8).frame(height: 20).background(Rounded(Theme.smallRadius).fill(color))
                if isFolded, let mark { AgentMarkView(mark: mark, size: 12).transition(.opacity) }
            } else if shell.store.renamedGroup == id {
                NameField(name: group?.name ?? "") { shell.finishRenaming($0) }
            } else {
                Text(name).words(13, .medium).foregroundStyle(isHovering ? Theme.ink : Theme.quiet)
                    .lineLimit(1)
                Sign("chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.symbol)
                    .rotationEffect(.degrees(isFolded ? 0 : 90))
                    .animation(motion.move(.toggle), value: isFolded)
                    .frame(width: 10).padding(.leading, -3)
                Spacer(minLength: 0)
                if isFolded, let mark { AgentMarkView(mark: mark, size: 12).transition(.opacity) }
                if isFolded {
                    Text("\(count)").words(11, .medium).monospacedDigit().foregroundStyle(Theme.quiet)
                        .fixedSize()
                }
            }
        }
        .padding(.leading, isRow ? 9 : Self.labelEdge).padding(.trailing, isRow ? 10 : Self.labelEdge)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(
            Rounded(corner).fill(isHovering ? isRow ? Theme.hover(of: profileColor) : color.opacity(0.1) : .clear)
        )
        .contentShape(Reaching(reach))
        .pointed { isHovering = $0 }
        .accessibilityElement(children: shell.store.renamedGroup == id ? .contain : .ignore)
        .accessibilityLabel(say("Group \(name)"))
        .accessibilityValue(
            (isFolded ? say(count, "1 tab, folded", "\(count) tabs, folded") : say(count, "1 tab, open", "\(count) tabs, open"))
                + (mark.map { ", \($0.label)" } ?? "")
        )
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) { shell.toggleFold(id, from: .keyboard) }
        .accessibilityAction(named: "Rename") { shell.store.renamedGroup = id }
        .accessibilityAction(named: "Ungroup") { shell.store.arrange { $0.ungroup(id) } }
        .accessibilityAction(named: "Close group") { shell.closeGroup(id, from: .keyboard) }
    }
}

/// Return keeps the new name, Escape the old one. Going elsewhere keeps what was typed.
private struct NameField: View {
    @State var name: String
    let finish: (String?) -> Void
    @FocusState private var isFocused: Bool
    @State private var isDone = false

    init(name: String, finish: @escaping (String?) -> Void) {
        _name = State(initialValue: name)
        self.finish = finish
    }

    var body: some View {
        TextField(say("Name"), text: $name)
            .textFieldStyle(.plain).words(13, .medium).foregroundStyle(Theme.ink)
            .focused($isFocused)
            .onAppear { isFocused = true }
            .onSubmit { end(name) }
            .onExitCommand { end(nil) }
            .onChange(of: isFocused) { _, isFocused in if !isFocused { end(name) } }
            .accessibilityLabel(say("Name of the group"))
    }

    private func end(_ name: String?) {
        guard !isDone else { return }
        isDone = true
        finish(name)
    }
}

/// Tabs that were not used for a while. Nothing is closed: they wait here. In the sidebar it can clear them, like the
/// heading over the open tabs, and the room for that is always there.
struct EarlierHeading: View {
    @Environment(\.tabCorner) private var corner
    let shell: ShellModel
    let count: Int
    let isOpen: Bool
    let isRow: Bool
    let reach: EdgeReach
    let hasCursor: Bool
    let toggle: () -> Void
    @Environment(MotionSettings.self) private var motion
    @Environment(\.profileColor) private var profileColor
    @State private var isHovering = false

    var body: some View {
        let _ = WorkCount.built("EarlierHeading")
        let isAwake = isHovering || hasCursor, canClear = shell.isAvailable(.clearEarlier)
        Button(action: toggle) {
            HStack(spacing: 8) {
                Sign("clock").font(.system(size: 12, weight: .medium)).frame(width: isRow ? 20 : 14)
                Text(say("Earlier")).words(13).lineLimit(1).fixedSize()
                if isRow { Spacer(minLength: 0) }
                Text("\(count)").words(11, .medium).monospacedDigit().frame(
                    minWidth: isRow ? Self.number : 0, alignment: .trailing)
                if isRow {
                    Sign("chevron.right").font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(isOpen ? 90 : 0)).animation(motion.move(.toggle), value: isOpen)
                        .frame(width: Self.arrow)
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(.leading, isRow ? 9 : 8).padding(.trailing, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(
                Rounded(corner).fill(
                    isHovering ? Theme.hover(of: profileColor) : .clear)
            )
            .contentShape(Reaching(reach))
        }
        .buttonStyle(PressStyle(scale: 1))
        .accessibilityLabel(say("Earlier"))
        .accessibilityValue(
            isOpen ? say(count, "1 tab, open", "\(count) tabs, open") : say(count, "1 tab, folded", "\(count) tabs, folded")
        )
        // Beside the button and not in it: a button inside a button gets no clicks.
        .overlay(alignment: .trailing) {
            if isRow, canClear {
                ClearButton(shell: shell, command: .clearEarlier, isAwake: isAwake)
                    .padding(.trailing, 10 + Self.arrow + 8 + Self.number + 2)
            }
        }
        .pointed { isHovering = $0 }
        .animation(motion.fade, value: isAwake)
        .contextMenu {
            Button(say("Clear Earlier")) { shell.perform(.clearEarlier, from: .pointer) }.disabled(!canClear)
        }
    }

    /// Room for three digits.
    private static let number: CGFloat = 22
    private static let arrow: CGFloat = 14
}

/// The word **Clear** on a heading. Only the word fades. The button is always there for VoiceOver and the keyboard.
private struct ClearButton: View {
    let shell: ShellModel
    let command: BrowserCommand
    let isAwake: Bool
    @Environment(MotionSettings.self) private var motion
    @Environment(\.profileColor) private var profileColor
    @State private var isOver = false

    var body: some View {
        Button {
            shell.perform(command, from: .pointer)
        } label: {
            Text(say("Clear", meaning: "the open tabs")).words(12, .medium).lineLimit(1).fixedSize()
                .foregroundStyle(isOver ? Theme.ink : Theme.quiet)
                .opacity(isAwake ? 1 : 0)
                .padding(.horizontal, 7).frame(maxHeight: 20)
                .background(Rounded(Theme.smallRadius).fill(isOver ? Theme.hover(of: profileColor) : .clear))
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.96))
        .pointed { isOver = $0 }
        .animation(motion.fade, value: isOver)
        .hoverLabel(say("Close tabs you are not using"), keys: shell.keys(command))
        .accessibilityLabel(command.title)
    }
}

/// The line over the tabs in the sidebar. At rest it is only the space above them: its name and what it can do show when the
/// pointer or the arrow keys are on it, while the list is folded, and always with Increase Contrast. The room for that is
/// always there, so nothing moves.
struct TabsHeading: View {
    let shell: ShellModel
    let isFolded: Bool
    let count: Int
    let reach: EdgeReach
    let hasCursor: Bool
    @Environment(MotionSettings.self) private var motion
    @Environment(\.profileColor) private var profileColor
    @State private var isHovering = false

    var body: some View {
        let _ = WorkCount.built("TabsHeading")
        let isAwake = isHovering || hasCursor, canClear = shell.isAvailable(.clearTabs)
        HStack(spacing: 2) {
            Button {
                shell.foldTabs(from: .pointer)
            } label: {
                HStack(spacing: 5) {
                    Text(say("Tabs")).words(12, .medium).lineLimit(1).fixedSize()
                    // Folded it stays, or nobody would know where the other tabs are.
                    Sign("chevron.right").font(.system(size: 8, weight: .bold))
                        .rotationEffect(.degrees(isFolded ? 0 : 90)).animation(motion.move(.toggle), value: isFolded)
                        .opacity(isAwake || isFolded ? 1 : 0)
                }
                .foregroundStyle(isAwake ? Theme.ink : Theme.quiet)
                .opacity(isAwake || isFolded || DisplayNeeds.shared.increasesContrast ? 1 : 0)
                .padding(.leading, 9)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Reaching(EdgeReach(top: reach.top, left: reach.left, bottom: reach.bottom)))
            }
            .buttonStyle(PressStyle(scale: 1))
            .accessibilityLabel(say("Tabs"))
            .accessibilityValue(
                isFolded ? say(count, "1 tab, folded", "\(count) tabs, folded") : say(count, "1 tab, open", "\(count) tabs, open")
            )
            if canClear { ClearButton(shell: shell, command: .clearTabs, isAwake: isAwake) }
            if isFolded {
                RowButton(symbol: "plus", label: say("New Tab"), size: RowButton.compact) {
                    shell.perform(.newTab, from: .pointer)
                }
                .transition(.opacity)
            }
        }
        .padding(.trailing, 5)
        .contentShape(Rectangle())
        .pointed { isHovering = $0 }
        .animation(motion.fade, value: isAwake)
        .contextMenu {
            Button(isFolded ? say("Show All Tabs") : say("Fold Tabs")) { shell.foldTabs(from: .pointer) }
            Button(say("Clear Tabs")) { shell.perform(.clearTabs, from: .pointer) }.disabled(!canClear)
        }
    }
}

/// Where the arrow keys are.
struct CursorRing: View {
    @Environment(\.tabCorner) private var corner
    let frame: CGRect

    var body: some View {
        Rounded(corner).strokeBorder(Theme.accent, lineWidth: 2)
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
            .transaction { $0.animation = nil }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .zIndex(5)
    }
}

/// What a pinned site has waiting.
struct UnreadBadge: View {
    let unread: Unread

    var body: some View {
        Group {
            if unread.label.isEmpty {
                Circle().fill(Theme.accent).frame(width: 7, height: 7).padding(2)
            } else {
                WordBadge(text: unread.label)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A number or two short words in the corner of a tile.
struct WordBadge: View {
    let text: String

    var body: some View {
        Text(text).words(9.5, .bold).monospacedDigit().foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 4).frame(minWidth: 15, minHeight: 15)
            .background(Capsule().fill(Theme.accent))
            .fixedSize()
            .accessibilityHidden(true)
    }
}

// MARK: - Menus

/// For the tab under the pointer, or for all selected ones when it is one of them.
struct TabMenu: View {
    let shell: ShellModel
    let id: TabID

    var body: some View {
        let store = shell.store
        let ids = store.targets(for: id)
        let isOne = ids.count == 1
        let tabs = ids.compactMap { store.tabs[$0] }
        let hasPages = tabs.contains { $0.url != nil }
        if isOne, let page = store.models[id]?.page {
            Button(say("Reload")) { page.engine.reload() }
            Button(say("Copy Address")) { shell.copyAddress(of: id) }
            Button(store.isMuted(id) ? say("Turn On Sound") : say("Mute Tab")) { store.setMuted(!store.isMuted(id), id) }
            Divider()
        }
        if hasPages {
            let isPinned = tabs.allSatisfy(\.isPinned)
            Button(isPinned ? say("Unpin") : isOne ? say("Pin Tab") : say("Pin \(ids.count) Tabs")) {
                store.setPinned(!isPinned, ids, from: .pointer)
            }
            if isPinned {
                if isOne, shell.pinThatLeft(id) != nil {
                    Button(say("Back to Pinned Page")) { shell.goBackToPin(id) }
                    Button(say("Use This Page for the Pin")) { shell.pinThisPage(id) }
                }
                Button(isOne ? say("Remove Pinned Tab") : say("Remove \(ids.count) Pinned Tabs")) {
                    shell.removePins(ids, from: .pointer)
                }
            }
            Divider()
            Button(isOne ? say("New Group with Tab") : say("New Group with \(ids.count) Tabs")) {
                shell.group(ids, from: .pointer)
            }
            let groups = store.tabs.groups.filter { group in !tabs.allSatisfy { $0.groupID == group.id } }
            if !groups.isEmpty {
                Menu(say("Move to Group")) {
                    ForEach(groups) { group in Button(group.displayName) { store.arrange { $0.add(ids, to: group.id) } } }
                }
            }
            if tabs.contains(where: { $0.groupID != nil }) {
                Button(say("Remove from Group")) { store.arrange { $0.removeFromGroup(ids) } }
            }
            Divider()
        }
        if store.tabs.split(of: id) != nil {
            Button(say("Take Out of Split View")) { shell.takeOut(id, from: .pointer) }
            Button(say("Separate Pages")) { store.arrange { $0.separate(id) } }
            Divider()
        } else if let pages = pagesForSplit(ids) {
            Button(isOne ? say("Open Side by Side") : say("Open \(ids.count) Side by Side")) {
                shell.openSideBySide(pages, from: .pointer)
            }
            Divider()
        }
        if shell.ai.isOn(.chat), hasPages {
            Button(isOne ? say("Ask AI About This Tab") : say("Ask AI About \(ids.count) Tabs")) { shell.askAbout(ids) }
            Divider()
        }
        if let center = shell.windows, hasPages {
            let others = center.windows(beside: shell).filter { center.canMove(ids, from: shell, to: $0) }
            if center.canMove(ids, from: shell) {
                Button(isOne ? say("Move to New Window") : say("Move \(ids.count) Tabs to New Window")) {
                    center.move(ids, from: shell)
                }
            }
            if !others.isEmpty {
                Menu(say("Move to Window")) {
                    ForEach(others, id: \.window.windowNumber) { open in
                        let store = open.shell.store
                        Button(store.tabs.activeID.flatMap { store.tabs[$0]?.displayTitle } ?? say("New Tab")) {
                            center.move(ids, from: shell, to: open)
                        }
                    }
                }
            }
            Divider()
        }
        if hasPages, shell.windows?.hasSeveralProfiles == true, !shell.space.isPrivate {
            ProfileMenu(shell: shell, urls: ids.compactMap { store.tabs[$0]?.url })
            Divider()
        }
        if hasPages {
            Button(isOne ? say("Bookmark Page") : say("Bookmark \(ids.count) Pages")) { shell.bookmark(ids) }
            if ids.contains(where: shell.canSleep) {
                Button(isOne ? say("Sleep Tab") : say("Sleep \(ids.count) Tabs")) { shell.sleep(ids) }
            }
            Divider()
        }
        // Of a closed pinned tab nothing is left to close.
        if tabs.contains(where: { !$0.isClosed }) {
            Button(isOne ? say("Close Tab") : say("Close \(ids.count) Tabs")) { shell.closeTabs(ids, from: .pointer) }
        }
        if isOne, id == store.tabs.activeID { Button(say("Close Other Tabs")) { shell.perform(.closeOtherTabs, from: .pointer) } }
    }

    /// Several selected tabs, or this one beside the page in view.
    private func pagesForSplit(_ ids: [TabID]) -> [TabID]? {
        if ids.count > 1 { return ids.count <= SplitLayout.limit ? ids : nil }
        let pages =
            id == shell.store.tabs.activeID
            ? shell.pagesForSplit : shell.view == .page ? [shell.store.tabs.activeID, id].compactMap { $0 } : []
        return pages.count > 1 ? pages : nil
    }
}

struct GroupMenu: View {
    let shell: ShellModel
    let id: TabGroup.ID

    var body: some View {
        if let group = shell.store.tabs[group: id] {
            Button(say("Rename")) { shell.store.renamedGroup = id }
            Picker(
                say("Color"),
                selection: Binding(get: { group.color }, set: { color in shell.store.arrange { $0.setColor(color, id) } })
            ) {
                ForEach(TabGroup.Color.allCases) { Text($0.title).tag($0) }
            }
            if let chats = shell.chats, let tab = shell.store.tabs.tabs(in: id).first(where: { chats.marks[$0] != nil }),
                let chat = chats.owners[tab]
            {
                Button(say("Watch AI")) { chats.watch(chat) }
            }
            Button(group.isFolded ? say("Open Group") : say("Fold Group")) { shell.toggleFold(id, from: .pointer) }
            Divider()
            if shell.ai.isOn(.chat) {
                Button(say("Ask AI About This Group")) { shell.askAbout(shell.store.tabs.tabs(in: id)) }
                Divider()
            }
            Button(say("Ungroup")) { shell.store.arrange { $0.ungroup(id) } }
            Button(say("Close Group")) { shell.closeGroup(id, from: .pointer) }
        }
    }
}

extension EnvironmentValues {
    /// Of a tab and of what lies behind it.
    @Entry var tabCorner: CGFloat = Theme.tabRadius
}
