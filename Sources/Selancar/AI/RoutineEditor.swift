import SelancarAI
import SelancarCore
import SwiftUI

/// Everything about one routine in one sheet. A new one can begin with a sentence.
struct RoutineEditor: View {
    let routines: Routines
    @State private var draft: RoutineDraft
    let close: () -> Void

    @State private var isReading = false
    /// What was made of the sentence.
    @State private var note: String?
    @State private var problem: String?
    @State private var newSite = ""
    @State private var isSaving = false
    @State private var goesOn = false
    /// Comes back when the person tries out what else there is.
    @State private var lastMacro: RoutineMacro?

    init(routines: Routines, draft: RoutineDraft, close: @escaping () -> Void) {
        self.routines = routines
        self.close = close
        var draft = draft
        // Without AI there is only one thing it can do.
        if !routines.hasAI, draft.plan.runsMacro == nil, let first = routines.ownMacros.first {
            draft.plan.runsMacro = RoutineMacro(first, withAI: false)
        }
        _draft = State(initialValue: draft)
    }

    private var plan: RoutinePlan { draft.plan }

    var body: some View {
        SheetForm(title: draft.routine == nil ? say("New routine") : say("Change the routine"), width: 560, height: 640) {
            Group {
                if draft.routine == nil, plan.runsMacro == nil, routines.hasAI { sentence }
                Section {
                    if asksWhatRuns {
                        SettingPicker(say("What runs"), selection: work, isSideBySide: true) {
                            Text(say("Macro")).tag(Work.macro)
                            Text(say("AI")).tag(Work.ai)
                            Text(say("Both")).tag(Work.both)
                        }
                    }
                    SettingField(say("Name"), text: $draft.plan.title, prompt: say("Morning news"), width: 330)
                    if !plan.isMacroAlone {
                        SettingField(
                            say("Task"), text: $draft.plan.task,
                            prompt: plan.justRemind
                                ? say("What you want to be reminded of")
                                : plan.skill == nil ? say("What AI should do each time") : say("Anything else, if you like"),
                            width: 330, lines: 2...8
                        )
                        if !plan.justRemind, !routines.skills.isEmpty || plan.skill != nil {
                            SettingPicker(say("Skill"), selection: skill) {
                                Text(say("None")).tag(nil as String?)
                                ForEach(routines.skills, id: \.id) { Text($0.skill.title).tag($0.id as String?) }
                                if let id = plan.skill, !routines.skills.contains(where: { $0.id == id }) {
                                    Text(routines.skill(of: plan)?.skill.title ?? say("A skill that was removed")).tag(
                                        id as String?)
                                }
                            }
                        }
                    }
                }
                if plan.runsMacro != nil { macro }
                when
                if asksToGoOn { question }
                // A reminder is only words and a time.
                if plan.isMacroAlone {
                    limits
                } else if !plan.justRemind {
                    sites
                    if routines.hasNotes || plan.notes { notes }
                    if !routines.connectors.isEmpty { connectors }
                    limits
                }
            }
            // It stays where it is and only pales, so nothing jumps when the fields are filled in.
            .disabled(isSaving).opacity(isReading ? 0.55 : 1).animation(.easeOut(duration: 0.15), value: isReading)
        } buttons: {
            Text(problem ?? macroProblem ?? often ?? "").words(12).foregroundStyle(
                problem == nil && macroProblem == nil ? Theme.quiet : Theme.warning
            )
            .fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
            .accessibilityIdentifier("routine.note")
            Spacer(minLength: 8)
            Button(say("Cancel"), action: close).keyboardShortcut(.cancelAction)
            Button(draft.routine == nil ? say("Add Routine") : say("Save"), action: save).buttonStyle(.main).keyboardShortcut(
                .defaultAction
            )
            .disabled(isSaving || isReading || !isComplete)
        }
        .task {
            if !draft.sentence.isEmpty { await read() }
            await routines.look()
        }
    }

    private var isComplete: Bool {
        plan.runsMacro != nil ? macroProblem == nil : plan.skill != nil || !plan.task.trimmed.isEmpty
    }

    // MARK: What runs

