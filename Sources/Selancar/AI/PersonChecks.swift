import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine

/// Tests of sites that wait for the person, of all chats of a profile. It notices when one is done, and the task goes on
/// without another click.
@Observable
final class PersonChecks {
    struct Item: Identifiable, Equatable {
        /// Of the question.
        let id: String
        let chat: ChatID
        let tab: TabID
        let words: PersonCheckWords
        let since: Date
        /// Where it is on the page.
        fileprivate(set) var place: CGRect?
        fileprivate(set) var isPage = false
    }

    private(set) var items: [Item] = []
    /// The one in the small window.
    private(set) var openID: String?
    /// How many were done or left since the small window opened.
    private(set) var passed = 0
    @ObservationIgnored private(set) weak var shell: ShellModel?
    @ObservationIgnored private unowned let host: ProfileAI
    @ObservationIgnored private var watching: [String: Task<Void, Never>] = [:]

    init(host: ProfileAI) { self.host = host }

    var open: Item? { items.first { $0.id == openID } }
    /// "1 of 3", while there are several.
    var count: String? {
        let all = passed + items.count
        return openID == nil || all < 2 ? nil : say("\(passed + 1) of \(all)")
    }

    private var core: CoreChats? { host.chats?.core }

    // MARK: They come and go

    func begin(_ question: CoreQuestion, of chat: ChatID) {
        guard case .personCheck(let maker, let site, let times) = question.kind,
            let tab = question.tab.flatMap(TabID.init(text:)),
            !items.contains(where: { $0.id == question.id })
        else { return }
        items.append(
            Item(
                id: question.id, chat: chat, tab: tab,
                words: PersonCheckWords(maker: maker, site: site, times: Int(times)), since: .now))
        watching[question.id] = Task { [weak self] in await self?.watch(question.id) }
    }

    func end(_ id: String) {
        watching.removeValue(forKey: id)?.cancel()
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items.remove(at: index)
        guard openID == id else { return }
        passed += 1
        // The next one takes its place, so nobody has to look for it.
        if let next = items.first, let shell { show(next, in: shell) } else { close() }
    }

    /// Looks at the test itself and at nothing else on the page, and tells the task when it is over.
    private func watch(_ id: String) async {
        var isGone = 0
        while !Task.isCancelled, let index = items.firstIndex(where: { $0.id == id }) {
            let item = items[index]
            guard let model = host.model(item.tab)?.page else {
                core?.turnDone(false, for: item.chat)
                return
            }
            if !model.engine.state.isLoading, model.engine.state.failure == nil,
                let page = model.engine as? any PageActions & PageEngine, page.documentURL != nil, let hands = core?.hands
            {
                let found = await hands.pageCheck(page, before: hands.waitsFor[item.tab])
                guard let index = items.firstIndex(where: { $0.id == id }) else { return }
                if let found {
                    isGone = 0
                    if items[index].isPage != found.isPage { items[index].isPage = found.isPage }
                    let place = found.place.map { $0.scaled(by: page.zoom) }
                    if place != nil, items[index].place != place { items[index].place = place }
                } else {
                    // Between two pages there is nothing for a moment.
                    isGone += 1
                    if isGone > 1 {
                        hands.forgive(item.tab)
                        core?.turnDone(true, for: item.chat)
                        return
                    }
                }
            }
            try? await Task.sleep(for: .milliseconds(openID == id ? 350 : 900), tolerance: .milliseconds(100))
        }
    }

    // MARK: The small window

    /// Only the person opens it.
    func solve(_ chat: ChatID, in shell: ShellModel) {
        guard let item = items.first(where: { $0.chat == chat }) else { return }
        passed = 0
        show(item, in: shell)
    }

    private func show(_ item: Item, in asked: ShellModel) {
        // The page belongs to the window that has its tab.
        guard let shell = host.shell(of: item.tab), let model = host.model(item.tab)?.page else { return }
        if core?.hands.isInView(item.tab) == true {
            // It is on screen already.
            close()
            return shell.focusForView()
        }
        // Such a page is only good for a few minutes. One in a form looks after itself, and keeps what was filled in.
        if item.isPage, Date.now.timeIntervalSince(item.since) > 120 { model.engine.reload() }
        self.shell = shell
        openID = item.id
        shell.stage?.showCheck(self)
        if shell !== asked { (shell.stage as? NSView)?.window?.makeKeyAndOrderFront(nil) }
    }

    func close() {
        guard openID != nil else { return }
        openID = nil
        passed = 0
        shell?.stage?.showCheck(self)
        shell?.focusForView()
    }

    func openPage() {
        guard let item = open, let shell else { return }
        close()
        shell.showForPerson(item.tab)
    }

    func skip() { if let item = open { core?.turnDone(false, for: item.chat) } }
    func stop() { if let item = open { core?.stop(item.chat) } }
}
