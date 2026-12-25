import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine

/// Macros that a routine does without AI. Each works in a tab of its own that no list shows. Before a step that counts
/// it waits, and the person answers on the page itself.
@Observable
final class RoutineMacros {
    @ObservationIgnored private unowned let center: AICenter
    @ObservationIgnored private unowned let host: ProfileAI
    /// By the name of the run in the core.
    private var jobs: [String: MacroRun] = [:]
    private var questions: [String: MacroDesk.Asked] = [:]

    init(center: AICenter, host: ProfileAI) {
        self.center = center
        self.host = host
    }

    // MARK: Its tabs

    private static let mark = "macro:"
    /// What belongs to a run and to no chat.
    static func isRun(_ name: String) -> Bool { name.hasPrefix(mark) }
    static func name(of run: String) -> String { mark + run }
    func has(_ name: String) -> Bool { Self.isRun(name) && jobs[String(name.dropFirst(Self.mark.count))] != nil }

    private func remember() {
        let tabs = jobs.keys.flatMap { id in host.shells.flatMap { $0.store.tabs.tabs(ofTask: Self.name(of: id)) } }
        Routines.rememberTabs(tabs, of: Self.mark + host.id)
    }

    // MARK: Doing one

    /// - Returns: What the macro gives back.
    func run(_ id: String, _ what: RoutineMacro, _ sites: [String]) async throws -> String {
        guard host.hasRoutines, let shell = host.place(), let url = URL(string: what.address) else {
            throw BrowserError.NotPossible(reason: say("The window was closed."))
        }
        let macros = shell.space.macros
        guard let macro = UUID(uuidString: what.id).flatMap({ macros[$0] }), macros.problem(of: macro) == nil else {
            throw BrowserError.NotPossible(reason: say("The macro is gone or not complete."))
        }
        guard !macros.needsAI(macro) else { throw BrowserError.NotPossible(reason: Self.needsAI) }
        // The person said yes to these sites when they saved the routine.
        guard macros.sites(of: macro).allSatisfy(sites.contains), macro.covers(url) else {
            throw BrowserError.NotPossible(reason: say("The macro has other sites now. Open the routine and save it again."))
        }
        do { try await center.hands.keepPace(.page, on: url) { try Task.checkCancellation() } } catch is BrowserError {
            throw BrowserError.NotPossible(reason: say("\(url.siteName) does not want more visits now."))
        }
        let task = Self.name(of: id)
        let tab = shell.store.open(url, activate: false, task: task, from: .pointer)
        var place = shell.macroPlace(for: tab)
        place.task = task
        // It never turns to AI by itself.
        place.think = nil
        place.wake = { [weak self] tab in self?.host.shell(of: tab)?.macroPlace(for: tab).wake(tab) }
        place.ask = { [weak self] question in await self?.ask(question, id) ?? false }
        let run = MacroRun(macro, in: tab, by: .routine, values: what.blanks.filter { !$0.value.isEmpty }, place)
        jobs[id] = run
        remember()
        defer { end(id) }
        do {
            try await run.go()
            return run.given ?? ""
        } catch let stop as MacroStop {
            if stop.kind == .cancelled { throw CancellationError() }
            guard macro.steps.indices.contains(stop.step) else { throw BrowserError.NotPossible(reason: stop.text) }
            let step = macro.steps[stop.step].words(names: macros.name)
            throw BrowserError.NotPossible(
                reason: say("It stopped at step \(stop.step + 1) of \(macro.steps.count), “\(step)”. \(stop.text)"))
        }
    }

    static var needsAI: String {
        say("A step of this macro asks AI. Choose Both, or take that step out of the macro.")
    }

    private func end(_ id: String) {
        answer(id, false)
        jobs[id] = nil
        // One that the person looks at stays.
        for shell in host.shells {
            let left = shell.store.tabs.tabs(ofTask: Self.name(of: id))
            if !left.isEmpty { shell.store.close(left, from: .pointer, remembers: false) }
        }
        remember()
        host.tidyBehind()
    }

    // MARK: A step that counts