    private enum Work { case macro, ai, both }
    /// Without a macro there is nothing to choose, and without AI only a macro.
    private var asksWhatRuns: Bool {
        routines.hasAI && !plan.justRemind && (plan.runsMacro != nil || !routines.ownMacros.isEmpty)
    }

    private var work: Binding<Work> {
        Binding {
            plan.runsMacro.map { $0.withAi ? .both : .macro } ?? .ai
        } set: { work in
            guard work != .ai else {
                lastMacro = plan.runsMacro ?? lastMacro
                return draft.plan.runsMacro = nil
            }
            if plan.runsMacro == nil {
                if let lastMacro {
                    draft.plan.runsMacro = lastMacro
                } else if let first = routines.ownMacros.first {
                    choose(first)
                }
            }
            draft.plan.runsMacro?.withAi = work == .both
        }
    }

    private func choose(_ macro: Macro) {
        let old = plan.runsMacro, before = chosenMacro
        guard let what = RoutineMacro(macro, blanks: old?.blanks ?? [:], withAI: old?.withAi ?? false) else { return }
        draft.plan.runsMacro = what
        if plan.title.trimmed.isEmpty || plan.title == before?.name { draft.plan.title = macro.name }
        for site in routines.sites(of: macro) where !plan.sites.contains(site) { draft.plan.sites.append(site) }
        draft.plan.mayAct = true
    }

    private var chosenMacro: Macro? { plan.runsMacro.flatMap { routines.macro($0.id) } }

    /// Why it could not run, said before it is saved.
    private var macroProblem: String? {
        guard let what = plan.runsMacro else { return nil }
        guard let macro = chosenMacro else { return say("This macro is not there any more. Choose another one.") }
        if !what.withAi, routines.needsAI(macro) { return RoutineMacros.needsAI }
        return macro.blanks.first { (what.blanks[$0.name] ?? "").trimmed.isEmpty }.map { say("Fill in “\($0.name)”.") }
    }

    private var macro: some View {
        Section {
            SettingPicker(
                say("Macro"),
                selection: Binding {
                    plan.runsMacro?.id ?? ""
                } set: { id in
                    if let macro = routines.macro(id) { choose(macro) }
                }
            ) {
                ForEach(routines.ownMacros) { Text($0.name).tag($0.id.uuidString) }
                if let what = plan.runsMacro, !routines.ownMacros.contains(where: { $0.id.uuidString == what.id }) {
                    Text(what.name).tag(what.id)
                }
            }
            ForEach(chosenMacro?.blanks ?? [], id: \.name) { blank in
                SettingField(
                    blank.name,
                    text: Binding {
                        plan.runsMacro?.blanks[blank.name] ?? ""
                    } set: {
                        draft.plan.runsMacro?.blanks[blank.name] = $0
                    }, prompt: "", width: 330)
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if plan.isMacroAlone, let macro = chosenMacro {
                    Text(
                        say(
                            "No AI is asked, and it also runs while AI is off. It only opens \(say(all: routines.sites(of: macro)))."
                        ))
                    Text(say("Buying, sending, posting and deleting wait for you. It never signs in."))
                } else {
                    Text(say("AI runs the macro first, and then does the task."))
                }
            }
            .modifier(SettingsFooter())
        }
    }

    // MARK: A sentence

