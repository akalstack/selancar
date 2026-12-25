import AppKit
import SelancarAI
import SelancarCore
import SwiftUI

/// A plan that is open to be changed. Nothing of it counts before the person saves it.
struct RoutineDraft: Identifiable {
    let id = UUID()
    /// Nil for a new one.
    var routine: String?
    var plan: RoutinePlan
    /// The sentence it begins with, which an AI may still have to read.
    var sentence = ""
}

/// The routines the person made. The core keeps the time, runs them and holds them to their limits.
@Observable
final class Routines {
    @ObservationIgnored private unowned let center: AICenter
    @ObservationIgnored private unowned let host: ProfileAI
    /// Newest first.
    private(set) var all: [RoutineInfo] = []
    private(set) var hasRead = false
    var chosenID: String?
    var draft: RoutineDraft? { didSet { if draft == nil { followMacros() } } }
    /// Runs those that need no AI.
    @ObservationIgnored private(set) var macros: RoutineMacros!
    /// Why the last click did not work, below the routine it was about.
    var problem: (id: String, text: String)?
    @ObservationIgnored private var reading: Task<Void, Never>?
    /// While a run works, macOS must not slow Selancar down.
    @ObservationIgnored private var activity: (any NSObjectProtocol)?
    @ObservationIgnored private var clocks: [(NotificationCenter, any NSObjectProtocol)] = []

    init(center: AICenter, host: ProfileAI) {
        self.center = center
        self.host = host
        macros = RoutineMacros(center: center, host: host)
        let mac = NSWorkspace.shared.notificationCenter, app = NotificationCenter.default
        // After waking up, the network needs a moment.
        listen(mac, NSWorkspace.didWakeNotification, after: 10)
        listen(app, .NSSystemClockDidChange)
        listen(app, .NSSystemTimeZoneDidChange)
    }

