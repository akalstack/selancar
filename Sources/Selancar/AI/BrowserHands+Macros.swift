import Foundation
import SelancarAI
import SelancarCore
import SelancarEngine

/// AI runs macros of the person. It hears their names, and one call does all steps. What it does itself meanwhile is
/// noted, to repair a step that found nothing and to notice what comes again and again.
extension BrowserHands {
    /// Those that can be started in this tab. One that waits for something starts itself.
    func macros(in tab: TabID) -> [MacroFacts] {
        guard let shell = host.shell(of: tab), shell.canUseMacros else { return [] }
        let macros = shell.space.macros
        let url = (host.model(tab)?.page?.engine as? any PageActions)?.documentURL
        return macros.fitting(url).filter { $0.trigger != .appears && macros.problem(of: $0) == nil }
            .prefix(12).map { MacroFacts($0, macros) }
    }

    func macroFacts(_ id: String, in tab: TabID) -> MacroFacts? { macros(in: tab).first { $0.id == id } }

    func runMacro(
        _ id: String, _ blanks: [String: String], goesOn: Bool, in tab: TabID, _ expected: Facts, _ chat: String
    ) async throws -> Outcome {
        leaveReader(tab)
        let (_, watch) = try await enter(tab, chat)
        guard let shell = host.shell(of: tab), let macro = UUID(uuidString: id).flatMap({ shell.space.macros[$0] }) else {
            throw BrowserError.NotFound(what: "this macro")
        }
        // The yes was for the steps as they were then.
        guard expected.personMacro == MacroFacts(macro, shell.space.macros) else { throw BrowserError.PageChanged }
        var first = 0, values = blanks
        if goesOn {
            guard let stuck = shell.macroDesk.stuck[tab], stuck.macro == macro else {
                throw BrowserError.NotPossible(reason: "This macro did not stop here before. Run it from the start.")
            }
            first = stuck.index + 1
            values = stuck.values.merging(blanks) { _, new in new }
            offerRepair(in: tab)
        }
        shell.macroDesk.stuck[tab] = nil
        change(chat) { $0.trail = nil }

        var signedIn = expected.tab?.signedIn ?? true
        var place = shell.macroPlace(for: tab)
        place.wake = { _ in }
        let may: (BrowserAction, Facts) async -> String? = { [weak self] action, _ in
            guard let self, let engine = center.engine else { return "AI was turned off." }
            do {
                try check(chat, tab)
                // Asked again, since a card also shows what would be sent or bought.
                let facts = try await facts(chat, action)
                signedIn = signedIn || facts.tab?.signedIn != false
                if let no = await engine.macroStepMay(chat: chat, action: action, facts: facts) { return no }
                try check(chat, tab)
                let now = try await self.facts(chat, action)
                let isSame =
                    now.elements.map(\.draft) == facts.elements.map(\.draft)
                    && now.elements.map(\.purchase) == facts.elements.map(\.purchase)
                return isSame ? nil : "The page changed after the person allowed it, so nothing was done."
            } catch { return "The page changed, or the person took over." }
        }
        let run = MacroRun(macro, in: tab, by: .ai(may: may), values: values, from: first, place)
        var stop: MacroStop?
        do {
            try await run.go()
        } catch let end as MacroStop { stop = end }
        try check(chat, tab)
        watch.allowed = []
        if let engine = host.model(tab)?.page?.engine as? any PageActions { engine.guardian = watch }
        var outcome = try await outcome(tab, watch)
        // Something could have been read on a page before this one.
        if signedIn { outcome.tab?.signedIn = true }
        if let given = run.given, !given.isEmpty { outcome.page = [.text(text: String(given.prefix(20_000)))] }
        guard let stop else { return outcome }
        let number = run.index + 1, count = macro.steps.count
        guard stop.kind == .missing, macro.steps.indices.contains(run.index) else {
            throw BrowserError.NotPossible(reason: "The macro stopped at step \(number) of \(count). \(stop.text)")
        }
        shell.macroDesk.stuck[tab] = StuckMacro(macro: macro, index: run.index, values: run.values)
        let step = macro.steps[run.index].words(names: shell.space.macros.name)
        outcome.note =
            "The macro stopped at step \(number) of \(count), “\(step)”. \(stop.text) Steps before it are done, so do not repeat them. "
            + (number < count
                ? "Look at the page and do only this step yourself, then run the macro again with go_on, which does the rest."
                : "Look at the page and do this last step yourself.")
        return outcome
    }

    // MARK: Noting what AI does

