import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import SwiftUI

/// What a window shows of macros.
@Observable
final class MacroDesk {
    /// Runs that somebody started here.
    var runs: [MacroRun] = []
    var questions: [Asked] = []
    /// The blanks of a macro that is about to begin.
    var asks: Filling?
    var recorder: MacroRecorder?
    /// Goes through a macro one step at a time.
    var trial: MacroTrial?
    var isOpen = false
    /// Macros that found nothing at a step, by the tab. What is done instead may repair them.
    var stuck: [TabID: StuckMacro] = [:]
    /// A change that waits for a yes.
    var repair: MacroRepair?

    struct Asked: Identifiable {
        let question: MacroQuestion
        let tab: TabID
        let answer: (Bool) -> Void
        var id: UUID { question.id }
    }
    struct Filling: Identifiable {
        let id = UUID()
        let macro: Macro
        let tab: TabID
        var values: [String: String]
    }
}

struct StuckMacro {
    let macro: Macro
    let index: Int
    /// What the steps before it found out.
    var values: [String: String] = [:]
    /// What was done instead.
    var did: [MacroAct] = []
    var canBeRepaired = true
}

/// A trial waits before each step.
@Observable
final class MacroTrial {
    let macro: Macro
    fileprivate(set) var step = 0
    /// Why it cannot go on.
    fileprivate(set) var problem: String?
    fileprivate(set) var isDone = false
    fileprivate(set) var isWorking = false
    @ObservationIgnored fileprivate var goOn: CheckedContinuation<Bool, Never>?

    init(_ macro: Macro) { self.macro = macro }

    func next() { answer(true) }
    func end() { answer(false) }
    private func answer(_ goes: Bool) {
        goOn?.resume(returning: goes)
        goOn = nil
    }
}

extension ShellModel {
    var macros: Macros { space.macros }
    private var macroURL: URL? { view == .page ? store.activePage?.url : nil }
    /// Macros need a website.
    var canUseMacros: Bool { macroURL.map { $0.scheme == "https" || $0.scheme == "http" } == true }
    /// The person's macros for the page in view, also those that are off.
    var macrosHere: [Macro] { macros.all.isEmpty ? [] : macros.all.filter { $0.covers(macroURL) } }
    /// The quiet mark in the address bar: something is on for this page.
    var showsMacroMark: Bool { showsMacroMark(nil) }
    /// One that runs shows on its own page when there are several in view.
    func showsMacroMark(_ tab: TabID?) -> Bool {
        !macros.fitting(barPage(tab)?.url).isEmpty
            || macroDesk.runs.contains { !$0.isOver && (tab == nil || $0.tab == tab || $0.home == tab) }
    }
    var showsMacros: Bool { macroDesk.isOpen && canUseMacros }
    var areMacrosPaused: Bool { areMacrosPaused(nil) }
    func areMacrosPaused(_ tab: TabID?) -> Bool { macros.choices.isPaused(barPage(tab)?.url) }

    func openMacros(_ isOpen: Bool) {
        guard macroDesk.isOpen != isOpen else { return }
        withAnimation(motion.fade) { macroDesk.isOpen = isOpen }
    }
    func pauseMacrosHere(_ isPaused: Bool) { if let url = macroURL { macros.change { $0.pause(url, isPaused) } } }

    // MARK: On pages

    func followMacros() {
        store.pageMoved = { [unowned self] in lookForMacros($0, $1) }
        space.macros.changed.listen(self) { [unowned self] in
            for (id, model) in store.models { if let page = model.page { lookForMacros(id, page) } }
        }
    }

    /// Nearly every page has none, and then this is one look at an empty list.
    private func lookForMacros(_ id: TabID, _ page: PageModel) {
        let wanted = page.failure == nil && !page.isAsleep ? macros.waiting(on: page.url) : []
        guard !wanted.isEmpty || page.macros != nil else { return }
        if wanted.isEmpty {
            page.macros?.end()
            page.macros = nil
            return
        }
        let watcher =
            page.macros
            ?? MacroWatcher(id, page, macroPlace(for: id)) { [weak self] macro, stop in self?.macroGaveUp(macro, stop, in: id) }
        page.macros = watcher
        watcher.follow(wanted)
    }