    private func listen(_ center: NotificationCenter, _ name: Notification.Name, after delay: Double = 0) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
                self?.lookAtClock()
            }
        }
        clocks.append((center, token))
    }

    private func lookAtClock() {
        TimeZone.ReferenceType.resetSystemTimeZone()
        center.engine?.lookAtClock(zone: TimeZone.current.identifier)
    }

    func close() {
        for (center, token) in clocks { center.removeObserver(token) }
        clocks = []
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    /// All of them, in every profile, from the icon in the menu bar.
    var arePaused: Bool { center.shared.settings?.routinesPaused ?? false }
    func resume() { center.shared.changeSettings { $0.routinesPaused = false } }
    /// What goes on without a window. Nil in a private window and in tests of one alone.
    var background: Background? { host.windows?.background }

    /// The person chose a folder for them.
    var hasNotes: Bool { center.memory.notes != nil }
    /// Those of this profile, by name.
    var skills: [Skill] {
        center.shared.skills.all.filter { !$0.offIn.contains(host.id) }
            .sorted { $0.skill.title.localizedStandardCompare($1.skill.title) == .orderedAscending }
    }
    func skill(of plan: RoutinePlan) -> Skill? { center.shared.skills[plan.skill] }

    subscript(id: String) -> RoutineInfo? { all.first { $0.routine.id == id } }
    var chosen: RoutineInfo? { chosenID.flatMap { self[$0] } ?? all.first }

    // MARK: Hearing

    func read(_ engine: Engine) async {
        guard let next = try? await engine.routines() else { return }
        let sorted = Array(next.reversed())
        if all != sorted { all = sorted }
        hasRead = true
        followMacros()
        let isBusy = all.contains { $0.isRunning }
        if isBusy, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: say("A routine is running"))
        } else if !isBusy, let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
    }

    /// Those with only a macro stay while AI is off, and only then something of this stays with them.
    private func followMacros() {
        guard hasRead, draft == nil else { return }
        host.keepMacroRoutines(all.contains { $0.routine.plan.isMacroAlone })
    }
    /// Whether AI may do routines now.
    var hasAI: Bool { host.ai.isOn(.routines) }
    /// Why this one waits although it is on.
    func restsBecause(_ plan: RoutinePlan) -> String? {
        if plan.isMacroAlone || hasAI { return nil }
        return host.ai.isOn(.chat) ? say("Paused, because routines with AI are turned off") : say("Paused, because AI is off")
    }

    /// Read again, once for everything that came meanwhile.
    private func readAgain() {
        guard reading == nil else { return }
        reading = Task { [host, center] in
            defer { keep(host, center) }
            try? await Task.sleep(for: .milliseconds(30))
            reading = nil
            if let engine = center.engine { await read(engine) }
        }
    }

    func hear(_ news: [RoutineNews]) {
        readAgain()
        for one in news {
            switch one {
            case .changed: break
            case .needsYou(let id, let chat, let title, _):
                let run = self[id]?.runs.first { $0.state == .running }.map { RoutineMacros.name(of: $0.id) }
                tell(title, say("It waits for your answer"), chat ?? run, say("Answer"))
            case .ended(let id, let chat, let title, let state, let result):
                switch state {
                // A reminder has no chat, and its words are the person's own.
                case .done where self[id]?.routine.plan.justRemind == true: tell(say("Reminder"), result, nil, say("Show"))
                case .done: tell(title, say("It is done"), chat, say("Show"))
                case .failed: tell(title, say("It could not finish"), chat, say("Show"))
                case .interrupted: tell(title, say("It was cut off"), chat, say("Show"))
                case .stopped, .waiting, .running: break
                }
            case .paused(_, let title, _):
                tell(title, say("It was turned off because it failed again and again"), nil, say("Show"))
            }
        }
    }

    /// In front, a short line in the window. Elsewhere, a notification of macOS.
    private func tell(_ title: String, _ text: String, _ chat: String?, _ button: String) {
        News.tell(title, text, chat: chat)
        guard NSApp.isActive || LaunchOptions.usesScratch else { return }
        if let chat, let id = host.chats?.core?.app(chat), host.chats?.isLookedAt(id) == true { return }
        let name = title.count > 40 ? title.prefix(39) + "…" : title
        host.notify(
            Notice(
                text: "\(name): \(text.prefix(1).lowercased() + text.dropFirst())", kind: Self.noticeKind,
                action: (
                    button,
                    { [weak host] in
                        guard let shell = host?.window() else { return }
                        if let chat { shell.openRun(chat) } else { shell.showRoutines() }
                    }
                )))
    }

    static let noticeKind = "routine"

    // MARK: Tabs of a run

    private static let tabsKey = "routineTabs"
    /// From the last time, when it ended in the middle of a run. Read before anything new is written.
    private static var leftovers = Set(Preferences.load(tabsKey, [String]()).compactMap(TabID.init(text:)))
    private static var tabs: [String: [TabID]] = [:]

    static func rememberTabs(_ ids: [TabID], of profile: String) {
        tabs[profile] = ids
        Preferences.save((tabs.values.flatMap { $0 } + leftovers).map(\.text), tabsKey)
    }

    /// After a crash in the middle of a run its tabs are still there.
    static func closeLeftovers(in shell: ShellModel) {
        guard !leftovers.isEmpty, !shell.space.isPrivate else { return }
        let left = leftovers.filter { shell.store.tabs[$0] != nil }
        guard !left.isEmpty else { return }
        leftovers.subtract(left)
        shell.store.close(
            left.filter { shell.store.tabs[$0]?.isPinned == false && shell.store.tabs.activeID != $0 }, from: .pointer,
            remembers: false)
        Preferences.save((tabs.values.flatMap { $0 } + leftovers).map(\.text), tabsKey)
    }

    // MARK: What the person does

    private func run(_ id: String, _ body: @escaping (Engine) async throws -> Void) {
        problem = nil
        Task { [host, center] in
            defer { keep(host, center) }
            do {
                let engine = try await center.open()
                try await body(engine)
                await read(engine)
            } catch { problem = (id, AICenter.words(error)) }
        }
    }

    func start(_ id: String) { run(id) { try await $0.runRoutine(id: id) } }
    func stop(_ id: String) { run(id) { try await $0.stopRoutine(id: id) } }
    func set(_ id: String, isOn: Bool) { run(id) { try await $0.setRoutineOn(id: id, on: isOn) } }
    func remove(_ id: String) {
        if chosenID == id { chosenID = nil }
        run(id) { try await $0.removeRoutine(id: id) }
    }

    /// Saves what is in the editor.
    /// - Returns: What is wrong with it, or nil.
    func save(_ draft: RoutineDraft) async -> String? {
        do {
            let engine = try await center.open()
            if let id = draft.routine {
                try await engine.changeRoutine(id: id, plan: draft.plan)
                chosenID = id
            } else {
                chosenID = try await engine.addRoutine(plan: draft.plan).id
                Task { await News.ask() }
            }
            await read(engine)
            return nil
        } catch { return AICenter.words(error) }
    }

    static let empty = RoutinePlan(
        title: "", task: "", when: .days(days: Data(1...7), at: 9 * 60), sites: [], connectors: [], mayAct: false, ai: nil,
        minutes: 10, runsADay: 4)

    /// Fills in what a sentence says. An AI reads it best. Without one, plain rules do.
    func understand(_ sentence: String) async -> (plan: RoutinePlan, isByAI: Bool)? {
        guard let engine = try? await center.open() else { return nil }
        let guess = engine.guessRoutine(text: sentence)
        guard center.mayAnswer, let answer = try? await center.answerOnce(engine.routineQuestion(text: sentence)),
            var plan = try? engine.readRoutine(answer: answer)
        else { return (guess, false) }
        // An AI may forget a site that stands there plainly.
        plan.sites += guess.sites.filter { !plan.sites.contains($0) }
        return (plan, true)
    }

    // MARK: Macros of the person

    private var library: Macros? { host.front?.space.macros ?? host.space?().macros }
    var ownMacros: [Macro] { library?.forRoutines ?? [] }
    func macro(_ id: String) -> Macro? { UUID(uuidString: id).flatMap { library?[$0] } }
    func needsAI(_ macro: Macro) -> Bool { library?.needsAI(macro) == true }
    func sites(of macro: Macro) -> [String] { library?.sites(of: macro) ?? macro.sites }

    func name(ofConnector id: String) -> String? { center.connectors[id]?.name }
    func name(of ai: AiChoice?) -> String { (ai ?? center.choice(for: .routines)).map(center.name(of:)) ?? say("Your AI") }
    /// The name of the AI whose plan the runs use up. A model by the person's own key or on this Mac has none.
    func countsForPlan(_ plan: RoutinePlan) -> String? {
        guard !plan.isMacroAlone, !plan.justRemind, let ai = plan.ai ?? center.choice(for: .routines), ai.kind != .api else {
            return nil
        }
        return AIModels.provider(of: ai.kind).title
    }
    func whenWords(_ plan: RoutinePlan) -> String {
        let words = center.engine?.routineWords(plan: plan) ?? ""
        // The time as this Mac writes it.
        guard case .days(_, let at) = plan.when, let end = words.range(of: " at ", options: .backwards),
            let time = Calendar.current.date(from: DateComponents(year: 2026, hour: Int(at) / 60, minute: Int(at) % 60))
        else { return words }
        return words[..<end.upperBound] + time.formatted(date: .omitted, time: .shortened)
    }
    func runsAWeek(_ plan: RoutinePlan) -> Int { Int(center.engine?.routineRunsAWeek(plan: plan) ?? 0) }
    var connectors: [Connector] { center.connectors.all }
    var sources: [AISource] { center.sources }
    func choice(for source: AISource) -> AiChoice { center.choice(for: source) }
    func look() async { if hasAI, !center.hasLooked { await center.look() } }
}