    /// What a step does, in the words a macro would use. Read before the step, because the page can be another one after it.
    func note(_ action: BrowserAction, _ expected: Facts) async -> [MacroHabits.Did]? {
        if case .openAddress = action, let url = expected.targetUrl.flatMap(URL.init(string:)) {
            return [.init(.open(MacroMaker.address(url) ?? ""), on: Macro.site(url.absoluteString))]
        }
        guard let name = Self.tab(of: action), let tab = TabID(text: name), let shell = host.shell(of: tab),
            !shell.space.isPrivate,
            let page = try? page(tab), let url = page.documentURL
        else { return nil }
        let makes: (Int, MacroTarget) -> MacroAct = { place, target in
            switch action {
            case .typeText(_, _, let text, let submit): .type(target, text: text, sends: submit)
            case .fillIn(_, let fields): .type(target, text: fields[place].text, sends: false)
            case .choose(_, _, let option): .choose(target, option: option)
            default: .click(target)
            }
        }
        var all: [MacroHabits.Did] = []
        for (place, facts) in expected.elements.enumerated() {
            guard facts.frameUrl == nil,
                let said = PageReader.decode(NamedTarget.self, try? await page.run(PageScript.targetOf, ["id": Int(facts.id)])),
                let target = said.target, !target.isEmpty, target.role != "other"
            else { return nil }
            let kind = fieldKind(label: facts.label, inputType: facts.inputType, autocomplete: facts.autocomplete)
            guard kind != .secret, said.isPrivate != true else { return nil }
            all.append(.init(makes(place, target), on: url.siteName, isPersonal: kind == .personal))
            // What a repair would look for has to lead to exactly this, now, on the page as it is.
            if shell.macroDesk.stuck[tab] != nil, !(await finds(target, facts.id, on: page)) {
                shell.macroDesk.stuck[tab]?.canBeRepaired = false
            }
        }
        return all
    }

    private struct NamedTarget: Decodable {
        var target: MacroTarget?
        /// A field for something secret, also when only its name in the page's code says so.
        var isPrivate: Bool?
    }
    private struct Located: Decodable {
        var state: String
        var id: UInt64?
        var isSure: Bool?
    }

    private func finds(_ target: MacroTarget, _ element: UInt64, on page: any PageActions) async -> Bool {
        guard let wanted = try? JSONEncoder().encode(target) else { return false }
        let json = try? await page.run(PageScript.locate, ["target": String(decoding: wanted, as: UTF8.self)])
        guard let found = PageReader.decode(Located.self, json) else { return false }
        return found.state == "name" && found.isSure == true && found.id == element
    }

    private static func tab(of action: BrowserAction) -> String? {
        switch action {
        case .click(let tab, _), .typeText(let tab, _, _, _), .choose(let tab, _, _), .fillIn(let tab, _): tab
        default: nil
        }
    }

    /// The step worked.
    func keep(_ did: [MacroHabits.Did]?, of action: BrowserAction, _ chat: String) {
        switch action {
        case .openAddress, .click, .typeText, .choose, .fillIn: break
        // A task with these is not a list of steps that a macro could do.
        case .upload, .useOffer, .goBack, .search: return change(chat) { $0.trail = nil }
        default: return
        }
        // One that cannot be described makes the whole list useless.
        guard let did else { return change(chat) { $0.trail = nil } }
        change(chat) { $0.trail? += did }
        if let tab = Self.tab(of: action).flatMap(TabID.init(text:)) {
            host.shell(of: tab)?.macroDesk.stuck[tab]?.did += did.map(\.act)
        }
    }

    /// A step that found nothing was done in another way. The person sees the old and the new one.
    func offerRepair(in tab: TabID) {
        guard let shell = host.shell(of: tab), let stuck = shell.macroDesk.stuck.removeValue(forKey: tab),
            stuck.canBeRepaired, shell.space.macros[stuck.macro.id] == stuck.macro,
            let repair = MacroRepair(stuck.macro, at: stuck.index, did: stuck.did),
            shell.space.macros.problem(of: repair.new) == nil
        else { return }
        shell.offer(repair)
    }

    /// The task is over: what it did may repair a macro, or be one.
    func offerMacros(after chat: String) {
        guard let work = works[chat] else { return }
        for tab in work.touched { offerRepair(in: tab) }
        guard let trail = work.trail, let shell = shell(for: chat), !shell.space.isPrivate else { return }
        change(chat) { $0.trail = nil }
        let name = chats?.core?.title(of: chat) ?? ""
        guard let macro = shell.space.macros.habits.add(trail, named: name.isEmpty ? say("Repeated steps") : name),
            !shell.space.macros.all.contains(where: { $0.steps.map(\.act) == macro.steps.map(\.act) })
        else { return }
        shell.space.macros.habits.end(trail)
        shell.offer(macro)
    }
}

extension MacroFacts {
    init(_ macro: Macro, _ macros: Macros) {
        self.init(
            id: macro.id.uuidString, name: macro.name, steps: macro.steps.map { $0.words(names: macros.name) },
            blanks: macro.blanks.filter(\.usual.isEmpty).map(\.name))
    }
}
