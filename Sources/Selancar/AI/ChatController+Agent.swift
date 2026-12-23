import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// How the work of AI shows in the window: which tab it is in, its pointer, and whether the view goes along.
extension ChatController {
    private var hands: BrowserHands? { core?.center.hands }

    func isWorking(_ chat: String) -> Bool { core?.isWorking(chat) ?? false }
    func isPaused(_ chat: String) -> Bool { core?.isPaused(chat) ?? false }
    func shortName(of chat: String) -> String { core?.shortName(of: chat) ?? "" }

    func isRunOfRoutine(_ chat: String) -> Bool { core?.app(chat).map(isOfRoutine) ?? false }

    func home(of chat: String) -> TabID? {
        guard let id = core?.app(chat) else { return nil }
        return host.allTabs.first { owners[$0.id] == id }?.id
    }

    func attach(_ tab: TabID, toCore chat: String) { if let id = core?.app(chat) { attach(tab, to: id) } }

    // MARK: Watching

    func isWatched(_ id: ChatID) -> Bool { core?.core(id).flatMap { hands?.works[$0]?.isWatched } ?? false }

    /// The view goes where AI is now, and stays with it.
    func watch(_ id: ChatID) {
        guard let chat = core?.core(id), let hands else { return }
        hands.change(chat) { $0.isWatched = true }
        watchedID = id
        if let tab = hands.works[chat]?.current ?? hands.works[chat]?.home { go(to: tab) }
    }

    /// AI keeps working behind the person's back.
    func stopWatching() {
        watchedID = nil
        hands?.stopWatching()
    }

    /// AI goes on in this tab. The view follows only while someone watches and does nothing else.
    func follow(_ chat: String, to tab: TabID) {
        guard hands?.works[chat]?.isWatched == true else { return }
        guard let shell = host.shell(of: tab) else { return }
        if tab == shell.store.tabs.activeID { return shell.showPageForAI(in: tab) }
        if shell.allowsSwitch { go(to: tab) } else { shell.store.models[tab]?.isPageWaiting = true }
    }

    private func go(to tab: TabID) {
        guard let shell = host.shell(of: tab) else { return }
        isFollowing = true
        defer { isFollowing = false }
        shell.store.models[tab]?.isPanelOpen = true
        if tab != shell.store.tabs.activeID { shell.store.select(tab, from: .pointer) }
        if shell.view == .chat, shell.store.models[tab]?.page != nil { shell.showPageForAI(in: tab) }
    }

    /// Another tab came into view.
    func viewChanged(in shell: ShellModel) {
        if shell.view == .chat || shell.isAssistantOpen { sawResult(in: shell) }
        guard !isFollowing, let watchedID, let chat = core?.core(watchedID), hands?.shell(for: chat) === shell else { return }
        stopWatching()
    }

    /// The person clicked or typed on a page. AI stops there at once and waits.
    func personUsed(_ tab: TabID) {
        guard let core, let hands, let chat = hands.chat(using: tab) else { return }
        hands.signIns.personUsed(host.model(tab)?.page?.url)
        core.pause(chat)
    }

    // MARK: Marks and pointer

    /// Shows on the tabs of this task what AI is doing there.
    func showPlace(of chat: String) {
        guard let core, let id = core.app(chat) else { return }
        let work = hands?.works[chat]
        // A page that is only read stays as it is. Where the chat is, a question shows as well.
        let current = work?.current.flatMap { work?.touched.contains($0) == true ? $0 : nil }
        var next = marks.filter { owners[$0.key] != id }
        if !core.isWorking(chat) {
            for (tab, mark) in marks where owners[tab] == id && mark == .done { next[tab] = mark }
        } else if core.question(of: id) != nil {
            for tab in [current, work?.asked ?? work?.home].compactMap({ $0 }) { next[tab] = .needsAnswer }
        } else if let current {
            next[current] = core.isPaused(chat) ? .paused : .working
        }
        if next != marks { withAnimation(host.motion.fade) { marks = next } }
    }

    /// Where AI is in this chat, when that is a page of its own.
    func place(of id: ChatID) -> TabID? {
        marks.first { owners[$0.key] == id && $0.value != .done && host.model($0.key)?.page != nil }?.key
    }

