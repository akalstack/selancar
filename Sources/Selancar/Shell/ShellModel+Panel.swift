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
    /// The field is there only while somebody searches.
    var isOpen = false
    var query = "" {
        didSet {
            following?.cancel()
            guard !query.isEmpty else { return followNow() }
            following = Task { [weak self] in
                await Frame.isOnScreen()
                if !Task.isCancelled { self?.followNow() }
            }
        }
    }
    /// What the rows are for. The letter is on the screen before they change.
    private(set) var sought = ""
    @ObservationIgnored private var following: Task<Void, Never>?
    /// A row was chosen for this text already, by a key that did not wait for the rows.
    @ObservationIgnored var chosenFor: String?
    /// A key that is about the rows needs those of the newest text.
    func followNow() { if sought != query { sought = query } }
    var selection: ChatID?
    /// The keys are in the list, also while the chats beside it change.
    @ObservationIgnored var isBrowsing = false
    /// The arrow keys chose the row, so it has to be in view. A click never moves the list.
    @ObservationIgnored var byKeys = false
}

/// The pages of the person are on the left, AI is on the right. One panel shows the chat of the page, the list of all
/// tasks, or one of them. The page beside it only changes when the person asks for that.
extension ShellModel {
    /// The list is also where a page without a chat begins. On a new tab and in a full chat only the list opens there: the
    /// chat is the main thing already.
    var isListOpen: Bool {
        chats != nil && !isExtensionOpen && (panel == .list || isAssistantOpen && panel == .page && !hasOwnChat)
    }
    private var hasOwnChat: Bool { store.activeID.flatMap { chats?.owners[$0] } != nil }
    var isAssistantOpen: Bool {
        chats != nil && !isExtensionOpen && view == .page && (panel != .page || tab?.isPanelOpen == true)
    }
    /// Of AI. An extension can be in the same place, see `isExtensionOpen`.
    var hasPanel: Bool { isAssistantOpen || isListOpen }

    /// Settings, extensions and the engine's own pages have nothing for AI.
    var pageIsForAI: Bool { view == .page && BrowserHands.isForAI(store.tabs.active?.url) }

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
        // What is typed for a page stays with it. A page that has a chat already has another input for that one.
        case .list: hasOwnChat || isShowingTask ? listInput : tab?.input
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

    /// The chat of the page in view. Without one, or when another task needs an answer, the list.
    func openPanel(from origin: ActionOrigin) {
        guard let chats else { return }
        // Back to what it showed before an extension came.
        if isExtensionOpen, let before = beneathExtension, before != .page {
            bringAIForward()
            panel = before
            return arrangePanel(from: origin)
        }
        let mine = store.activeID.flatMap { chats.owners[$0] }
        if chats.tasks.contains(where: { $0.state == .needsAnswer && $0.id != mine }) { return openList(from: origin) }
        showPagePanel(from: origin)
    }

    /// The chat of the page itself. Beside a page of AI that is its task.
    func showPagePanel(from origin: ActionOrigin) {
        guard chats != nil, view == .page, let tab else { return }
        let came = bringAIForward()
        if isShowingTask {
            guard came || panel == .list || !isAssistantOpen else { return }
            settlePanel(arrives: true)
            if panel == .page { tab.isPanelOpen = true }
        } else {
            guard came || panel != .page || !tab.isPanelOpen else { return }
            panel = .page
            tab.isPanelOpen = true
        }
        if isListOpen { readyList() }
        arrangePanel(from: origin)
    }

    /// Beside a page of AI this leads back to the person's own page. Without one only the panel goes, and the page stays.
    func closePanel(from origin: ActionOrigin) {
        guard hasPanel else { return }
        if isListOpen, view != .page {
            panel = .page
            stage?.arrange(motion.panelSpring(from: origin))
            return focusForView()
        }
        if ownPage != nil { return showOwnPage(keepsPanel: false, from: origin) }
        panel = .page
        tab?.isPanelOpen = false
        stage?.arrange(motion.panelSpring(from: origin))
        stage?.focusPage()
    }

