import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import SwiftUI

/// The choices beside the input: who answers, what it may do, and what the question comes with.
extension ShellModel {
    // MARK: Who answers

    /// Of the chat in view, or for the one that begins with the next question. Nil for the demo, and while nobody is ready.
    var currentAI: AIChoice? {
        // A new tab is about its next chat, not about the one behind it.
        if view != .start, let ai = chat?.ai { return ai }
        return self.input?.ai ?? center?.defaultChoice
    }

    var currentAIName: String {
        guard let center else { return AIProvider.demo.title }
        return currentAI.map(center.name(of:)) ?? say("Choose AI")
    }

    var currentProvider: AIProvider {
        guard center != nil else { return .demo }
        return currentAI.map { AIModels.provider(of: $0.kind) } ?? .other
    }

    func isChosen(_ row: AIList.Row) -> Bool {
        if case .sameAsChats = row.kind { return pickedAI == nil }
        guard case .model(let model) = row.kind, let source = row.source, let current = pickedAI else { return false }
        return source.kind == current.kind && source.connection == current.connection
            && model?.id == (center?.model(of: current)?.id ?? AIModels.picked(in: current))
    }

    func isFavorite(_ row: AIList.Row) -> Bool {
        guard case .model(let model) = row.kind, let source = row.source, let center else { return false }
        return center.favorites.contains { AIList.keys(source, model).contains($0) }
    }

    /// The rows keep their places while the list is open. The next time it stands on top.
    func toggleFavorite(_ row: AIList.Row) {
        guard case .model(let model) = row.kind, let source = row.source, let center else { return }
        if isFavorite(row) {
            center.favorites.removeAll { AIList.keys(source, model).contains($0) }
        } else {
            center.favorites.append(AIList.key(source, model))
        }
    }

    func pick(_ row: AIList.Row) {
        guard let center else { return closePicker() }
        switch row.kind {
        case .addModel, .problem:
            closePicker(returnsKeyboard: false)
            openSettings(.ai)
        case .looking: break
        case .sameAsChats:
            if let work = picker.setting?.work { set(nil, for: work) }
            closePicker()
        case .more:
            guard let source = row.source else { return }
            picker.showsOlder.insert(source.id)
            withAnimation(motion.fade) { listModels(keepsPlace: true) }
        case .model(let model):
            guard let source = row.source, refusal(model) == nil else { return }
            // It answers already. Nobody picked it, so it goes on following the default.
            if picker.setting == nil, isChosen(row), let currentAI {
                if picker.triesAgain { choose(currentAI, triesAgain: true) }
                return closePicker()
            }
            var choice = center.choice(for: source, model: model)
            // What was chosen for one model stays, where the next one has it too.
            if let old = pickedAI, let model {
                choice.effort = old.effort.flatMap { model.efforts.contains($0) ? $0 : nil }
                choice.fast = old.fast && model.fast
            }
            choose(choice, triesAgain: picker.triesAgain)
            closePicker()
        }
    }

    /// For the chat in view, or for the next one. The last choice is also how new chats begin.
    func choose(_ choice: AIChoice, triesAgain: Bool = false) {
        guard let center else { return }
        if let setting = picker.setting { return set(choice, for: setting.work) }
        if view != .start, let chat, let core = chats?.core {
            Task {
                if await core.sendsOnline(choice, for: chat.id) {
                    let name = center.source(of: choice)?.name ?? say("an online AI")
                    guard await confirmGoingOnline(name) else { return }
                }
                core.setAI(choice, for: chat.id)
                if triesAgain { core.tryAgain(chat.id, with: choice) }
                listModelChoices()
            }
        } else {
            self.input?.ai = choice
            center.changeSettings { $0.defaultAi = choice }
            listModelChoices()
        }
    }

    func listModelChoices() { if picker.kind == .providers { countModelChoices() } }

