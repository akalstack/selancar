import SelancarCore
import SwiftUI

/// What the AI panel shows.
enum PanelContent: Equatable {
    /// The chat of the page in view.
    case page
    /// Every task and past chat.
    case list
    /// One task, beside a page that has nothing to do with it, or beside the page AI works on.
    case task(ChatID)
}

/// What is typed into the search of the list, and the row the arrow keys are on.
@Observable
final class TaskSearch {
    var query = ""
    var selection: ChatID?
}

/// The pages of the person are on the left, AI is on the right. One panel shows the chat of the page, the list of all
/// tasks, or one of them. The page beside it only changes when the person asks for that.
extension ShellModel {
    /// On a new tab and in a full chat only the list opens there: the chat is the main thing already.
    var isListOpen: Bool { chats != nil && panel == .list }
    var isAssistantOpen: Bool { chats != nil && view == .page && (panel != .page || tab?.isPanelOpen == true) }
    var hasPanel: Bool { isAssistantOpen || isListOpen }

    /// The page in view is one AI opened, not one of the person's.
    var isShowingTask: Bool { store.tabs.active?.task != nil }

    /// The chat that is read and answered now, in full or in the panel.
    var chatID: ChatID? {
        guard view == .page else { return store.activeID.flatMap { chats?.owners[$0] } }
        return switch panel {
        case .page: store.activeID.flatMap { chats?.owners[$0] }
        case .list: nil
        case .task(let id): id
        }
    }
    var chat: ChatModel? { chatID.flatMap { chats?.models[$0] } }

    /// The chat the surface shows. While the list lies over it, it stays as it was.
    var shownChat: ChatModel? {
        guard view == .page, panel == .list, case .task(let id) = beneathList else {
            return view == .page && panel != .list ? chat : chats?.model(of: store.activeID)
        }
        return chats?.models[id]
    }

    /// What is typed now, and what goes with it.
    var input: InputModel? {
        guard view == .page, chats != nil else { return tab?.input }
        return switch panel {
        case .page: tab?.input
        case .list: listInput
        case .task(let id): input(of: id)
        }
    }

    func input(of task: ChatID) -> InputModel {
        if let input = taskInputs[task] { return input }
        // A task is about its own pages. The page beside it goes along only when the person says so.
        let input = InputModel(includesPage: false)
        taskInputs[task] = input
        return input
    }

    /// What the AI button says.
    var sign: AssistantSign { chats.map { AssistantSign($0.tasks) } ?? .rest }

    // MARK: Opening and closing

    /// The chat of the page in view, or the list when another task needs an answer.
    func openPanel(from origin: ActionOrigin) {
        guard let chats else { return }
        let mine = store.activeID.flatMap { chats.owners[$0] }
        if chats.tasks.contains(where: { $0.state == .needsAnswer && $0.id != mine }) { return openList(from: origin) }
        showPagePanel(from: origin)
    }

    /// The chat of the page itself. Beside a page of AI that is its task.
    func showPagePanel(from origin: ActionOrigin) {
        guard chats != nil, view == .page, let tab else { return }
        if isShowingTask {
            if panel == .list { settlePanel(arrives: true) } else { return }
        } else {
            guard panel != .page || !tab.isPanelOpen else { return }
            panel = .page
            tab.isPanelOpen = true
        }
        arrangePanel(from: origin)
    }

    /// Beside a page of AI this leads back to the person's own page.
    func closePanel(from origin: ActionOrigin) {
        guard hasPanel else { return }
        if isListOpen, view != .page {
            panel = .page
            stage?.arrange(motion.layerSpring(.slide, from: origin))
            return focusForView()
        }
        if isShowingTask { return showOwnPage(keepsPanel: false, from: origin) }
        panel = .page
        tab?.isPanelOpen = false
        stage?.arrange(motion.layerSpring(.slide, from: origin))
        stage?.focusPage()
    }

    /// From AI's page back to the one the person came from. The task stays beside it, with its live picture.
    func showOwnPage(keepsPanel: Bool = true, from origin: ActionOrigin) {
        guard isShowingTask, let own = store.tabs.lastOwn else { return }
        if !keepsPanel {
            panel = .page
            store.models[own]?.isPanelOpen = false
        }
        arrival = motion.layerSpring(.page, from: origin)
        store.select(own, from: origin)
        arrival = nil
    }

    private func arrangePanel(from origin: ActionOrigin) {
        chats?.viewChanged(in: self)
        stage?.arrange(motion.layerSpring(.slide, from: origin))
        stage?.focusInput(selectingAll: false)
    }

    // MARK: The list

    func toggleList(from origin: ActionOrigin) { isListOpen ? closeList(from: origin) : openList(from: origin) }

    func openList(from origin: ActionOrigin) {
        guard chats != nil, !isListOpen else { return }
        picker.close()
        beneathList = panel
        taskSearch.query = ""
        taskSearch.selection = nil
        panel = .list
        stage?.arrange(motion.layerSpring(.slide, from: origin))
        stage?.focusTasks()
    }

    /// Back to what it lay over.
    func closeList(from origin: ActionOrigin) {
        guard isListOpen else { return }
        panel = beneathList
        settlePanel()
        stage?.arrange(motion.layerSpring(.slide, from: origin))
        if hasPanel { stage?.focusInput(selectingAll: false) } else { focusForView() }
    }

    // MARK: A task

