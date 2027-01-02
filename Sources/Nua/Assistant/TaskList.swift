import AppKit
import NuaCore
import SwiftUI

/// The list of all tasks and past chats, in the place of the panel. Like the chat it is one surface, so it moves the same
/// way, and between the two only their words change.
final class TaskListSurface: SurfaceView {
    let shell: ShellModel
    private let content: HostView<AnyView>
    let rows = TaskRows()

    init(shell: ShellModel, chats: ChatController) {
        self.shell = shell
        content = .of(TaskList(shell: shell, chats: chats, rows: rows), shell.motion, shell.space.look)
        super.init(
            fill: Theme.surface, border: Theme.sheetEdge, radius: Theme.sheetRadius, clips: true, ground: .pageLayer)
        addSubview(content)
        isHidden = true
        setAccessibilityIdentifier(AIMark.prefix + "tasks")
        setAccessibilityElement(true)
        setAccessibilityEnabled(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(say("All tasks"))
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func accessibilityChildren() -> [Any]? { NSAccessibility.unignoredChildren(from: [content]) }

    /// - Parameter trades: The chat was in this place before, or is there next.
    func arrange(_ layout: ShellLayout, from old: ShellLayout, trades: Bool, with spring: LayerSpring?, motion: MotionSettings) {
        let slides = motion.effects != .reduced, isShown = layout.isListOpen
        // Not in the view: that would build the whole list when the panel only moves.
        if !isShown, !shell.taskSearch.chosen.isEmpty { shell.taskSearch.chosen = .init() }
        if trades {
            // The same surface to the eye. It is there at once, and what is on it comes in from the side it belongs to.
            move(to: layout.list(), with: nil)
            keepGround(with: nil)
            alphaValue = 1
            isHidden = !isShown
            if isShown, let spring {
                content.fadeIn(over: MotionToken.fade)
                if slides { content.come(from: -24, with: spring) }
            }
        } else {
            if isShown { isHidden = false }
            move(to: layout.list(slidesOut: slides), with: spring)
            keepGround(with: spring)
            fade(to: slides || isShown ? 1 : 0, over: spring == nil ? nil : MotionToken.fade)
        }
        content.move(to: CGRect(origin: .zero, size: layout.list().size), with: nil)
    }

    /// The row under a point of the window, for what is held over it.
    func task(at point: CGPoint) -> ChatID? {
        guard !isHidden, frame.contains(point) else { return nil }
        let inside = CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)
        return rows.frames.first { $0.value.contains(inside) }?.key
    }

    func focus() {
        func find(_ view: NSView) -> NSTextField? { (view as? NSTextField) ?? view.subviews.lazy.compactMap(find).first }
        layoutSubtreeIfNeeded()
        if let field = find(content) { window?.makeFirstResponder(field) }
    }
}

/// Where the rows are, for what is held over them and for the live picture beside them.
@Observable
final class TaskRows {
    @ObservationIgnored var frames: [ChatID: CGRect] = [:]
    /// A tab is held over it.
    var aimedAt: ChatID?
    /// The pointer rests on it.
    var hovered: ChatID?
    /// Escape ended the drag that began here. What the hand still does means nothing.
    @ObservationIgnored var cancelled: CGPoint?
}

struct TaskList: View {
    let shell: ShellModel
    let chats: ChatController
    let rows: TaskRows
    @Environment(MotionSettings.self) private var motion
    @State private var held: Held?

    private struct Held {
        var id: ChatID
        /// From where the row lies now.
        var offset: CGFloat
        /// How far it was moved in the list already.
        var moved: CGFloat = 0
        var before: [ChatID]
    }

    private var board: TaskBoard { shell.taskBoard }