    /// Tabs the person used, pinned or looks at are not among them.
    func closableTabs(of chat: ChatModel) -> [TabID] {
        chat.openedTabs.filter { host.tab($0)?.isPinned == false && !host.isActive($0) }
    }

    /// The most important mark in a folded group.
    func mark(in group: TabGroup.ID) -> AgentMark? {
        guard !marks.isEmpty else { return nil }
        return host.shells.flatMap { $0.store.tabs.tabs(in: group) }.compactMap { marks[$0] }.max { $0.weight < $1.weight }
    }

    /// The person looks at the chat now, so there is no news in it.
    func sawResult(in shell: ShellModel) {
        guard let tab = shell.store.tabs.activeID, let id = owners[tab] else { return }
        let next = marks.filter { $0.value != .done || owners[$0.key] != id }
        if next != marks { withAnimation(host.motion.fade) { marks = next } }
    }

    func aim(at box: CGRect, in tab: TabID, presses: Bool) async {
        let presence = presence(of: tab), motion = host.motion
        withAnimation(presence.pointer == nil ? motion.fade : motion.move(.agentPointer)) {
            presence.pointer = CGPoint(x: box.midX, y: box.midY)
        }
        try? await Task.sleep(for: .milliseconds(motion.effects == .reduced ? 60 : 260))
        withAnimation(motion.fade) { presence.target = box }
        guard presses else { return }
        try? await Task.sleep(for: .milliseconds(180))
        presence.isPressing = true
        try? await Task.sleep(for: .milliseconds(90))
        presence.isPressing = false
    }

    /// What was found lights up, and the pointer rests beside it.
    func point(at box: CGRect, in tab: TabID) {
        let presence = presence(of: tab)
        withAnimation(presence.pointer == nil ? host.motion.fade : host.motion.move(.agentPointer)) {
            presence.pointer = CGPoint(x: box.minX + min(box.width, 220) + 14, y: box.midY)
            presence.target = nil
        }
    }

    func didPress(in tab: TabID) {
        guard let presence = presences[tab], presence.target != nil else { return }
        withAnimation(host.motion.fade) { presence.target = nil }
    }

    // MARK: News

    // Routines tell their own news.
    func didAsk(_ id: ChatID, _ question: CoreQuestion) {
        guard !isOfRoutine(id) else { return }
        News.tell(models[id]?.title ?? "AI", "AI needs an answer")
    }

    /// - Parameter tellsAlways: The person asked to be told. In front, a line in the window says so.
    func didEnd(_ id: ChatID, _ ending: CoreEnding, tellsAlways: Bool = false) {
        hidePointers(of: id)
        if case .stopped = ending { return }
        if !isLookedAt(id), let chat = core?.core(id), let work = hands?.works[chat], let home = work.asked ?? work.home,
            host.model(home) != nil
        {
            withAnimation(host.motion.fade) { marks[home] = .done }
        }
        guard !isOfRoutine(id) else { return }
        News.tell(
            models[id]?.title ?? "AI", ending == .done ? "AI is done" : "AI stopped before it was done",
            aloud: ending == .done && isLookedAt(id) ? spokenAnswer(of: id) : nil)
        guard tellsAlways, NSApp.isActive || LaunchOptions.usesScratch, !isLookedAt(id) else { return }
        let title = models[id]?.title ?? "AI"
        host.notify(
            Notice(
                text: "\(title.count > 40 ? title.prefix(39) + "…" : title): \(ending == .done ? "it is done" : "it stopped")",
                action: ("Show", { [weak host] in host?.window()?.openChat(id, from: .pointer) })))
    }

    /// New words are never read out while they arrive. Once the answer is there, its beginning is, and the rest is in
    /// the transcript.
    private func spokenAnswer(of id: ChatID) -> String? {
        guard let text = book[id]?.lastAnswer else { return nil }
        let plain = (try? AttributedString(markdown: text)).map { String($0.characters) } ?? text
        return "Answer: \(plain.prefix(400))\(plain.count > 400 ? "… The rest is in the chat." : "")"
    }

    /// Messages that waited for a task that was stopped. They go back to where they were typed.
    func giveBack(_ texts: [String], to id: ChatID) {
        guard let tab = owners.first(where: { $0.value == id })?.key, let input = host.model(tab)?.input else {
            return leave(texts.joined(separator: "\n\n"), for: id)
        }
        input.text = ([input.text] + texts).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}