    private var sentence: some View {
        Section {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                PromptField(
                    say("Describe it"), text: $draft.sentence, prompt: say("Every weekday at 9, tell me what is new on…"),
                    axis: .vertical
                )
                .labelsHidden().multilineTextAlignment(.leading).lineLimit(1...4).accessibilityIdentifier("routine.sentence")
                Button(say("Fill In")) { Task { await read() } }
                    .disabled(isReading || draft.sentence.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: {
            Text(say("Describe it"))
        } footer: {
            Text(isReading ? say("Reading your words…") : note ?? say("Or fill in the fields yourself.")).modifier(
                SettingsFooter()
            )
            .contentTransition(.opacity)
        }
    }

    private func read() async {
        isReading = true
        defer { isReading = false }
        guard let (found, isByAI) = await routines.understand(draft.sentence), !Task.isCancelled else { return }
        let old = draft.plan
        draft.plan = found
        // What a sentence does not decide stays as it was chosen.
        (draft.plan.connectors, draft.plan.ai, draft.plan.mayAct, draft.plan.skill) = (
            old.connectors, old.ai, old.mayAct, old.skill
        )
        note = isByAI ? say("Check what was filled in below.") : say("Filled in without AI. Check what is below.")
    }

    /// Its sites are added, since it cannot work without them. The person sees them below, and may take them out.
    private var skill: Binding<String?> {
        Binding {
            plan.skill
        } set: { id in
            draft.plan.skill = id
            guard let skill = routines.skill(of: draft.plan)?.skill else { return }
            for site in skill.sites where !plan.sites.contains(site) { draft.plan.sites.append(site) }
            if plan.title.trimmed.isEmpty { draft.plan.title = skill.title }
        }
    }

    // MARK: When

    private enum Kind: CaseIterable {
        case click, once, days, every, pageChange
        var title: String {
            switch self {
            case .click: say("Only when I start it")
            case .once: say("Once")
            case .days: say("At a time")
            case .every: say("Again and again")
            case .pageChange: say("When a page changes")
            }
        }
    }

    private var kind: Binding<Kind> {
        Binding {
            switch plan.when {
            case .click: .click
            case .once: .once
            case .days: .days
            case .every: .every
            case .pageChange: .pageChange
            }
        } set: { next in
            if next != .once { draft.plan.justRemind = false }
            draft.plan.when =
                switch next {
                case .click: .click
                case .once: .once(at: UInt64(Self.nextHour.timeIntervalSince1970))
                case .days: .days(days: Data(1...7), at: 9 * 60)
                case .every: .every(minutes: 120)
                case .pageChange:
                    .pageChange(url: plan.sites.first.map { "https://\($0)" } ?? "", minutes: 60, words: "")
                }
        }
    }

    private var when: some View {
        Section {
            SettingPicker(say("Runs"), selection: kind) { ForEach(Kind.allCases, id: \.self) { Text($0.title).tag($0) } }
            switch plan.when {
            case .click: EmptyView()
            case .once(let at):
                LabeledContent(say("Time")) {
                    DatePicker(
                        say("Time"),
                        selection: Binding {
                            Date(timeIntervalSince1970: TimeInterval(at))
                        } set: {
                            draft.plan.when = .once(at: UInt64(max(0, $0.timeIntervalSince1970)))
                        }, in: Date.now..., displayedComponents: [.date, .hourAndMinute]
                    ).labelsHidden()
                }
                SwitchRow(
                    title: say("Only remind me"), detail: say("You get a notification, and AI does nothing"),
                    isOn: plan.justRemind
                ) { draft.plan.justRemind = $0 }
            case .days(let days, let at):
                LabeledContent(say("Days")) { DayPicker(days: days) { draft.plan.when = .days(days: $0, at: at) } }
                LabeledContent(say("Time")) {
                    DatePicker(
                        say("Time"),
                        selection: Binding {
                            Calendar.current.date(bySettingHour: Int(at) / 60, minute: Int(at) % 60, second: 0, of: Self.someDay)
                                ?? Self.someDay
                        } set: { date in
                            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                            draft.plan.when = .days(days: days, at: UInt16((parts.hour ?? 9) * 60 + (parts.minute ?? 0)))
                        }, displayedComponents: .hourAndMinute
                    ).labelsHidden()
                }
            case .every(let minutes): pause(say("Every"), minutes) { draft.plan.when = .every(minutes: $0) }
            case .pageChange(let url, let minutes, let words):
                SettingField(
                    say("Page"),
                    text: Binding {
                        url
                    } set: {
                        draft.plan.when = .pageChange(url: $0, minutes: minutes, words: words)
                    },
                    prompt: "https://…", width: 330)
                SettingField(
                    say("Only with these words"),
                    text: Binding {
                        words
                    } set: {
                        draft.plan.when = .pageChange(url: url, minutes: minutes, words: $0)
                    },
                    prompt: say("Any change"))
                pause(say("Looks every"), minutes) { draft.plan.when = .pageChange(url: url, minutes: $0, words: words) }
            }
        } footer: {
            if case .pageChange = plan.when {
                Text(say("Looking does not use AI. It only starts when something changed.")).modifier(SettingsFooter())
            }
        }
    }

    /// The next full hour that is not almost here.
    private static var nextHour: Date {
        let hour = 3600.0
        return Date(timeIntervalSince1970: ((Date.now.timeIntervalSince1970 + 600) / hour).rounded(.up) * hour)
    }

    /// A day without a change of the clocks, so every time exists.
    private static let someDay = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 15)) ?? .now