    /// Its chat comes into the panel. The page beside it stays.
    func openTask(_ id: ChatID, from origin: ActionOrigin) {
        guard let chats, chats.models[id] != nil, view == .page else { return }
        if chatID == id, isAssistantOpen { return stage?.focusInput(selectingAll: false) ?? () }
        picker.close()
        panel = .task(id)
        settlePanel()
        if panel == .page { tab?.isPanelOpen = true }
        chats.core?.open(id)
        if let input { chats.returnUnsent(of: id, to: input) }
        arrangePanel(from: origin)
    }

    /// One of the pages of a task takes the place of the person's own, with its chat beside it.
    func showPage(ofTask tab: TabID, from origin: ActionOrigin) {
        guard let shell = profile.shell(of: tab) else { return }
        shell.arrival = shell.motion.layerSpring(.page, from: origin)
        shell.store.select(tab, from: origin)
        shell.arrival = nil
        if shell !== self { (shell.stage as? NSView)?.window?.makeKeyAndOrderFront(nil) }
    }

    /// In a tab of its own, as wide as the window.
    func openInFull(from origin: ActionOrigin) {
        guard let id = chatID, view == .page else { return }
        panel = .page
        store.openNewTab(from: origin)
        openChat(id, from: origin)
    }

    var canShowFullChat: Bool { chat != nil && view == .page && (panel != .page || isShowingTask || !isInSplit) }

    /// From the list a new task begins, which has no tab of the person.
    func askTask(_ question: Question) {
        guard let chats else { return }
        let known: ChatID? = if case .task(let id) = panel { id } else { nil }
        let id = chats.ask(question, of: known, from: self)
        guard panel != .task(id) else { return }
        panel = .task(id)
        arrangePanel(from: .pointer)
    }

    /// The panel goes along with the page: beside a page of AI is its task, and beside the page of a chat is that chat.
    /// - Parameter arrives: The page just came into view.
    func settlePanel(arrives: Bool = false) {
        guard let chats, let id = store.activeID else { return }
        let owner = chats.owners[id]
        if isShowingTask {
            if let owner, arrives || panel != .list { panel = .task(owner) }
        } else if case .task(let task) = panel, owner == task, view == .page {
            // One chat has one input. What was typed goes along.
            if let old = taskInputs.removeValue(forKey: task), let tab, tab.input.text.isEmpty, tab.input.drafts.isEmpty {
                tab.input.text = old.text
                tab.input.drafts = old.drafts
                tab.input.sharedTabs = old.sharedTabs
            }
            panel = .page
            tab?.isPanelOpen = true
        }
    }

    /// The chat was deleted.
    func chatIsGone(_ id: ChatID) {
        taskInputs[id] = nil
        forgetReading(of: id)
        if beneathList == .task(id) { beneathList = .page }
        guard panel == .task(id) else { return }
        beneathList = .page
        panel = .list
        stage?.arrange(motion.layerSpring(.slide))
    }

    /// AI chat was turned off.
    func forgetPanel() {
        panel = .page
        beneathList = .page
        taskInputs = [:]
        forgetReading(of: nil)
        listInput.clear()
        taskSearch.query = ""
    }

    // MARK: What the list does

    /// The button at the top right.
    func pressAssistantButton() {
        if hasPanel { return closePanel(from: .pointer) }
        if view == .page { openPanel(from: .pointer) } else { openList(from: .pointer) }
    }

    /// A running task a step up or down among its own kind.
    func moveTask(_ id: ChatID, by step: Int) {
        guard let chats, let order = TaskBoard(chats.tasks, order: chats.taskOrder).order(moving: id, by: step) else { return }
        withAnimation(motion.move(.neighbors)) { chats.taskOrder = order }
        announce(step < 0 ? "Moved up" : "Moved down")
    }

    /// A page the task has already needs no giving.
    func canGive(_ tabs: [TabID], to task: ChatID) -> Bool {
        accepts(.tabs(tabs)) != nil && !tabs.allSatisfy { chats?.owners[$0] == task && store.tabs[$0]?.task != nil }
    }

    /// Its chat opens with the tabs in the input. They are read once the question is sent.
    func give(_ tabs: [TabID], to task: ChatID) {
        guard canGive(tabs, to: task) else { return }
        openChat(task, from: .pointer)
        if let id = store.activeID, view == .page, tabs.contains(id) { input?.includesPage = true }
        add(.tabs(tabs))
    }

    // MARK: The live picture

    /// The page AI works on in the task in the panel, while it is not in view anyway.
    var pictured: TabID? {
        guard let chats, hasPanel, let id = isListOpen ? hoveredTask : chatID,
            let tab = chats.places[id], chats.models[id]?.isRunning == true, tab != store.activeID || view != .page,
            store.tabs.split(of: store.activeID)?.panes.contains(tab) != true,
            let page = profile.model(tab)?.page, page.failure == nil
        else { return nil }
        return tab
    }

    // MARK: Its width

    func resizePanel(to width: CGFloat) {
        look.setPanelWidth(width, saves: false)
        stage?.followHand()
    }

    /// Without a mouse: a step at a time.
    func stepPanel(by distance: CGFloat) {
        let range = ShellLayout.assistantWidths
        finishPanel(at: min(max(look.panelWidth + distance, range.lowerBound), range.upperBound))
        announce("AI panel \(Int(look.panelWidth)) points wide")
    }

    func finishPanel(at width: CGFloat? = nil) {
        look.setPanelWidth(width ?? look.panelWidth)
        if width == nil { stage?.finishResizing() } else { stage?.arrange(motion.layerSpring(.slide)) }
    }
}