    /// Quietly, and once for each page.
    private func macroGaveUp(_ macro: Macro, _ stop: MacroStop, in tab: TabID) {
        guard store.activeID == tab, view == .page else { return }
        notify(
            Notice(
                text: say("“\(macro.name)” does not work on this page: \(stop.text)"), kind: "macro",
                action: canRepairMacros
                    ? (say("Ask AI"), { [weak self] in self?.askAboutMacro(macro, stop, at: stop.step) })
                    : (say("Edit…"), { [weak self] in self?.editMacro(macro) })))
    }

    func macroPlace(for tab: TabID) -> MacroRun.Place {
        var place = MacroRun.Place(store: store, macros: macros) { [weak self] question in
            guard let self else { return false }
            return await ask(question, in: tab)
        }
        place.wake = { [weak self] in self?.wakeBehind($0) }
        if ai.isOn(.chat), let center { place.think = { try await center.answerOnce($0) } }
        return place
    }

    /// A page has to have a size to work. One that is not in view lies behind everything else in its window.
    private func wakeBehind(_ tab: TabID) {
        guard let view = store.models[tab]?.page?.engine.view, let stage, store.activeID != tab,
            view.superview == nil || view.isHiddenOrHasHiddenAncestor
        else { return }
        let area = stage.pageArea.size
        view.autoresizingMask = []
        view.isHidden = false
        stage.backstage.addSubview(view)
        view.frame = CGRect(
            origin: .zero, size: area.width > 200 && area.height > 200 ? area : CGSize(width: 1200, height: 800))
    }

    // MARK: By hand

    /// - Parameter values: Nil asks for the blanks first.
    func runMacro(_ macro: Macro, values: [String: String]? = nil) {
        guard let tab = store.activeID, canUseMacros else { return }
        if let problem = macros.problem(of: macro) {
            return notify(
                Notice(text: problem.text, kind: "macro", action: (say("Edit…"), { [weak self] in self?.editMacro(macro) })))
        }
        guard macro.covers(macroURL) else {
            return notify(Notice(text: say("“\(macro.name)” works on \(say(oneOf: macro.sites))"), kind: "macro"))
        }
        guard !macroDesk.runs.contains(where: { $0.home == tab && !$0.isOver }) else {
            return notify(Notice(text: say("Another macro is still running on this page"), kind: "macro"))
        }
        if values == nil, !macro.blanks.isEmpty {
            openMacros(false)
            withAnimation(motion.fade) {
                macroDesk.asks = .init(
                    macro: macro, tab: tab, values: Dictionary(macro.blanks.map { ($0.name, $0.usual) }) { a, _ in a })
            }
            return
        }
        store.closeReader(tab)
        let run = MacroRun(macro, in: tab, by: .person, values: values ?? [:], macroPlace(for: tab))
        macroDesk.runs.append(run)
        Task {
            // A short one is over before anybody could read about it.
            let telling = Task {
                try await Task.sleep(for: .seconds(1))
                notify(
                    Notice(
                        text: say("“\(macro.name)” is running"), kind: "macro", lasts: .infinity,
                        action: (say("Stop"), { run.stop() })))
            }
            var end: MacroStop?
            do { try await run.go() } catch { end = error as? MacroStop }
            telling.cancel()
            macroDesk.runs.removeAll { $0 === run }
            tellEnd(of: run, end)
        }
    }