    var body: some View {
        let _ = WorkCount.built("TaskList")
        let board = board, search = shell.taskSearch
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Corner.gap) {
                PanelSwitcher(shell: shell).padding(.leading, Corner.gap - 16).padding(.trailing, Corner.gap)
                Text(say("All tasks")).words(13, .semibold).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if !search.isOpen, !board.items.isEmpty {
                    IconButton(symbol: "magnifyingglass", label: say("Search tasks")) { shell.searchTasks() }
                }
            }
            // The AI button of the toolbar lies in the corner.
            .padding(.leading, 16).padding(.trailing, ShellLayout.button + Corner.gap * 2).frame(height: ShellLayout.chatHeader)
            if search.isOpen { TaskField(shell: shell, chats: chats).padding(.horizontal, 10).padding(.bottom, 8) }
            if board.items.isEmpty {
                Text(search.sought.isEmpty ? say("Chats and tasks you start will be here") : say("Nothing found"))
                    .words(13).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16).padding(.top, 8)
                Spacer(minLength: 0)
            } else {
                list(board, search)
            }
            if shell.view == .page {
                AIItem(.suggestions, "suggestions", shell.ai) { AskRow(shell: shell, chats: chats) }
                // The input stands here.
                Color.clear.frame(height: shell.inputHeight + 20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .coordinateSpace(.named("tasks"))
        .onChange(of: board.items.map(\.id)) { shell.keepChosenTasks() }
        .confirmationDialog(
            say(search.asked.count, "Delete this chat?", "Delete \(search.asked.count) chats?"),
            isPresented: Binding(get: { !search.asked.isEmpty }, set: { if !$0 { search.asked = [] } }),
            presenting: search.asked.isEmpty ? nil : search.asked
        ) { ids in
            Button(say(ids.count, "Delete Chat", "Delete \(ids.count) Chats"), role: .destructive) { shell.deleteTasks(ids) }
        } message: { ids in
            let running = ids.count { id in chats.tasks.contains { $0.id == id && $0.state.isRunning } }
            Text(
                ids.count == 1
                    ? say("AI still works on it and stops then.")
                    : say(
                        running, "AI still works on 1 of them and stops then.",
                        "AI still works on \(running) of them and stops then."))
        }
    }

    private func list(_ board: TaskBoard, _ search: TaskSearch) -> some View {
        ScrollViewReader { scroll in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 1) {
                    // One flat list. In a list for each part a row that went to another part kept what it said before.
                    ForEach(board.lines) { line in
                        switch line {
                        case .heading(let section):
                            Text(section.title).words(12, .semibold).foregroundStyle(Theme.quiet)
                                .accessibilityAddTraits(.isHeader)
                                .padding(.horizontal, 10).padding(.top, 8).frame(height: 32, alignment: .bottomLeading)
                                .padding(.bottom, 3)
                        case .task(let item): row(item, in: board)
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 10)
                // While somebody types, what is found is there at once, as in every other list.
                .animation(search.sought.isEmpty ? motion.move(.entry) : nil, value: board.lines.map(\.id))
            }
            .onChange(of: search.selection) {
                if search.byKeys, let id = search.selection { scroll.scrollTo(TaskBoard.Line.ID.task(id)) }
                search.byKeys = false
            }
            .onChange(of: search.chosen.cursor) {
                if let id = search.chosen.cursor, shell.stage?.isPanelFocused == true {
                    scroll.scrollTo(TaskBoard.Line.ID.task(id))
                }
            }
        }
    }

    private func row(_ item: TaskItem, in board: TaskBoard) -> some View {
        TaskRow(
            item: item, model: chats.models[item.id], isSelected: shell.taskSearch.selection == item.id,
            isChosen: shell.taskSearch.chosen.ids.contains(item.id), isAimedAt: rows.aimedAt == item.id,
            moves: shell.moves(item.id, at: .list)
        ) {
            let event = NSApp.currentEvent
            shell.pressTask(item.id, event?.type == .leftMouseUp ? event?.modifierFlags ?? [] : [])
        }
        .pointed { isOver in
            if isOver { rows.hovered = item.id } else if rows.hovered == item.id { rows.hovered = nil }
            // A pointer that only passes by shows nothing.
            Task {
                try? await Task.sleep(for: .milliseconds(rows.hovered == nil ? 80 : 260))
                if shell.hoveredTask != rows.hovered { shell.hoveredTask = rows.hovered }
            }
        }
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .named("tasks"))
        } action: {
            rows.frames[item.id] = $0
        }
        .onDisappear { rows.frames[item.id] = nil }
        .offset(y: held?.id == item.id ? held!.offset : 0)
        .zIndex(held?.id == item.id ? 1 : 0)
        .gesture(drag(item), including: item.state.isRunning ? .all : .subviews)
        .contextMenu { menu(item, board) }
        .accessibilityActions {
            menu(item, board)
            Button(shell.taskSearch.chosen.ids.contains(item.id) ? say("Remove from selection") : say("Add to selection")) {
                shell.pressTask(item.id, .command)
            }
        }
    }

    @ViewBuilder private func menu(_ item: TaskItem, _ board: TaskBoard) -> some View {
        let chosen = shell.chosenTasks
        if chosen.count > 1, chosen.contains(where: { $0.id == item.id }) {
            menu(ofAll: chosen)
        } else {
            menu(ofOne: item, board)
        }
    }

    /// Only what makes sense for all of them together.
    @ViewBuilder private func menu(ofAll items: [TaskItem]) -> some View {
        let running = items.filter(\.state.isRunning)
        let opened = chats.core == nil ? [] : items.compactMap { chats.models[$0.id] }.flatMap(chats.closableTabs(of:))
        if !running.isEmpty {
            Button(say(running.count, "Stop 1 Task", "Stop \(running.count) Tasks")) { running.forEach { chats.stop($0.id) } }
        }
        if !opened.isEmpty {
            Button(say(opened.count, "Close the tab AI opened", "Close \(opened.count) tabs AI opened")) {
                shell.closeOpenedTabs(opened, from: .pointer)
            }
        }
        Divider()
        Button(
            running.isEmpty ? say("Delete \(items.count) Chats") : say("Delete \(items.count) Chats…"), role: .destructive
        ) { shell.askToDelete(items) }
    }

    @ViewBuilder private func menu(ofOne item: TaskItem, _ board: TaskBoard) -> some View {
        Button(say("Open")) { shell.openChat(item.id, from: .pointer) }
        if shell.view == .page { Button(say("Open in Full")) { shell.openInFull(item.id, from: .pointer) } }
        if item.state.isRunning {
            Button(say("Stop")) { chats.stop(item.id) }
            if board.order(moving: item.id, by: -1) != nil { Button(say("Move Up")) { shell.moveTask(item.id, by: -1) } }
            if board.order(moving: item.id, by: 1) != nil { Button(say("Move Down")) { shell.moveTask(item.id, by: 1) } }
        }
        if let id = shell.store.activeID, shell.isPage(id), shell.canGive([id], to: item.id) {
            Button(say("Add Page in View")) { shell.give([id], to: item.id) }
        }
        Divider()
        // It comes back with Undo. Only work that would end is asked about.
        Button(item.state.isRunning ? say("Delete Chat…") : say("Delete Chat"), role: .destructive) {
            shell.askToDelete([item])
        }
    }

    /// Running tasks change their order under the hand. Escape puts them back.
    private func drag(_ item: TaskItem) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named("tasks"))
            .onChanged { value in
                if held == nil {
                    guard rows.cancelled != value.startLocation else { return }
                    held = Held(id: item.id, offset: 0, before: chats.taskOrder)
                    shell.cancelHold = {
                        rows.cancelled = value.startLocation
                        withAnimation(motion.move(.drop)) {
                            if let held { chats.taskOrder = held.before }
                            held = nil
                        }
                        shell.cancelHold = nil
                    }
                }
                guard var now = held, now.id == item.id else { return }
                let board = board, step = TaskRow.height + 1
                now.offset = value.translation.height - now.moved
                if abs(now.offset) > step * 0.6, let next = board.order(moving: item.id, by: now.offset > 0 ? 1 : -1) {
                    now.moved += now.offset > 0 ? step : -step
                    now.offset = value.translation.height - now.moved
                    withAnimation(motion.move(.neighbors)) { chats.taskOrder = next }
                }
                held = now
            }
            .onEnded { _ in
                shell.cancelHold = nil
                withAnimation(motion.move(.drop)) { held = nil }
            }
    }
}