    /// Where the way back from AI's page leads: to the person's tab that was in view last, when it shows a website. Nil when
    /// it is a chat, a new tab, or a page of Selancar.
    var ownPage: BrowserTab? {
        guard isShowingTask, let tab = store.tabs.lastOwn.flatMap({ store.tabs[$0] }), store.models[tab.id]?.place.view == .page,
            let scheme = tab.url?.scheme?.lowercased(), ["http", "https", "file"].contains(scheme)
        else { return nil }
        return tab
    }

    /// From AI's page back to the one the person came from. The task stays beside it, with its live picture.
    func showOwnPage(keepsPanel: Bool = true, from origin: ActionOrigin) {
        guard let own = ownPage?.id else { return }
        if !keepsPanel {
            panel = .page
            store.models[own]?.isPanelOpen = false
        }
        arrival = motion.layerSpring(.page, from: origin)
        store.select(own, from: origin)
        arrival = nil
    }

    func arrangePanel(from origin: ActionOrigin) {
        bringAIForward()
        chats?.viewChanged(in: self)
        stage?.arrange(motion.panelSpring(from: origin))
        stage?.focusInput(selectingAll: false)
    }

    // MARK: The list

    func toggleList(from origin: ActionOrigin) { isListOpen ? closeList(from: origin) : openList(from: origin) }

    func openList(from origin: ActionOrigin) {
        guard chats != nil else { return }
        let came = bringAIForward()
        guard !isListOpen else { return came ? arrangePanel(from: origin) : () }
        picker.close()
        beneathList = panel
        readyList()
        panel = .list
        listInput.includesPage = !isShowingTask
        stage?.arrange(motion.panelSpring(from: origin))
        if view == .page { stage?.focusInput(selectingAll: false) } else { searchTasks() }
    }

    private func readyList() {
        (taskSearch.query, taskSearch.isOpen) = ("", false)
        // The task that was open is marked, and the arrow keys begin there.
        taskSearch.selection = hasPanel || view == .chat ? chatID : nil
    }

    func searchTasks() {
        taskSearch.isOpen = true
        stage?.focusTasks()
    }

    func endTaskSearch() {
        guard view == .page else { return closeList(from: .keyboard) }
        readyList()
        stage?.focusInput(selectingAll: false)
    }

    /// Back to what it lay over.
    func closeList(from origin: ActionOrigin) {
        guard isListOpen else { return }
        if panel == .page { return closePanel(from: origin) }
        panel = beneathList
        // It may have been closed beside a page of AI, and stays so.
        if !isShowingTask || panel != .page { settlePanel() }
        stage?.arrange(motion.panelSpring(from: origin))
        if hasPanel { stage?.focusInput(selectingAll: false) } else { focusForView() }
    }

    /// Beside a full chat the list stays open while one chat after the other is chosen in it. Where it has no room it lies
    /// over the chat, and goes with the choice.
    var listStays: Bool {
        isListOpen && view != .page && !layout(in: CGSize(width: windowWidth, height: 0)).isPanelFloating
    }

    /// The row of the chat in view, whatever brought it there.
    func markOpenTask() {
        guard isListOpen, view != .page, taskSearch.selection != chatID else { return }
        taskSearch.byKeys = false
        taskSearch.selection = chatID
    }

    /// The arrow keys went to another row. Beside a full chat its chat is there at once, and the keys stay in the list.
    func browse(to id: ChatID) {
        guard view == .chat, listStays, id != chatID else { return }
        // Another window would come to the front, away from the list. Return still leads there.
        if fullTab(of: id) == nil, profile.visible.contains(where: { $0 !== self && $0.fullTab(of: id) != nil }) { return }
        taskSearch.isBrowsing = true
        openInFull(id, from: .keyboard)
        taskSearch.isBrowsing = false
    }