    private func tellEnd(of run: MacroRun, _ end: MacroStop?) {
        let name = run.macro.name
        guard let end else {
            if let given = run.given, !given.isEmpty {
                return notify(
                    Notice(
                        text: String(given.prefix(200)), kind: "macro", lasts: 20,
                        action: (
                            say("Copy"),
                            {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(given, forType: .string)
                            }
                        )))
            }
            return notify(Notice(text: say("“\(name)” is done"), kind: "macro", lasts: 2.5))
        }
        guard end.kind != .cancelled else { return notify(Notice(text: say("“\(name)” was stopped"), kind: "macro", lasts: 2.5)) }
        let text = say("“\(name)” stopped at step \(run.index + 1). \(end.text)")
        let repairs = end.kind == .missing && canRepairMacros
        notify(
            Notice(
                text: text, kind: "macro", lasts: 12,
                action: repairs
                    ? (say("Ask AI"), { [weak self] in self?.askAboutMacro(run.macro, end, at: run.index) })
                    : (say("Edit…"), { [weak self] in self?.editMacro(run.macro) })))
    }

    func answerBlanks(_ goes: Bool) {
        guard let filling = macroDesk.asks else { return }
        withAnimation(motion.fade) { macroDesk.asks = nil }
        if goes, store.activeID == filling.tab { runMacro(filling.macro, values: filling.values) }
    }

    /// - Returns: False when no macro for this page has these keys.
    func pressMacro(_ keys: Shortcut) -> Bool {
        guard !macros.all.isEmpty,
            let macro = macros.fitting(macroURL).first(where: { $0.keys.flatMap(Shortcut.init(text:)) == keys })
        else { return false }
        runMacro(macro)
        return true
    }

    // MARK: Steps that count