    private func pause(_ title: String, _ minutes: UInt32, _ set: @escaping (UInt32) -> Void) -> some View {
        let usual: [UInt32] = [15, 30, 60, 120, 240, 480, 720, 1440]
        let all = usual.contains(minutes) ? usual : (usual + [minutes]).sorted()
        return SettingPicker(
            title,
            selection: Binding {
                minutes
            } set: {
                set($0)
            }
        ) {
            ForEach(all, id: \.self) { Text(Self.length($0)).tag($0) }
        }
    }

    static func length(_ minutes: UInt32) -> String {
        let (days, hours) = (minutes / 1440, minutes / 60)
        if minutes % 1440 == 0 { return say(Int(days), "day", "\(days) days") }
        if minutes % 60 == 0 { return say(Int(hours), "hour", "\(hours) hours") }
        return say("\(minutes) minutes")
    }

    // MARK: After quitting

    /// Once, for the first routine that runs by itself.
    private var asksToGoOn: Bool { plan.when.isByItself && routines.background?.asksInEditor == true }

    private var question: some View {
        Section {
            SwitchRow(
                title: say("Also when Selancar is closed"),
                detail: say("It stays as a small icon in the menu bar, and opens there at login"), isOn: goesOn
            ) { goesOn = $0 }
        } footer: {
            Text(say("Otherwise it only runs while Selancar is open. You can change this in Settings.")).modifier(
                SettingsFooter())
        }
    }

    private var notes: some View {
        Section {
            SwitchRow(title: say("May read your notes"), detail: say("From the folder you chose in Settings"), isOn: plan.notes) {
                draft.plan.notes = $0
            }
        }
    }

    // MARK: Where