/// The search of the list. A letter builds only this, and the rows come after it.
private struct TaskField: View {
    let shell: ShellModel
    let chats: ChatController
    @FocusState private var isSearching: Bool

    private var board: TaskBoard { shell.taskBoard }

    /// A key before the rows are there means the rows of the newest text.
    private func catchUp() {
        let search = shell.taskSearch
        guard search.sought != search.query else { return }
        search.followNow()
        search.chosenFor = search.sought
        search.byKeys = true
        search.selection = board.items.first?.id
    }

    var body: some View {
        let search = shell.taskSearch
        HStack(spacing: 7) {
            Sign("magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.symbol)
                .accessibilityHidden(true)
            PromptField(say("Search tasks"), text: Bindable(search).query, prompt: say("Search tasks"))
                .textFieldStyle(.plain).words(13).foregroundStyle(Theme.ink)
                .autocorrectionDisabled()
                .focused($isSearching).onAppear { isSearching = true }
                .onChange(of: search.sought) {
                    defer { search.chosenFor = nil }
                    guard search.chosenFor != search.sought else { return }
                    search.byKeys = true
                    search.selection =
                        search.sought.isEmpty ? shell.view == .chat ? shell.chatID : nil : board.items.first?.id
                }
                .onSubmit {
                    catchUp()
                    if let id = search.selection { shell.openChat(id, from: .keyboard) }
                }
                .onKeyPress(keys: [.downArrow, .upArrow]) { press in
                    catchUp()
                    let step = press.key == .downArrow ? 1 : -1
                    if press.modifiers.contains(.shift) {
                        shell.extendTasks(by: step)
                    } else if press.modifiers.contains(.option), let id = search.selection {
                        shell.moveTask(id, by: step)
                    } else {
                        select(step)
                    }
                    return .handled
                }
                .onExitCommand {
                    if search.query.isEmpty { shell.endTaskSearch() } else { search.query = "" }
                }
        }
        .padding(.horizontal, 10).frame(height: 30)
        .background(Rounded(Theme.buttonRadius).fill(Theme.field))
        .overlay {
            if DisplayNeeds.shared.increasesContrast {
                Rounded(Theme.buttonRadius).strokeBorder(Theme.strongEdge)
            }
        }
    }

    private func select(_ step: Int) {
        let board = board, ids = board.items.map(\.id), search = shell.taskSearch
        guard !ids.isEmpty else { return }
        let now = search.selection.flatMap(ids.firstIndex)
        search.byKeys = true
        search.selection = ids[now.map { min(max($0 + step, 0), ids.count - 1) } ?? (step > 0 ? 0 : ids.count - 1)]
        guard let id = search.selection, let item = board.items.first(where: { $0.id == id }) else { return }
        shell.announce("\(item.title), \(item.state.words)")
        shell.browse(to: id)
    }
}

extension TaskBoard.Section {
    fileprivate var title: String {
        switch self {
        case .needsAnswer: say("Needs you")
        case .working: say("Working")
        case .past: say("Earlier")
        }
    }
}

extension TaskItem.State {
    var words: String {
        switch self {
        case .needsAnswer: say("needs your answer")
        case .working: "working"
        case .paused: "paused"
        case .news: say("done, not opened yet")
        case .past: "done"
        }
    }
}

private struct TaskRow: View {
    static let height: CGFloat = 46
    let item: TaskItem
    let model: ChatModel?
    let isSelected: Bool
    /// One of several, for something that is done with all of them.
    let isChosen: Bool
    let isAimedAt: Bool
    /// The arc around its symbol turns.
    let moves: Bool
    let action: () -> Void
    @State private var isHovering = false