    /// The ways on that make sense now. Settings may have changed since the answer ended.
    func possible(_ offers: [ChatEntry.Offer], in chat: ChatModel) -> [ChatEntry.Offer] {
        guard let center, let ai = chat.ai else { return offers.filter { $0 != .useKey } }
        let provider = AIModels.provider(of: ai.kind), use = center.shared.use(of: provider)
        return offers.compactMap { offer in
            switch offer {
            case .turnOn: center.source(of: ai)?.isOff == true ? .turnOn : .tryAgain
            // Never by itself, and only while the plan is what is used up.
            case .useKey: use?.keyEnd != nil && use?.way == .signIn && ai.connection == nil ? .useKey : nil
            // Fetched meanwhile, in Settings or for another chat.
            case .getOpenCode: center.shared.openCode.isHere ? .tryAgain : .getOpenCode
            default: offer
            }
        }
    }

    func title(of offer: ChatEntry.Offer) -> String {
        guard offer == .getOpenCode, let center else { return offer.title }
        return center.shared.openCode.action
    }

    private func turnOn(_ ai: AIChoice) async {
        guard let center else { return }
        if ai.kind == .api, let id = ai.connection {
            await center.setOn(true, api: id)
        } else {
            await center.setOn(true, AIModels.provider(of: ai.kind))
        }
    }

    /// Below something that did not work.
    func take(_ offer: ChatEntry.Offer, in chat: ChatID) {
        switch offer {
        case .goOn: chats?.core?.goOn(chat)
        case .tryAgain: chats?.core?.tryAgain(chat)
        case .otherAI:
            togglePicker(.providers)
            picker.triesAgain = true
        case .settings: openSettings(.ai)
        case .getOpenCode:
            guard let openCode = center?.shared.openCode, openCode.progress == nil else { return }
            Task { if await openCode.get() { chats?.core?.tryAgain(chat) } }
        case .turnOn, .useKey:
            guard let ai = chats?.models[chat]?.ai ?? currentAI, let center else { return }
            Task {
                if offer == .turnOn { await turnOn(ai) } else { await center.setWay(.key, AIModels.provider(of: ai.kind)) }
                chats?.core?.tryAgain(chat)
            }
        }
    }

    private func confirmGoingOnline(_ name: String) async -> Bool {
        guard let window = (stage as? NSView)?.window else { return false }
        let alert = NSAlert()
        alert.messageText = say("Send this chat to \(name)?")
        alert.informativeText = say("Its earlier messages stayed on this Mac so far. \(name) needs them to continue.")
        alert.addButton(withTitle: say("Continue Online"))
        alert.addButton(withTitle: say("Cancel"))
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }

    func setEffort(_ effort: String?) {
        guard var choice = pickedAI else { return }
        choice.effort = effort
        choose(choice)
    }

    func setFast(_ isFast: Bool) {
        guard var choice = pickedAI else { return }
        choice.fast = isFast
        choose(choice)
    }

    func deleteChat(_ id: ChatID) {
        guard let chats else { return }
        let tabs = chats.owners.filter { $0.value == id }.map(\.key)
        chats.delete(id)
        withAnimation(motion.morph(.slide)) {
            for tab in tabs {
                chats.detach(tab)
                store.models[tab]?.place.removeChat()
            }
        }
        stage?.arrange(motion.layerSpring(.slide))
    }

    /// The tab whose page this view belongs to.
    func pageTab(under view: NSView) -> TabID? {
        store.models.first { $0.value.page.map { view.isDescendant(of: $0.engine.view) } ?? false }?.key
    }

    // MARK: What it may do

    var permission: Permission {
        if view != .start, let chat { return chat.fullAccess != nil ? .fullAccess : Permission(chat.mode) }
        // Given before the first question.
        if self.input?.fullAccessSites.isEmpty == false { return .fullAccess }
        return Permission(self.input?.mode ?? center?.settings?.defaultMode ?? .auto)
    }

    func pick(_ permission: Permission) {
        guard let mode = permission.mode else {
            withAnimation(motion.fade) { picker.fullAccess = fullAccessDraft() }
            return
        }
        if view != .start, let chat, let core = chats?.core {
            core.setMode(mode, for: chat.id)
        } else {
            self.input?.mode = mode
            self.input?.fullAccessSites = []
        }
        closePicker()
    }

