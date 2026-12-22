import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI
import UserNotifications

/// How the work of AI shows in the window: which tab it is in, its pointer, and whether the view goes along.
extension ChatController {
    private var hands: BrowserHands? { core?.center.hands }

    func isWorking(_ chat: String) -> Bool { core?.isWorking(chat) ?? false }
    func isPaused(_ chat: String) -> Bool { core?.isPaused(chat) ?? false }
    func shortName(of chat: String) -> String { core?.shortName(of: chat) ?? "" }

    func home(of chat: String) -> TabID? {
        guard let id = core?.app(chat) else { return nil }
        return shell.store.tabs.tabs.first { owners[$0.id] == id }?.id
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
        if tab == shell.store.tabs.activeID { return shell.showPageForAI(in: tab) }
        if shell.allowsSwitch { go(to: tab) } else { shell.store.models[tab]?.isPageWaiting = true }
    }

    private func go(to tab: TabID) {
        isFollowing = true
        defer { isFollowing = false }
        shell.store.models[tab]?.isPanelOpen = true
        if tab != shell.store.tabs.activeID { shell.store.select(tab, from: .pointer) }
        if shell.view == .chat, shell.store.models[tab]?.page != nil { shell.showPageForAI(in: tab) }
    }

    /// Another tab came into view.
    func viewChanged() {
        guard !isFollowing else { return }
        stopWatching()
    }

    /// The person clicked or typed on a page. AI stops there at once and waits.
    func personUsed(_ tab: TabID) {
        guard let core, let hands, let chat = hands.chat(using: tab) else { return }
        hands.signIns.personUsed(shell.store.models[tab]?.page?.url)
        core.pause(chat)
    }

    // MARK: Marks and pointer

    /// Shows on the tabs of this task what AI is doing there.
    func showPlace(of chat: String) {
        guard let core, let id = core.app(chat) else { return }
        let work = hands?.works[chat]
        let current = work?.current ?? work?.home
        let mark: AgentMark? =
            !core.isWorking(chat) ? nil : core.isPaused(chat) ? .paused : core.question(of: id) != nil ? .needsAnswer : .working
        var next = marks.filter { owners[$0.key] != id }
        if let mark, let current { next[current] = mark }
        if next != marks { withAnimation(shell.motion.fade) { marks = next } }
    }

    func aim(at box: CGRect, in tab: TabID, presses: Bool) async {
        let presence = presence(of: tab), motion = shell.motion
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
        withAnimation(presence.pointer == nil ? shell.motion.fade : shell.motion.move(.agentPointer)) {
            presence.pointer = CGPoint(x: box.minX + min(box.width, 220) + 14, y: box.midY)
            presence.target = nil
        }
    }

    func didPress(in tab: TabID) {
        guard let presence = presences[tab], presence.target != nil else { return }
        withAnimation(shell.motion.fade) { presence.target = nil }
    }

    // MARK: News

    func didAsk(_ id: ChatID, _ question: CoreQuestion) {
        tell(models[id]?.title ?? "AI", "AI needs an answer: \(question.title)")
    }

    func didEnd(_ id: ChatID, _ ending: CoreEnding) {
        hidePointers(of: id)
        if case .stopped = ending { return }
        tell(models[id]?.title ?? "AI", ending == .done ? "AI is done" : "AI stopped before it was done")
    }

    /// Only when Selancar is not in front, and never with words of a page.
    private func tell(_ title: String, _ text: String) {
        AccessibilityNotification.Announcement(text).post()
        guard !NSApp.isActive, !LaunchOptions.usesScratch, Bundle.main.bundleIdentifier != nil else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = text
            try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    /// Messages that waited for a task that was stopped. They go back to where they were typed.
    func giveBack(_ texts: [String], to id: ChatID) {
        guard let tab = owners.first(where: { $0.value == id })?.key, let input = shell.store.models[tab]?.input else { return }
        input.text = ([input.text] + texts).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}
