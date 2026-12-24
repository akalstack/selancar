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

    init(routines: Routines, draft: RoutineDraft, close: @escaping () -> Void) {
        self.routines = routines
        self.close = close
        _draft = State(initialValue: draft)
    }

    private var plan: RoutinePlan { draft.plan }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if draft.routine == nil { sentence }
                Section {
                    PromptField("Name", text: $draft.plan.title, prompt: "Morning news", at: .trailing)
                    PromptField(
                        "Task", text: $draft.plan.task,
                        prompt: plan.justRemind
                            ? "What you want to be reminded of"
                            : plan.skill == nil ? "What AI should do each time" : "Anything else, if you like",
                        axis: .vertical, at: .topTrailing
                    )
                    .lineLimit(2...8)
                    if !plan.justRemind, !routines.skills.isEmpty || plan.skill != nil {
                        Picker("Skill", selection: skill) {
                            Text("None").tag(nil as String?)
                            ForEach(routines.skills, id: \.id) { Text($0.skill.title).tag($0.id as String?) }
                            if let id = plan.skill, !routines.skills.contains(where: { $0.id == id }) {
                                Text(routines.skill(of: plan)?.skill.title ?? "A skill that was removed").tag(id as String?)
                            }
                        }
                    }
                }
                when
                if asksToGoOn { question }
                // A reminder is only words and a time.
                if !plan.justRemind {
                    sites
                    if routines.hasNotes || plan.notes { notes }
                    if !routines.connectors.isEmpty { connectors }
                    limits
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).slimScrollBar()
            // It stays where it is and only pales, so nothing jumps when the fields are filled in.
            .disabled(isSaving).opacity(isReading ? 0.55 : 1).animation(.easeOut(duration: 0.15), value: isReading)
            HStack(spacing: 10) {
                Text(problem ?? often ?? "").font(.callout).foregroundStyle(problem == nil ? Theme.quiet : Theme.warning)
                    .fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                    .accessibilityIdentifier("routine.note")
                Spacer(minLength: 8)
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button(draft.routine == nil ? "Add Routine" : "Save", action: save).buttonStyle(.main).keyboardShortcut(
                    .defaultAction
                )
                .disabled(isSaving || isReading || plan.skill == nil && plan.task.trimmed.isEmpty)
            }
            .padding(.horizontal, Theme.formEdge).padding(.vertical, 16)
        }
        .frame(width: 520, height: 600)
        .background(Theme.surface)
        .buttonStyle(.quiet)
        .task {
            if !draft.sentence.isEmpty { await read() }
            await routines.look()
        }
    }

    // MARK: A sentence

    private var sentence: some View {
        Section {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                PromptField(
                    "Describe it", text: $draft.sentence, prompt: "Every weekday at 9, tell me what is new on…",
                    axis: .vertical
                )
                .labelsHidden().multilineTextAlignment(.leading).lineLimit(1...4).accessibilityIdentifier("routine.sentence")
                Button("Fill In") { Task { await read() } }
                    .disabled(isReading || draft.sentence.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: {
            Text("Describe it")
        } footer: {
            Text(isReading ? "Reading your words…" : note ?? "Or fill in the fields yourself.").modifier(SettingsFooter())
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
        note = isByAI ? "Check what was filled in below." : "Filled in without AI. Check what is below."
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
            case .click: "Only when I start it"
            case .once: "Once"
            case .days: "At a time"
            case .every: "Again and again"
            case .pageChange: "When a page changes"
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
            Picker("Runs", selection: kind) { ForEach(Kind.allCases, id: \.self) { Text($0.title).tag($0) } }
            switch plan.when {
            case .click: EmptyView()
            case .once(let at):
                DatePicker(
                    "Time",
                    selection: Binding {
                        Date(timeIntervalSince1970: TimeInterval(at))
                    } set: {
                        draft.plan.when = .once(at: UInt64(max(0, $0.timeIntervalSince1970)))
                    }, in: Date.now..., displayedComponents: [.date, .hourAndMinute])
                Toggle(isOn: $draft.plan.justRemind) {
                    Text("Only remind me")
                    Text("You get a notification, and AI does nothing").font(.caption).foregroundStyle(Theme.quiet)
                }
            case .days(let days, let at):
                LabeledContent("Days") { DayPicker(days: days) { draft.plan.when = .days(days: $0, at: at) } }
                DatePicker(
                    "Time",
                    selection: Binding {
                        Calendar.current.date(bySettingHour: Int(at) / 60, minute: Int(at) % 60, second: 0, of: Self.someDay)
                            ?? Self.someDay
                    } set: { date in
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                        draft.plan.when = .days(days: days, at: UInt16((parts.hour ?? 9) * 60 + (parts.minute ?? 0)))
                    }, displayedComponents: .hourAndMinute)
            case .every(let minutes): pause("Every", minutes) { draft.plan.when = .every(minutes: $0) }
            case .pageChange(let url, let minutes, let words):
                PromptField(
                    "Page",
                    text: Binding {
                        url
                    } set: {
                        draft.plan.when = .pageChange(url: $0, minutes: minutes, words: words)
                    },
                    prompt: "https://…", at: .trailing)
                PromptField(
                    "Only with these words",
                    text: Binding {
                        words
                    } set: {
                        draft.plan.when = .pageChange(url: url, minutes: minutes, words: $0)
                    },
                    prompt: "Any change", at: .trailing)
                pause("Looks every", minutes) { draft.plan.when = .pageChange(url: url, minutes: $0, words: words) }
            }
        } footer: {
            if case .pageChange = plan.when {
                Text("Looking does not use AI. It only starts when something changed.").modifier(SettingsFooter())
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
        return Picker(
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
        if minutes % 1440 == 0 { return days == 1 ? "day" : "\(days) days" }
        if minutes % 60 == 0 { return hours == 1 ? "hour" : "\(hours) hours" }
        return "\(minutes) minutes"
    }

    // MARK: After quitting

    /// Once, for the first routine that runs by itself.
    private var asksToGoOn: Bool { plan.when.isByItself && routines.background?.asksInEditor == true }

    private var question: some View {
        Section {
            SwitchRow(
                title: "Also when Selancar is closed",
                detail: "It stays as a small icon in the menu bar, and opens there at login", isOn: goesOn
            ) { goesOn = $0 }
        } footer: {
            Text("Otherwise it only runs while Selancar is open. You can change this in Settings.").modifier(SettingsFooter())
        }
    }

    private var notes: some View {
        Section {
            Toggle(isOn: $draft.plan.notes) {
                Text("May read your notes")
                Text("From the folder you chose in Settings").font(.caption).foregroundStyle(Theme.quiet)
            }
        }
    }

    // MARK: Where

    private var sites: some View {
        Section {
            ForEach(plan.sites, id: \.self) { site in
                LabeledContent {
                    Button {
                        draft.plan.sites.removeAll { $0 == site }
                    } label: {
                        Image(systemName: "minus.circle").foregroundStyle(Theme.quiet)
                    }
                    .buttonStyle(.borderless).help("Remove").accessibilityLabel("Remove \(site)")
                } label: {
                    Text(site).lineLimit(1).truncationMode(.middle)
                }
            }
            HStack(spacing: 8) {
                PromptField("Add a site", text: $newSite, prompt: "example.com", at: .trailing).onSubmit(addSite)
                Button("Add", action: addSite).disabled(newSite.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Toggle(isOn: $draft.plan.mayAct) {
                Text("May press and type there")
                Text("Without this it only opens and reads pages.").foregroundStyle(Theme.quiet)
            }
        } header: {
            Text("Sites it may open")
        } footer: {
            Text("It cannot open any other site. Buying, sending, posting and deleting always wait for you.")
                .modifier(SettingsFooter())
        }
    }

    private func addSite() {
        guard let name = SiteName.of(newSite) else { return problem = "“\(newSite)” is not the name of a site." }
        problem = nil
        if !plan.sites.contains(name) { draft.plan.sites.append(name) }
        newSite = ""
    }

    private var connectors: some View {
        Section {
            ForEach(routines.connectors, id: \.id) { connector in
                Toggle(
                    isOn: Binding {
                        plan.connectors.contains(connector.id)
                    } set: { isOn in
                        draft.plan.connectors.removeAll { $0 == connector.id }
                        if isOn { draft.plan.connectors.append(connector.id) }
                    }
                ) { Text(connector.name).lineLimit(1) }
            }
        } header: {
            Text("Connectors it may use")
        } footer: {
            Text("It may look things up. Everything else waits for you.").modifier(SettingsFooter())
        }
    }

    // MARK: Limits

    private var limits: some View {
        Section {
            Picker("AI", selection: $draft.plan.ai) {
                Text("The one for routines · \(routines.name(of: nil))").tag(nil as AiChoice?)
                let ready = routines.sources.filter(\.isReady).map(routines.choice(for:))
                ForEach(ready, id: \.self) { Text(routines.name(of: $0)).tag($0 as AiChoice?) }
                // One that is not ready now, or with a model of its own.
                if let ai = plan.ai, !ready.contains(ai) { Text(routines.name(of: ai)).tag(ai as AiChoice?) }
            }
            Picker("Stops after", selection: $draft.plan.minutes) {
                ForEach(Self.with(plan.minutes, [2, 5, 10, 20, 30, 60]), id: \.self) {
                    Text($0 == 1 ? "1 minute" : "\($0) minutes").tag($0)
                }
            }
            Picker("At most", selection: $draft.plan.runsADay) {
                ForEach(Self.with(plan.runsADay, [1, 2, 4, 8, 12, 24, 48]), id: \.self) {
                    Text($0 == 1 ? "1 run a day" : "\($0) runs a day").tag($0)
                }
            }
        } header: {
            Text("Limits")
        } footer: {
            Text("After three failures in a row it is turned off, and you are told.").modifier(SettingsFooter())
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
        let counts = countsForPlan.map { " They count toward your \($0) plan." } ?? ""
        switch plan.when {
        case .once: return plan.justRemind ? "It does not use AI." : countsForPlan.map { "It counts toward your \($0) plan." }
        case .click: return countsForPlan.map { "Each run counts toward your \($0) plan." }
        case .pageChange: return "At most \(aWeek) runs a week, only when the page changed.\(counts)"
        default: return (aWeek == 1 ? "1 run a week." : "Up to \(aWeek) runs a week.") + counts
        }
    }

    private func save() {
        if !newSite.trimmingCharacters(in: .whitespaces).isEmpty {
            addSite()
            guard newSite.isEmpty else { return }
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
                    Text(calendar.veryShortStandaloneWeekdaySymbols[weekday]).font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isOn ? Theme.onAccent : Theme.ink).frame(width: 26, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(isOn ? Theme.accent : Theme.field)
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