    /// The sites this task already knows. The person takes some out or adds others.
    private func fullAccessDraft() -> FullAccessDraft {
        var ids = self.input?.sharedTabs ?? []
        if let chat { ids += chats?.tabs(of: chat.id).map { $0 } ?? [] }
        if let id = store.tabs.activeID { ids.insert(id, at: 0) }
        var sites: [String] = []
        for site in ids.compactMap({ store.tabs[$0]?.url }).compactMap(FullAccessDraft.site)
        where !sites.contains(site) {
            sites.append(site)
        }
        return FullAccessDraft(sites: sites, chosen: [])
    }

    func confirmFullAccess() {
        guard let draft = picker.fullAccess, !draft.chosen.isEmpty else { return }
        let sites = draft.sites.filter(draft.chosen.contains)
        if view != .start, let chat, let core = chats?.core {
            core.giveFullAccess(sites, for: chat.id)
        } else {
            self.input?.fullAccessSites = sites
        }
        closePicker()
    }

    // MARK: What a question comes with

    func canAdd(_ addition: Addition) -> Bool {
        switch addition {
        case .files: center != nil
        case .picture: center != nil && pageIsForAI && store.activePage != nil
        case .tabs: hasPages
        case .skills: center != nil && skills != nil
        case .connectors: center != nil && ai.isOn(.connectors)
        // Once it is there, Settings has the rest.
        case .notes: center != nil && !space.isPrivate && center?.memory.notes == nil
        }
    }

    func add(_ addition: Addition) {
        closePicker()
        switch addition {
        case .files: chooseFiles()
        case .picture: Task { await addPicture() }
        case .tabs: Task { togglePicker(.tabs) }
        case .skills: Task { togglePicker(.skills) }
        case .connectors: Task { togglePicker(.connectors) }
        case .notes: Task { await center?.memory.chooseNotes() }
        }
    }

    private func chooseFiles() {
        guard let window = (stage as? NSView)?.window, let input else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = say("Add")
        panel.beginSheetModal(for: window) { [self] answer in
            guard answer == .OK else { return }
            add(files: panel.urls, to: input)
        }
    }

    func add(files: [URL], to input: InputModel? = nil) {
        guard let input = input ?? self.input else { return }
        Task {
            var drafts: [Draft] = []
            for file in files.prefix(20) { if let draft = await Attachments.draft(of: file) { drafts.append(draft) } }
            add(drafts, to: input)
        }
    }

    func add(_ drafts: [Draft], to input: InputModel? = nil) {
        guard center != nil, !drafts.isEmpty, let input = input ?? self.input else { return }
        withAnimation(motion.morph(.entry)) { input.drafts += drafts }
        stage?.focusInput(selectingAll: false)
    }

    func remove(_ draft: Draft) { withAnimation(motion.morph(.entry)) { self.input?.drafts.removeAll { $0.id == draft.id } } }

    private func addPicture() async {
        guard let page = store.activePage, let input, let image = await pictureForChat(page),
            let data = await Picture.jpeg(image, width: 1600)
        else { return }
        var draft = Attachments.draft(ofPicture: data, name: "\(page.displayTitle).jpg")
        draft.mime = "image/jpeg"
        add([draft], to: input)
    }

    /// Passwords, and what was typed while it was the person's turn, are never in it.
    private func pictureForChat(_ page: PageModel) async -> CGImage? {
        guard let id = tab?.id, let actions = page.engine as? any PageActions & PageEngine, let hands = center?.hands else {
            return await page.engine.snapshot()
        }
        do { return try await hands.covered(id, actions) } catch {
            notify(Notice(text: say("This page cannot be shown as a picture right now")))
            return nil
        }
    }

    /// Said on a card before it is sent: this model cannot see pictures.
    func problem(of draft: Draft) -> String? {
        if let problem = draft.problem { return problem }
        guard draft.isPicture, let model = currentAI.flatMap({ center?.model(of: $0) }), !model.readsPictures else { return nil }
        return say("\(currentAIName) cannot read pictures")
    }
}
