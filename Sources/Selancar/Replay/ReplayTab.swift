import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import SwiftUI

/// The Replay of a chat as the page of a tab, so it stands beside the chat, comes back after a restart, and a page that
/// was opened from it leads back to it.
final class ReplayTab: OwnTab {
    private let chat: String
    /// Nil in a private window and while AI is off.
    private(set) var model: ReplayModel?

    init(of chat: String, in shell: ShellModel) {
        self.chat = chat
        super.init(title: say("Replay"))
        move(to: shell)
    }

    override func move(to shell: ShellModel) {
        let profile = shell.profile.id
        // Pictures belong to a profile. In a window of another one it has nothing to show.
        if model == nil || model?.profile != profile, !shell.space.isPrivate, let center = shell.center {
            model?.leave()
            model = ReplayModel(chat: chat, profile: profile, replays: center.shared.replays) { [center] in
                try await center.open()
            }
        }
        super.move(to: shell)
    }

    override func host(in shell: ShellModel) -> HostView<AnyView> {
        .of(
            ReplayPage(shell: shell, model: model) { [weak self, weak shell] in
                guard let self, let shell else { return }
                shell.closeReplay(self)
            } named: { [weak self] in
                self?.name(say("Replay of \($0)"))
            }, shell.motion, shell.space.look)
    }

    override func address(of url: URL) -> URL? { ReplayAddress.chat(in: url) == chat ? ReplayAddress.of(chat) : nil }

    /// Small pictures of tabs are kept elsewhere, and what is in here is kept only here.
    override var mayBePictured: Bool { false }

    override func close() {
        model?.leave()
        super.close()
    }
}

/// The film, or why there is none.
private struct ReplayPage: View {
    let shell: ShellModel
    let model: ReplayModel?
    let close: () -> Void
    let named: (String) -> Void

    var body: some View {
        Group {
            if let model {
                ReplayView(shell: shell, model: model, close: close)
                    .onChange(of: model.title, initial: true) { if !model.title.isEmpty { named(model.title) } }
            } else {
                EmptyState(
                    symbol: "play.rectangle",
                    text: shell.space.isPrivate
                        ? say("A private window keeps no pictures of what AI does.") : say("AI is off, so there is no Replay."))
            }
        }
        .tint(Theme.accent).buttonStyle(.quiet)
    }
}

extension BrowserStore {
    func replayTab(of chat: String) -> TabID? {
        tabs.tabs.first { ReplayAddress.chat(in: $0.url) == chat }?.id
    }
}

extension ShellModel {
    /// The Replay in view.
    var replay: ReplayModel? { (ownTab as? ReplayTab)?.model }

    /// There is something to look at: a chat of the core, not a private window, and a step on a page.
    func canReplay(_ chat: ChatModel) -> Bool {
        guard !space.isPrivate, chats?.core?.core(chat.id) != nil else { return false }
        return chat.entries.contains {
            if case .work(let steps) = $0.content { steps.steps.contains { $0.page != nil } } else { false }
        }
    }

    /// Goes to its tab, or opens one. From a chat the chat stays beside it.
    /// - Parameter step: Its name in the core, for a click on a step.
    func replay(_ chat: ChatModel, at step: String? = nil) {
        guard !space.isPrivate, let core = chats?.core?.core(chat.id) else { return }
        let address = ReplayAddress.of(core)
        if store.replayTab(of: core) == nil, self.chat === chat, tab != nil {
            openFromChat(address)
            stage?.focusPage()
        } else {
            showOwnTab({ $0.replayTab(of: core) }, new: address, takesKeyboard: true) { shell in
                if shell.view != .page { shell.showPage(from: .keyboard) }
            }
        }
        guard let step else { return }
        let shells = [self] + (windows?.windows.map(\.shell) ?? [])
        for shell in shells {
            guard let id = shell.store.replayTab(of: core) else { continue }
            (shell.store.models[id]?.page?.engine as? ReplayTab)?.model?.go(toStep: step)
            return
        }
    }

    fileprivate func closeReplay(_ page: ReplayTab) {
        guard let id = store.models.first(where: { $0.value.page?.engine === page })?.key else { return }
        store.close(id, from: .keyboard)
    }

    func closeReplay() { if let page = ownTab as? ReplayTab { closeReplay(page) } }

    /// The page comes to the front, in the profile of the chat: in the tab that still shows it, or in one new tab beside
    /// Replay. Replay stays at its step, and closing the page leads back to it.
    func openFromReplay(_ url: URL, _ model: ReplayModel) {
        // After a second click the page is in view already.
        guard replay === model, let from = store.activeID else { return }
        model.pause()
        let page = url.samePage
        // The person's own tab comes first, then those of this task.
        func tab(in shell: ShellModel) -> TabID? {
            let tabs = shell.store.tabs, all = tabs.tabs + tabs.aside.sorted { $0.task == model.chat && $1.task != model.chat }
            return all.first { $0.url?.samePage == page }?.id
        }
        if let open = tab(in: self) {
            store.select(open, from: .keyboard)
            store.arrange(from: .keyboard) { $0.set(opener: from, of: open) }
            if view != .page { showPage(from: .keyboard) }
            stage?.focusPage()
        } else if let windows, !isLinkWindow,
            windows.windows.contains(where: { $0.shell !== self && $0.isOf(space.profile.id) && tab(in: $0.shell) != nil }),
            let shell = windows.bringForward(space.profile.id, from: self, with: { tab(in: $0) != nil }),
            let open = tab(in: shell)
        {
            shell.store.select(open, from: .keyboard)
            if shell.view != .page { shell.showPage(from: .keyboard) }
            shell.stage?.focusPage()
        } else {
            store.open(url, opener: from, from: .keyboard)
            stage?.focusPage()
        }
    }

    func makeMacro(from model: ReplayModel) {
        guard replay === model, let macro = model.macro else { return }
        model.pause()
        editMacro(macro)
        macros.draft?.note = say("These are the steps AI did. Read them, and save them if they are right.")
    }
}