    private func ask(_ question: MacroQuestion, in tab: TabID) async -> Bool {
        let desk = macroDesk
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                withAnimation(motion.fade) {
                    desk.questions.append(.init(question: question, tab: tab) { done.resume(returning: $0) })
                }
                announce(question.text)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.answerMacro(question.id, false) }
        }
    }

    /// Only of the page in view, so nobody answers for one they do not see.
    var macroQuestion: MacroDesk.Asked? {
        guard view == .page, let id = store.activeID else { return nil }
        if let asked = profile.routines?.macros.question(on: id) { return asked }
        return macroDesk.questions.first { asked in
            asked.tab == id || macroDesk.runs.contains { $0.home == asked.tab && $0.tab == id }
        }
    }

    func answerMacro(_ id: UUID, _ isYes: Bool) {
        if withAnimation(motion.fade, { profile.routines?.macros.answer(id, isYes) }) == true { return }
        guard let index = macroDesk.questions.firstIndex(where: { $0.id == id }) else { return }
        let asked = macroDesk.questions[index]
        withAnimation(motion.fade) { _ = macroDesk.questions.remove(at: index) }
        asked.answer(isYes)
    }

    /// The tab or the window goes away.
    func endMacros(of tab: TabID? = nil) {
        for asked in macroDesk.questions where tab == nil || asked.tab == tab { answerMacro(asked.id, false) }
        if let tab { profile.routines?.macros.closed(tab) }
        for run in macroDesk.runs where tab == nil || run.tab == tab || run.home == tab { run.stop() }
        if let recorder = macroDesk.recorder, tab == nil || recorder.tab == tab { stopRecording(keeps: tab != nil) }
        if tab == nil || macroDesk.asks?.tab == tab { macroDesk.asks = nil }
        if tab == nil { macroDesk.trial?.end() }
    }

    // MARK: Trying

    /// One step at a time on the page in view, with a mark on what it means.
    func tryMacro(_ macro: Macro, values: [String: String]) {
        guard let tab = store.activeID, macro.covers(macroURL) else {
            return notify(
                Notice(
                    text: macro.sites.first.map { say("Open a page of \($0) first, then try it") }
                        ?? say("Open a page of its site first, then try it"), kind: "macro"))
        }
        macroDesk.trial?.end()
        let trial = MacroTrial(macro)
        withAnimation(motion.fade) { macroDesk.trial = trial }
        var place = macroPlace(for: tab)
        place.before = { [weak trial] index in
            guard let trial else { return false }
            trial.step = index
            trial.isWorking = false
            let goes = await withCheckedContinuation { trial.goOn = $0 }
            trial.isWorking = goes
            return goes
        }
        let run = MacroRun(macro, in: tab, by: .person, values: values, place)
        macroDesk.runs.append(run)
        Task {
            var end: MacroStop?
            do { try await run.go() } catch { end = error as? MacroStop }
            macroDesk.runs.removeAll { $0 === run }
            trial.isWorking = false
            if end?.kind == .cancelled { return closeTrial(trial) }
            trial.problem = end?.text
            trial.isDone = end == nil
        }
    }

    func closeTrial(_ trial: MacroTrial) {
        trial.end()
        guard macroDesk.trial === trial else { return }
        withAnimation(motion.fade) { macroDesk.trial = nil }
    }

    // MARK: Making one

    func editMacro(_ macro: Macro) {
        openMacros(false)
        openSettings(.macros)
        macros.draft = .init(macro: macro, isNew: macros[macro.id] == nil)
    }

    func newMacro() {
        let sites = macroURL.map { [$0.siteName] } ?? []
        openMacros(false)
        openSettings(.macros)
        macros.draft = .init(macro: Macro(name: "", sites: sites), isNew: true)
    }

    /// For the menu of the page, while the pointer is still where it was.
    func macroMenu() -> [NSMenuItem] {
        guard canUseMacros, !space.isPrivate, let page = store.activePage?.engine as? any PageActions & PageEngine,
            let window = page.view.window
        else { return [] }
        let point = page.view.convert(window.mouseLocationOutsideOfEventStream, from: nil), zoom = max(page.zoom, 0.1)
        let place = CGPoint(x: point.x / zoom, y: (page.view.isFlipped ? point.y : page.view.bounds.height - point.y) / zoom)
        return [.doing(say("Click This Whenever It Appears")) { [weak self] in self?.clickAlways(at: place, page) }]
    }

    private func clickAlways(at point: CGPoint, _ page: any PageActions & PageEngine) {
        Task {
            guard let there = await PageReader.target(at: point, page), let target = there.target, let facts = there.facts,
                target.role != "other", let url = page.documentURL
            else {
                return notify(Notice(text: say("There is nothing to press here"), kind: "macro"))
            }
            let site = url.siteName
            let tab = TabFacts(id: "here", url: url.absoluteString, title: "", signedIn: true, private: false)
            let answer = checkMacroStep(
                action: .click(tab: "here", element: facts.id), facts: Facts(tab: tab, elements: [facts], targetSignedIn: true),
                starter: .itself, sites: [site])
            var macro = Macro(
                name: say("Press \(target.title.prefix(40))"), sites: [site], trigger: .appears,
                steps: [MacroStep(.click(target))])
            guard answer == .free, !target.isEmpty else {
                // By hand it can still be done, and asks then.
                macro.trigger = .byHand
                return notify(
                    Notice(
                        text:
                            say(
                                "Selancar never presses “\(target.title.prefix(40))” by itself, because it may do something that counts"
                            ),
                        kind: "macro", action: (say("Run It by Hand"), { [weak self] in self?.editMacro(macro) })))
            }
            macros.save(macro, isOn: true)
            notify(
                Notice(
                    text: say("“\(target.title.prefix(40))” is pressed on \(site) whenever it appears"), kind: "macro", lasts: 8,
                    action: (say("Undo"), { [weak self] in _ = self?.macros.remove(macro) }),
                    other: (say("Edit…"), { [weak self] in self?.editMacro(macro) })))
        }
    }

    // MARK: Recording

    var canRecord: Bool { canUseMacros && macroDesk.recorder == nil && !space.isPrivate }

    func startRecording() {
        guard canRecord, let tab = store.activeID, let recorder = MacroRecorder(tab, in: store) else { return }
        openMacros(false)
        store.closeReader(tab)
        withAnimation(motion.fade) { macroDesk.recorder = recorder }
        recorder.start()
        announce(say("Recording a macro"))
    }

    /// - Parameter keeps: Opens what was recorded, to read it, change it and save it.
    func stopRecording(keeps: Bool) {
        guard let recorder = macroDesk.recorder else { return }
        withAnimation(motion.fade) { macroDesk.recorder = nil }
        recorder.stop()
        guard keeps else { return }
        guard !recorder.maker.steps.isEmpty else { return notify(Notice(text: say("Nothing was recorded"), kind: "macro")) }
        openSettings(.macros)
        macros.draft = .init(
            macro: recorder.maker.macro(), isNew: true,
            note: recorder.maker.leftSomethingOut
                ? say("A password, card or code was typed. It is not in the list, and no macro ever types one.") : nil)
    }

    // MARK: With AI

    /// Saved only after a yes.
    func offer(_ repair: MacroRepair) {
        withAnimation(motion.fade) { macroDesk.repair = repair }
        announce(say("Repair the macro \(repair.old.name)?"))
        guard view != .page else { return }
        notify(
            Notice(
                text: say("“\(repair.old.name)” can be repaired"), kind: "macro", lasts: 20,
                action: (
                    say("See the Change"),
                    { [weak self] in
                        self?.answer(repair, saves: false)
                        self?.edit(repair)
                    }
                )))
    }
    private func edit(_ repair: MacroRepair) {
        editMacro(repair.new)
        macros.draft?.note =
            say("Step \(repair.index + 1) was “\(repair.before)” and is “\(repair.after)” now. It changes when you save it.")
    }
    var macroRepair: MacroRepair? { view == .page ? macroDesk.repair : nil }

    func answer(_ repair: MacroRepair, saves: Bool) {
        withAnimation(motion.fade) { macroDesk.repair = nil }
        // Changed by hand meanwhile: that wins.
        guard saves, macros[repair.old.id] == repair.old else { return }
        macros.save(repair.new)
        notify(
            Notice(
                text: say("“\(repair.old.name)” is repaired"), kind: "macro",
                action: (say("Undo"), { [weak self] in self?.macros.save(repair.old) })))
    }

    /// AI did the same steps some times. It is offered once, and is nothing before the person read and saved it.
    func offer(_ macro: Macro) {
        notify(
            Notice(
                text: say("AI did these \(macro.steps.count) steps \(MacroHabits.enough) times. They can be a macro"),
                kind: "macro",
                lasts: 25,
                action: (
                    say("See the Steps"),
                    { [weak self] in
                        self?.editMacro(macro)
                        self?.macros.draft?.note =
                            say(
                                "AI did these steps for you. As a macro they run without AI. Read them, and save them if they are right."
                            )
                    }
                ), other: (say("Not for This"), {})))
    }

    /// It begins with the macro alone, which needs no AI.
    func makeRoutine(of macro: Macro) {
        guard let routines = profile.routinesForMacros(), let what = RoutineMacro(macro, withAI: false) else { return }
        var plan = Routines.empty
        (plan.title, plan.sites, plan.mayAct, plan.runsMacro) = (macro.name, macros.sites(of: macro), true, what)
        showRoutines()
        routines.draft = RoutineDraft(plan: plan)
    }

    var canRepairMacros: Bool { ai.isOn(.chat) && center != nil && !space.isPrivate }

    /// The person asks, so the chat gets the page in view and what the step looked for.
    func askAboutMacro(_ macro: Macro, _ stop: MacroStop, at index: Int) {
        if let tab = store.activeID { macroDesk.stuck[tab] = StuckMacro(macro: macro, index: index) }
        let step = macro.steps.indices.contains(index) ? macro.steps[index].words(names: macros.name) : ""
        ask(
            say(
                "The macro “\(macro.name)” stopped at step \(index + 1), “\(step)”: \(stop.text) Look at this page and do only that step for me."
            )
        )
    }
}

extension PageReader {
    struct Pointed: Decodable {
        var state: String
        var target: MacroTarget?
        var element: Element?
        var facts: ElementFacts? { element?.facts }
        enum CodingKeys: String, CodingKey { case state, target, element = "facts" }
    }

    static func target(at point: CGPoint, _ page: any PageActions) async -> Pointed? {
        decode(Pointed.self, try? await page.run(PageScript.targetAt, ["x": point.x, "y": point.y]))
    }
}