extension RoutineInfo {
    var isRunning: Bool { runs.contains { $0.state == .running } }
    var isWaiting: Bool { runs.contains { $0.state == .waiting } }

    /// One short line that says how it is, and changes in place.
    func status(needsAnswer: Bool, isPaused: Bool = false, rests: String? = nil) -> String {
        if isRunning { return needsAnswer ? say("Waits for your answer") : say("Running…") }
        if isWaiting { return say("Waits for another run to end") }
        if let reason = routine.pausedBecause { return say("Turned off: \(reason)") }
        if !routine.on { return say("Off") }
        if let rests { return rests }
        if isPaused, runsByItself { return say("Paused") }
        if let note { return note }
        guard let nextAt else { return say("Runs when you start it") }
        let next = Date(timeIntervalSince1970: TimeInterval(nextAt))
        if case .pageChange = routine.plan.when { return say("Next look \(Self.words(next))") }
        return say("Next \(Self.words(next))")
    }

    static func words(_ date: Date, now: Date = .now) -> String {
        let calendar = Calendar.current, time = date.formatted(date: .omitted, time: .shortened)
        if date <= now.addingTimeInterval(30), date > now.addingTimeInterval(-60) { return say("now") }
        if calendar.isDate(date, inSameDayAs: now) { return say("today at \(time)") }
        if let day = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: day) {
            return say("tomorrow at \(time)")
        }
        if let day = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: day) {
            return say("yesterday at \(time)")
        }
        if date > now, date < now.addingTimeInterval(6 * 86400) {
            return say("\(date.formatted(.dateTime.weekday(.wide))) at \(time)")
        }
        return say("\(date.formatted(date: .abbreviated, time: .omitted)) at \(time)")
    }
}