    private var height: CGFloat { item.state.isRunning ? Self.height : 34 }

    var body: some View {
        let shape = Rounded(Theme.buttonRadius)
        Button(action: action) {
            HStack(spacing: 10) {
                mark.frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).words(13).foregroundStyle(Theme.ink).fadesOut()
                    if item.state.isRunning {
                        Text(step).words(12).foregroundStyle(Theme.quiet).lineLimit(1)
                    }
                }
                if !item.state.isRunning {
                    Text(age).words(12).monospacedDigit().foregroundStyle(Theme.quiet).fixedSize()
                }
            }
            .padding(.horizontal, 10).frame(height: height)
            .background(
                shape.fill(
                    isAimedAt
                        ? Theme.accent.opacity(0.14) : isSelected || isChosen ? Theme.selected : isHovering ? Theme.hover : .clear
                )
            )
            .overlay {
                if isAimedAt {
                    shape.strokeBorder(Theme.accent.opacity(0.5))
                } else if isChosen {
                    shape.strokeBorder(Theme.accent.opacity(Theme.presence(Palette.selectedLine)))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 1))
        .pointed { isHovering = $0 }
        .accessibilityLabel(item.title)
        .accessibilityValue(item.state.isRunning ? "\(item.state.words). \(step)" : "\(item.state.words), \(age)")
        .accessibilityAddTraits(isSelected || isChosen ? .isSelected : [])
    }

    @ViewBuilder private var mark: some View {
        switch item.state {
        case .needsAnswer: AgentMarkView(mark: .needsAnswer, size: 11)
        case .working: ChatSymbol(isWorking: true, moves: moves)
        case .paused: ChatSymbol(isWorking: true)
        case .news: Circle().fill(Theme.accent).frame(width: 7, height: 7)
        case .past: ChatSymbol(isWorking: false)
        }
    }

    private var step: String {
        switch item.state {
        case .needsAnswer: say("Waits for your answer")
        case .paused: say("Paused. You’re in control")
        default: model?.status ?? say("Working in the background")
        }
    }

    private var age: String {
        let seconds = Date.now.timeIntervalSince(item.updatedAt)
        return switch seconds {
        case ..<60: say("now")
        case ..<3600: say("\(Int(seconds / 60)) min")
        case ..<86400: say("\(Int(seconds / 3600)) h")
        case ..<(86400 * 7): say("\(Int(seconds / 86400)) d")
        default: item.updatedAt.formatted(.dateTime.day().month(.abbreviated).locale(Language.current.locale))
        }
    }
}