    private func ask(_ question: MacroQuestion, _ id: String) async -> Bool {
        guard let run = jobs[id], let engine = center.engine else { return false }
        engine.macroAsks(run: id, question: question.text)
        defer { engine.macroAsks(run: id, question: nil) }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                questions[id] = .init(question: question, tab: run.tab) { done.resume(returning: $0) }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.answer(id, false) }
        }
    }

    private func answer(_ id: String, _ isYes: Bool) { questions.removeValue(forKey: id)?.answer(isYes) }

    func question(on tab: TabID) -> MacroDesk.Asked? { questions.isEmpty ? nil : questions.values.first { $0.tab == tab } }

    /// - Returns: False when it is no question of these.
    func answer(_ question: UUID, _ isYes: Bool) -> Bool {
        guard let id = questions.first(where: { $0.value.id == question })?.key else { return false }
        answer(id, isYes)
        return true
    }

    /// The page with the question, in a window. It is a tab of the person from then on.
    func open(_ name: String) {
        guard has(name), let run = jobs[String(name.dropFirst(Self.mark.count))], host.window() != nil,
            let shell = host.shell(of: run.tab)
        else { return }
        if shell.notice?.kind == Routines.noticeKind { shell.notice = nil }
        shell.store.arrange(from: .pointer) { $0.keep([run.tab]) }
        shell.showPage(ofTask: run.tab, from: .pointer)
        (shell.stage as? NSView)?.window?.makeKeyAndOrderFront(nil)
        remember()
    }

    // MARK: Windows

    /// The person closed the page it works on.
    func closed(_ tab: TabID) {
        for run in jobs.values where run.tab == tab || run.home == tab { run.stop() }
    }

    /// The window closes, or a new one takes over what worked behind.
    func move(from shell: ShellModel, to other: ShellModel?) {
        for (id, run) in jobs {
            let tabs = shell.store.tabs.tabs(ofTask: Self.name(of: id))
            if !tabs.isEmpty, let next = other ?? host.place(), next !== shell {
                center.hands.willMove(tabs, from: shell)
                next.store.take(shell.store.giveAway(tabs), activates: false, keepsTasks: true)
                run.move(to: next.store)
            } else if shell.store.tabs[run.tab] != nil {
                run.stop()
            }
        }
    }
}

extension Macros {
    /// Also in the macros it runs.
    func needsAI(_ macro: Macro, _ level: Int = 0) -> Bool {
        macro.needsAI || level < MacroRules.depth && macro.others.contains { self[$0].map { needsAI($0, level + 1) } == true }
    }
    /// All sites it can go to, with those of the macros it runs.
    func sites(of macro: Macro, _ level: Int = 0) -> [String] {
        var all = macro.sites
        guard level < MacroRules.depth else { return all }
        for other in macro.others.compactMap({ self[$0] }) {
            for site in sites(of: other, level + 1) where !all.contains(site) { all.append(site) }
        }
        return all
    }
    /// Those that a routine can start, by name.
    var forRoutines: [Macro] {
        all.filter { !$0.sites.isEmpty && problem(of: $0) == nil }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

extension RoutineMacro {
    init?(_ macro: Macro, blanks: [String: String] = [:], withAI: Bool) {
        guard let site = macro.sites.first else { return nil }
        let host = site.split(separator: ":").first.map(String.init) ?? site
        // Pages of this Mac have no certificate, and neither has a site that the macro itself opens without one.
        let isPlain = macro.steps.contains {
            if case .open(let address) = $0.act { address.hasPrefix("http://\(site)") } else { false }
        }
        let scheme = isPlain || ["127.0.0.1", "localhost"].contains(host) ? "http" : "https"
        let usual = Dictionary(macro.blanks.map { ($0.name, blanks[$0.name] ?? $0.usual) }) { first, _ in first }
        self.init(
            id: macro.id.uuidString, name: macro.name, address: "\(scheme)://\(site)\(macro.path)", blanks: usual, withAi: withAI)
    }
}

extension RoutinePlan {
    /// Only a macro, so nothing of AI has a part in it.
    var isMacroAlone: Bool { runsMacro.map { !$0.withAi } ?? false }
}