extension Run {
    var words: String {
        switch state {
        case .waiting: say("Waits for another run to end")
        case .running: say("Running…")
        case .done: result.isEmpty ? say("Done") : Self.plain(result)
        case .stopped: say("Stopped by you")
        case .failed(let reason): reason
        // How far a macro came is not known.
        case .interrupted where chat == nil: say("Cut off when Selancar closed. It was not run again by itself.")
        case .interrupted:
            say("Cut off when Selancar closed, after it had already done something. It was not run again by itself.")
        }
    }

    /// Without the signs of Markdown.
    private static func plain(_ text: String) -> String {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            .map { String($0.characters) } ?? text
    }

    var whyWords: String? {
        switch why {
        case .click: say("Started by you")
        case .time: nil
        case .late: say("Caught up")
        case .pageChanged: say("The page changed")
        }
    }

    var start: Date { Date(timeIntervalSince1970: TimeInterval(startedAt)) }
}

extension ShellModel {
    /// A private window forgets everything, so there is nothing to do again.
    var hasRoutines: Bool { profile.hasRoutines }

    var canMakeRoutineOfChat: Bool {
        guard let chat, view != .start, chats?.isOfRoutine(chat.id) == false else { return false }
        return !chat.isRunning && chats?.core?.core(chat.id) != nil
    }

    func makeRoutine(from sentence: String) {
        guard hasRoutines, let routines = profile.routines else { return }
        showRoutines()
        routines.draft = RoutineDraft(plan: Routines.empty, sentence: sentence)
    }

    func makeRoutineOfChat() {
        guard hasRoutines, let center, let chat, let core = chats?.core?.core(chat.id) else { return }
        Task {
            guard let plan = try? await center.engine?.routineFromChat(chat: core) else { return }
            showRoutines()
            center.routines.draft = RoutineDraft(plan: plan)
        }
    }

    /// What a run did, in a tab of its own. The tab in view stays as it is.
    func openRun(_ chat: String) {
        if RoutineMacros.isRun(chat) { return profile.routines?.macros.open(chat) ?? () }
        guard let chats, let id = chats.core?.chatOfRun(chat) else { return }
        if notice?.kind == Routines.noticeKind { withAnimation(motion.fade) { notice = nil } }
        (stage as? NSView)?.window?.makeKeyAndOrderFront(nil)
        if !store.tabs.tabs.contains(where: { chats.owners[$0.id] == id }), view != .start || tab?.input.text.isEmpty == false {
            store.openNewTab(from: .pointer)
        }
        openChat(id, from: .pointer)
    }
}