    // MARK: A task

    /// Its chat comes into the panel, always. The page of the person stays beside it, and so does a page of the task itself.
    /// A page of another task gives way.
    func openTask(_ id: ChatID, from origin: ActionOrigin) {
        guard let chats, chats.models[id] != nil, view == .page else { return }
        picker.close()
        let came = bringAIForward()
        if chatID == id, isAssistantOpen, !came { return stage?.focusInput(selectingAll: false) ?? () }
        if isShowingTask, store.activeID.flatMap({ chats.owners[$0] }) != id {
            let its = chats.page(ofTask: id).flatMap { store.tabs[$0] == nil ? nil : $0 }
            // Beside a chat or a new tab there is no room for another chat.
            let own = store.tabs.lastOwn.flatMap { store.models[$0]?.place.view == .page ? $0 : nil }
            guard let next = its ?? own else { return openInFull(id, from: origin) }
            panel = .task(id)
            arrival = motion.panelSpring(from: origin)
            store.select(next, from: origin)
            arrival = nil
        } else {
            panel = .task(id)
            settlePanel()
        }
        if panel == .page { tab?.isPanelOpen = true }
        chats.core?.open(id)
        if let input { chats.returnUnsent(of: id, to: input) }
        arrangePanel(from: origin)
    }

    /// One of the pages of a task takes the place of the person's own, with its chat beside it.
    ///
    /// It always leads somewhere: a page that is gone opens again from its address.
    func showPage(ofTask tab: TabID, from origin: ActionOrigin) {
        guard let shell = profile.shell(of: tab), let model = shell.store.models[tab] else {
            guard let chats, let id = chats.owners[tab] ?? chatID else { return }
            // AI never got to a page, so there is only the chat.
            guard let url = chats.book[id]?.lastPage else { return openChat(id, from: origin) }
            return reopen(url, of: id, from: origin)
        }
        if shell.store.activeID == tab {
            // A chat that began on a new tab has its first page in its own tab, behind the text.
            model.page == nil ? shell.wakePage(of: model) : shell.showPage(from: origin)
        } else {
            if model.place.view != .page { (model.isPanelOpen, _) = (true, model.place.show(.page)) }
            shell.arrival =
                shell.view == .chat ? shell.motion.edgeSpring(from: origin) : shell.motion.layerSpring(.page, from: origin)
            shell.store.select(tab, from: origin)
            shell.arrival = nil
        }
        if shell !== self { shell.comeForward() }
        shell.stage?.focusPage()
    }

    private func wakePage(of tab: TabModel) {
        tab.isPanelOpen = true
        tab.place.show(.page)
        store.wakeActive()
        stage?.arrange(nil)
    }

    /// Its window, also out of the Dock, and this profile in it.
    private func comeForward() {
        if windows?.bringForward(space.profile.id, from: self) == nil {
            (stage as? NSView)?.window?.makeKeyAndOrderFront(nil)
        }
    }

    func openInFull(from origin: ActionOrigin) {
        if let id = chatID, view == .page { openInFull(id, from: origin) }
    }