    private var sites: some View {
        Section {
            ForEach(plan.sites, id: \.self) { site in
                LabeledContent {
                    RowButton(symbol: "xmark", label: say("Remove \(site)"), reach: .around(4)) {
                        draft.plan.sites.removeAll { $0 == site }
                    }
                } label: {
                    Text(site).lineLimit(1).truncationMode(.middle)
                }
            }
            HStack(spacing: 8) {
                PromptField(say("Add a site"), text: $newSite, prompt: say("Add a site, such as example.com")).quietField()
                    .onSubmit(addSite)
                Button(say("Add"), action: addSite).disabled(newSite.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            SwitchRow(
                title: say("May press and type there"), detail: say("Without this it only opens and reads pages."),
                isOn: plan.mayAct
            ) { draft.plan.mayAct = $0 }
        } header: {
            Text(say("Sites it may open"))
        } footer: {
            Text(say("It cannot open any other site. Buying, sending, posting and deleting always wait for you."))
                .modifier(SettingsFooter())
        }
    }

    private func addSite() {
        guard let name = SiteName.of(newSite) else { return problem = say("“\(newSite)” is not the name of a site.") }
        problem = nil
        if !plan.sites.contains(name) { draft.plan.sites.append(name) }
        newSite = ""
    }

    private var connectors: some View {
        Section {
            ForEach(routines.connectors, id: \.id) { connector in
                SwitchRow(title: connector.name, detail: "", isOn: plan.connectors.contains(connector.id)) { isOn in
                    draft.plan.connectors.removeAll { $0 == connector.id }
                    if isOn { draft.plan.connectors.append(connector.id) }
                }
            }
        } header: {
            Text(say("Connectors it may use"))
        } footer: {
            Text(say("It may look things up. Everything else waits for you.")).modifier(SettingsFooter())
        }
    }

    // MARK: Limits

    private var limits: some View {
        Section {
            if !plan.isMacroAlone {
                SettingPicker(say("AI"), selection: $draft.plan.ai) {
                    Text(say("The one for routines · \(routines.name(of: nil))")).tag(nil as AiChoice?)
                    let ready = routines.sources.filter(\.isReady).map(routines.choice(for:))
                    ForEach(ready, id: \.self) { Text(routines.name(of: $0)).tag($0 as AiChoice?) }
                    // One that is not ready now, or with a model of its own.
                    if let ai = plan.ai, !ready.contains(ai) { Text(routines.name(of: ai)).tag(ai as AiChoice?) }
                }
            }
            SettingPicker(say("Stops after"), selection: $draft.plan.minutes) {
                ForEach(Self.with(plan.minutes, [2, 5, 10, 20, 30, 60]), id: \.self) {
                    Text(say(Int($0), "1 minute", "\($0) minutes")).tag($0)
                }
            }
            SettingPicker(say("At most"), selection: $draft.plan.runsADay) {
                ForEach(Self.with(plan.runsADay, [1, 2, 4, 8, 12, 24, 48]), id: \.self) {
                    Text(say(Int($0), "1 run a day", "\($0) runs a day")).tag($0)
                }
            }
        } header: {
            Text(say("Limits"))
        } footer: {
            Text(say("After three failures in a row it is turned off, and you are told.")).modifier(SettingsFooter())
        }
    }

    private static func with(_ value: UInt32, _ usual: [UInt32]) -> [UInt32] {
        usual.contains(value) ? usual : (usual + [value]).sorted()
    }

    private var often: String? {
        Self.often(plan, aWeek: routines.runsAWeek(plan), countsForPlan: routines.countsForPlan(plan))
    }

    /// Runs use up the plan of an AI, so this is said before it happens.
    static func often(_ plan: RoutinePlan, aWeek: Int, countsForPlan: String?) -> String? {
        let counts = countsForPlan.map { " " + say("They count toward your \($0) plan.") } ?? ""
        switch plan.when {
        case .once:
            return plan.justRemind ? say("It does not use AI.") : countsForPlan.map { say("It counts toward your \($0) plan.") }
        case .click: return countsForPlan.map { say("Each run counts toward your \($0) plan.") }
        case .pageChange:
            return say(
                aWeek, "At most 1 run a week, only when the page changed.",
                "At most \(aWeek) runs a week, only when the page changed.") + counts
        default: return say(aWeek, "1 run a week.", "Up to \(aWeek) runs a week.") + counts
        }
    }

    private func save() {
        if !newSite.trimmingCharacters(in: .whitespaces).isEmpty {
            addSite()
            guard newSite.isEmpty else { return }
        }
        // As the macro is now. Nothing of what was chosen before goes along.
        if let what = plan.runsMacro, let macro = chosenMacro {
            draft.plan.runsMacro = RoutineMacro(macro, blanks: what.blanks, withAI: what.withAi)
            if !what.withAi { draft.plan.sites = routines.sites(of: macro) }
        }
        isSaving = true
        let asked = asksToGoOn
        Task {
            problem = await routines.save(draft)
            if problem == nil, asked { routines.background?.asked(goesOn) }
            isSaving = false
            if problem == nil { close() }
        }
    }
}

/// Seven letters, beginning with the day the person's week begins with.
private struct DayPicker: View {
    let days: Data
    let set: (Data) -> Void

    var body: some View {
        HStack(spacing: 4) {
            let calendar = Calendar.current
            ForEach(0..<7, id: \.self) { index in
                // Calendars count from Sunday as 1, the core from Monday as 1.
                let weekday = (calendar.firstWeekday - 1 + index) % 7
                let day = UInt8(weekday == 0 ? 7 : weekday)
                let isOn = days.contains(day)
                Button {
                    let next = isOn ? days.filter { $0 != day } : days + [day]
                    if !next.isEmpty { set(Data(next.sorted())) }
                } label: {
                    Text(calendar.veryShortStandaloneWeekdaySymbols[weekday]).words(12, .medium)
                        .foregroundStyle(isOn ? Theme.onAccent : Theme.ink).frame(width: 26, height: 24)
                        .background(
                            Rounded(6).fill(isOn ? Theme.accent : Theme.highlight)
                        )
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(calendar.standaloneWeekdaySymbols[weekday])
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}
