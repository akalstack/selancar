import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

extension ShellModel {
    private var translatable: PageModel? { translatable(nil) }
    private func translatable(_ tab: TabID?) -> PageModel? { barPage(tab).flatMap { $0.failure == nil ? $0 : nil } }
    private var ownWindow: NSWindow? { windows?.windows.first { $0.shell === self }?.window }
    /// Of the page in view, when it is clear.
    var pageLanguage: String? { pageLanguage(nil) }
    func pageLanguage(_ tab: TabID?) -> String? { translatable(tab)?.itself.language }
    var translation: PageTranslation? { translatable?.translation }
    var isTranslated: Bool { isTranslated(nil) }
    func isTranslated(_ tab: TabID?) -> Bool { translatable(tab)?.translation != nil }

    /// The page is in another language than the one of the translations.
    var canTranslate: Bool { canTranslate(nil) }
    private func canTranslate(_ tab: TabID?) -> Bool {
        isTranslated(tab)
            || pageLanguage(tab).map { $0 != Translations.shared.goal } == true && (hasMacTranslation || translatingAI != nil)
    }
    private var hasMacTranslation: Bool { if #available(macOS 15, *) { true } else { false } }
    /// The quiet mark in the address bar. Only for a language the person does not read.
    var showsTranslateMark: Bool { showsTranslateMark(nil) }
    func showsTranslateMark(_ tab: TabID?) -> Bool {
        let isTranslated = isTranslated(tab)
        guard canTranslate(tab), let page = translatable(tab), let language = pageLanguage(tab) else { return isTranslated }
        return isTranslated || !Translations.shared.canRead(language) && !space.sites.rules.neverTranslates(page.url)
    }

    /// The name of the AI that could do it. Nil without one.
    var translatingAI: String? {
        guard ai.isOn(.chat), let center, center.mayAnswer else { return nil }
        return center.choice(for: .quickJobs).map(center.name) ?? say("AI")
    }

    /// The button and the command: the other language, or the page as it was.
    func toggleTranslation() {
        guard let page = translatable, canTranslate else { return }
        if page.translation != nil { return showOriginal() }
        guard let source = pageLanguage else { return }
        let all = Translations.shared, goal = all.goal
        Task {
            guard await all.state(source, goal) != .missing else {
                // Only the person decides that the text goes to an AI.
                if translatable === page { openTranslation(true) }
                return
            }
            guard translatable === page, page.translation == nil else { return }
            store.translate(page, by: .mac, all.makeTranslator(source, goal, ownWindow))
            tellProblems(of: page)
        }
    }

    func showOriginal() {
        openTranslation(false)
        if let page = translatable { store.showOriginal(page) }
    }

    func translateWithAI() {
        guard let page = translatable, let center, let name = translatingAI else { return }
        store.translate(page, by: .ai(name), AITranslator(center: center, target: Translations.shared.goal))
        tellProblems(of: page)
    }

    /// Another language is another translation, by whom it was before.
    func translate(into language: String) {
        Translations.shared.change { $0.target = language }
        guard let page = translatable, let old = page.translation else { return }
        guard page.itself.language != Translations.shared.goal else { return showOriginal() }
        store.showOriginal(page)
        if case .ai = old.means { translateWithAI() } else { toggleTranslation() }
    }

    private func tellProblems(of page: PageModel) {
        guard let new = page.translation else { return }
        withObservationTracking {
            _ = (new.problem, page.translation === new)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, page.translation === new else { return }
                guard let problem = new.problem else { return self.tellProblems(of: page) }
                self.notify(Notice(text: problem, kind: "translation"))
                if !new.hasBegun { self.store.showOriginal(page) }
            }
        }
    }

    func openTranslation(_ isOpen: Bool) {
        guard isTranslationOpen != isOpen else { return }
        withAnimation(motion.fade) { isTranslationOpen = isOpen }
    }
    var showsTranslation: Bool { isTranslationOpen && canTranslate }

    // MARK: Choices

    var neverTranslatesHere: Bool { space.sites.rules.neverTranslates(translatable?.url) }
    func setNeverTranslatesHere(_ never: Bool) {
        guard let url = translatable?.url else { return }
        space.sites.change { $0.setNeverTranslates(never, url) }
        if never, isTranslated { showOriginal() }
    }
    func setAlwaysTranslates(_ isAlways: Bool) {
        guard let language = pageLanguage else { return }
        Translations.shared.change { $0.setAlways(isAlways, language) }
        if isAlways, !isTranslated { toggleTranslation() }
    }
    func readsPageLanguage() {
        guard let language = pageLanguage else { return }
        Translations.shared.change { $0.setReads(true, language) }
        showOriginal()
    }

    // MARK: Selected text

    struct SelectedTranslation {
        let text: String
        let source: String
        let target: String
        var result: String?
        var problem: String?
    }

    func pageMenu() -> [NSMenuItem] {
        guard canTranslate else { return [] }
        let title = isTranslated ? say("Show Original") : say("Translate to \(PageLanguage.name(Translations.shared.goal))")
        return [.doing(title) { [weak self] in self?.toggleTranslation() }]
    }

    func translationMenu() -> [NSMenuItem] {
        guard view == .page, store.activePage?.engine is any PageActions, hasMacTranslation || translatingAI != nil else {
            return []
        }
        return [
            .doing(say("Translate to \(PageLanguage.name(Translations.shared.goal))")) { [weak self] in self?.translateSelection()
            }
        ]
    }

    func translateSelection() {
        guard let page = store.activePage, let actions = page.engine as? any PageActions else { return }
        Task {
            let said = try? await actions.run(PageScript.selection, [:])
            let text: String
            if let paper = await (actions as? any PaperPage)?.paper(withText: false) {
                text = paper.marked
            } else {
                text = PageReader.decode(PageReader.Selection.self, said)?.text ?? ""
            }
            guard store.activePage === page, !text.isEmpty else { return }
            let goal = Translations.shared.goal
            guard let source = PageLanguage.of(text) ?? page.itself.language ?? PageLanguage.of(text + " " + text), source != goal
            else { return notify(Notice(text: say("This is in \(PageLanguage.name(goal)) already"), kind: "translation")) }
            withAnimation(motion.fade) {
                selectedTranslation = SelectedTranslation(text: String(text.prefix(6000)), source: source, target: goal)
            }
            if await Translations.shared.state(source, goal) == .missing {
                selectedTranslation?.problem = say("macOS cannot translate \(PageLanguage.name(source)) on this Mac.")
            } else {
                await fillSelection(Translations.shared.makeTranslator(source, goal, ownWindow))
            }
        }
    }

    func translateSelectionWithAI() {
        guard let center, let goal = selectedTranslation?.target else { return }
        selectedTranslation?.problem = nil
        Task { await fillSelection(AITranslator(center: center, target: goal)) }
    }

    private func fillSelection(_ translator: any Translator) async {
        guard let asked = selectedTranslation else { return }
        var lines = asked.text.components(separatedBy: "\n")
        let wanted = lines.indices.filter { lines[$0].contains(where: \.isLetter) }
        do {
            try await translator.translate(wanted.map { lines[$0] }) { lines[wanted[$0]] = $1 }
            guard selectedTranslation?.text == asked.text else { return }
            withAnimation(motion.fade) { selectedTranslation?.result = lines.joined(separator: "\n") }
        } catch {
            guard selectedTranslation?.text == asked.text else { return }
            selectedTranslation?.problem = (error as? any LocalizedError)?.errorDescription ?? say("The translation stopped.")
        }
    }

    func closeSelectedTranslation() { withAnimation(motion.fade) { selectedTranslation = nil } }
}