    /// As wide as the window: in the tab that has it so already, in the full chat or new tab in view, or in a new one.
    func openInFull(_ id: ChatID, from origin: ActionOrigin) {
        guard let chats, chats.models[id] != nil else { return }
        picker.close()
        if !listStays { panel = .page }
        // Another window may have it.
        for shell in [self] + profile.visible.filter({ $0 !== self }) {
            guard let tab = shell.fullTab(of: id) else { continue }
            let spring = shell.view == .page ? shell.motion.edgeSpring(from: origin) : motion.layerSpring(.slide, from: origin)
            shell.store.models[tab]?.place.show(.chat)
            if shell.store.activeID != tab {
                shell.arrival = spring
                shell.store.select(tab, from: origin)
                shell.arrival = nil
            }
            if let input = shell.input { shell.bringTyped(for: id, to: input) }
            shell.stage?.arrange(spring)
            shell.markOpenTask()
            if !taskSearch.isBrowsing { shell.stage?.focusInput(selectingAll: false) }
            if shell !== self { (shell.stage as? NSView)?.window?.makeKeyAndOrderFront(nil) }
            return
        }
        if view == .page { store.openNewTab(from: origin) }
        guard let tab else { return }
        if view == .chat, let old = chats.owners[tab.id] { keepTyped(in: tab.input, for: old) }
        chats.attach(tab.id, to: id)
        chats.core?.open(id)
        tab.input.clear()
        bringTyped(for: id, to: tab.input)
        chats.returnUnsent(of: id, to: tab.input)
        if view == .start { beginChat(in: tab) } else { stage?.arrange(motion.panelSpring(from: origin)) }
        markOpenTask()
        if !taskSearch.isBrowsing { stage?.focusInput(selectingAll: false) }
    }

    /// The person's tab that is this chat, and not a page with the chat beside it.
    private func fullTab(of id: ChatID) -> TabID? {
        store.tabs.tabs.first { tab in
            guard tab.task == nil, chats?.owners[tab.id] == id, let place = store.models[tab.id]?.place else { return false }
            return place.view == .chat || place.isFromChat
        }?.id
    }

    // MARK: What is typed for a task

    /// One chat has one input. What was typed goes along to where the chat is next.
    private func bringTyped(for task: ChatID, to input: InputModel) {
        guard let old = taskInputs.removeValue(forKey: task), input !== old, input.text.isEmpty, input.drafts.isEmpty else {
            return
        }
        input.text = old.text
        input.drafts = old.drafts
        input.sharedTabs = old.sharedTabs
    }

    /// The tab shows another chat from now on.
    private func keepTyped(in input: InputModel, for task: ChatID) {
        guard !input.text.isEmpty || !input.drafts.isEmpty else { return }
        let kept = self.input(of: task)
        kept.text = input.text
        kept.drafts = input.drafts
        kept.sharedTabs = input.sharedTabs
    }

    // MARK: Its page

    /// From a full chat to its own page, or to the one AI has for it, with the chat beside it.
    var fullChatPage: PageModel? {
        guard view == .chat else { return nil }
        return store.activePage ?? chatID.flatMap { chats?.page(ofTask: $0) }.flatMap { profile.model($0)?.page }
    }

    func showPageOfFullChat(from origin: ActionOrigin) {
        guard view == .chat else { return }
        if tab?.page != nil { return showPage(from: origin) }
        if let page = chatID.flatMap({ chats?.page(ofTask: $0) }) { showPage(ofTask: page, from: origin) }
    }

    /// Its tab was closed meanwhile.
    func reopenPage(of task: ChatID, from origin: ActionOrigin) {
        if let url = chats?.closedPage(of: task) { reopen(url, of: task, from: origin) }
    }

    private func reopen(_ url: URL, of task: ChatID, from origin: ActionOrigin) {
        guard let chats else { return }
        let tab = store.open(url, activate: false, task: chats.task(of: task), from: origin)
        chats.attach(tab, to: task)
        showPage(ofTask: tab, from: origin)
    }

    var canShowFullChat: Bool { chat != nil && view == .page && (panel != .page || isShowingTask || !isInSplit) }

    /// From the list a new chat about the page in view begins. The one it had goes on without it.
    func askNew(_ question: Question, beside tab: TabModel) {
        guard let chats else { return }
        chats.release(tab.id)
        chats.ask(question, in: tab.id)
        panel = .page
        tab.isPanelOpen = true
        arrangePanel(from: .pointer)
    }

    /// Beside a page of AI a question goes to the task in the panel, or begins one that has no tab of the person.
    func askTask(_ question: Question) {
        guard let chats else { return }
        let known: ChatID? = if case .task(let id) = panel { id } else { nil }
        let id = chats.ask(question, of: known, from: self)
        guard panel != .task(id) || isExtensionOpen else { return }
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
            if let tab { bringTyped(for: task, to: tab.input) }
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
        stage?.arrange(motion.panelSpring())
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
        if isExtensionOpen { return closeExtension(from: .pointer) }
        if hasPanel { return closePanel(from: .pointer) }
        if view == .page { openPanel(from: .pointer) } else { openList(from: .pointer) }
    }

    /// A running task a step up or down among its own kind.
    func moveTask(_ id: ChatID, by step: Int) {
        guard let chats, let order = TaskBoard(chats.tasks, order: chats.taskOrder).order(moving: id, by: step) else { return }
        withAnimation(motion.move(.neighbors)) { chats.taskOrder = order }
        announce(step < 0 ? say("Moved up") : say("Moved down"))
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

    /// The chat in view, when its task works on several pages.
    var chatWithPages: ChatID? {
        guard let chats, view == .chat ? hasRoomForPicture : isAssistantOpen && !isListOpen, let id = chatID,
            chats.models[id]?.isRunning == true, (chats.taskPages[id]?.count ?? 0) > 1
        else { return nil }
        return id
    }

    /// All pages of a task beside each other, with the chat at their side.
    func showAllPages(of id: ChatID, from origin: ActionOrigin) {
        guard let chats, (chats.taskPages[id]?.count ?? 0) > 1 else { return }
        if view != .page || chatID != id {
            // They stand where the page is, and a full chat has no room for them.
            guard let tab = chats.places[id] else { return }
            showPage(ofTask: tab, from: origin)
            guard view == .page else { return }
        }
        if !isAssistantOpen { showPagePanel(from: origin) }
        allPages = id
        stage?.showAllPages()
    }

    func closeAllPages() {
        guard allPages != nil else { return }
        allPages = nil
        stage?.showAllPages()
    }

    /// The page AI works on in the task in the panel or in the full chat, while it is not in view anyway.
    var pictured: TabID? { view == .chat && !hasRoomForPicture ? nil : pageOfWork }

    /// The same page, where there is no room for its picture: then a button leads there.
    var watchable: TabID? { view == .chat && !hasRoomForPicture ? pageOfWork : nil }

    /// The row of the list that the picture is of. Beside a full chat that is only one that has a page now.
    var taskUnderPointer: ChatID? {
        guard isListOpen, let id = hoveredTask, view != .chat || chats?.places[id] != nil && chats?.models[id]?.isRunning == true
        else { return nil }
        return id
    }

    private var hasRoomForPicture: Bool {
        layout(in: CGSize(width: windowWidth, height: 0)).chatPictureWidth != nil
    }

    private var pageOfWork: TabID? {
        guard let chats, hasPanel || view == .chat, let id = taskUnderPointer ?? (isListOpen && view != .chat ? nil : chatID),
            let tab = chats.places[id], chats.models[id]?.isRunning == true, tab != store.activeID || view != .page,
            store.tabs.split(of: store.activeID)?.open.contains(tab) != true,
            let page = profile.model(tab)?.page, page.failure == nil, chats.checks.open?.tab != tab, allPages == nil
        else { return nil }
        return tab
    }

    // MARK: Its width

    func resizePanel(to width: CGFloat) {
        change(sides: { $0.panel = width })
        look.setPanelWidth(width, saves: false)
        stage?.followHand()
    }

    /// Without a mouse: a step at a time.
    func stepPanel(by distance: CGFloat) {
        let range = ShellLayout.assistantWidths
        finishPanel(at: min(max(sides.panel + distance, range.lowerBound), range.upperBound))
        announce(say("Panel \(Int(sides.panel)) points wide"))
    }

    func finishPanel(at width: CGFloat? = nil) {
        let next = width ?? sides.panel
        change(sides: { $0.panel = next })
        look.setPanelWidth(next)
        if width == nil { stage?.finishResizing() } else { stage?.arrange(motion.panelSpring()) }
    }
}
