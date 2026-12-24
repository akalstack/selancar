import SelancarAI
import SelancarCore
import SwiftUI

/// All routines, and what each of them did, in a window of its own.
struct RoutinesView: View {
    let shell: ShellModel

    var body: some View {
        Group {
            if shell.hasRoutines, let routines = shell.center?.routines {
                RoutinesPage(shell: shell, routines: routines)
            } else {
                Text("Routines are off. You can turn them on in Settings, under AI.").font(.system(size: 13))
                    .foregroundStyle(Theme.quiet).padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 620, idealWidth: 780, maxWidth: .infinity, minHeight: 420, idealHeight: 600, maxHeight: .infinity)
        .background(Theme.surface)
        .tint(Theme.accent)
        .buttonStyle(.quiet)
    }
}

private struct RoutinesPage: View {
    let shell: ShellModel
    @Bindable var routines: Routines
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        Group {
            if !routines.all.isEmpty {
                HStack(spacing: 0) {
                    list.frame(width: 250)
                    Rectangle().fill(Theme.hairline).frame(width: 1)
                    if let info = routines.chosen {
                        RoutineDetails(shell: shell, routines: routines, info: info).id(info.routine.id)
                    }
                }
            } else if routines.hasRead {
                empty
            } else {
                // Reading takes a moment, and then the page is there at once.
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            _ = try? await shell.center?.open()
            // It says which AI runs them, and whose plan they count toward.
            if shell.center?.defaultChoice == nil { await routines.look() }
        }
        .sheet(item: $routines.draft) { draft in
            RoutineEditor(routines: routines, draft: draft) { routines.draft = nil }.environment(motion)
        }
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Image(systemName: BrowserCommand.showRoutines.symbol).font(.system(size: 26, weight: .light))
                .foregroundStyle(Theme.quiet).padding(.bottom, 6).accessibilityHidden(true)
            Text("No routine yet").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            Text(
                "A routine lets AI do a task again: when you click it, at set times, or when a page changes. It only opens the sites you choose. Buying, sending, posting and deleting always wait for you."
            )
            .font(.system(size: 13)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center).frame(maxWidth: 380)
            Button("New Routine…") { shell.makeRoutine(from: "") }.buttonStyle(.main).padding(.top, 12)
        }
        .padding(32)
    }

    private var list: some View {
        VStack(spacing: 0) {
            if routines.arePaused {
                HStack(spacing: 8) {
                    Text("Routines are paused").font(.system(size: 12)).foregroundStyle(Theme.quiet)
                    Spacer(minLength: 0)
                    Button("Resume") { withAnimation(motion.fade) { routines.resume() } }
                        .accessibilityHint("Routines run by themselves again")
                }
                .padding(.leading, 20).padding(.trailing, 16).padding(.top, 12).padding(.bottom, 4)
                .transition(.opacity)
            }
            FadingScroll {
                LazyVStack(spacing: 2) {
                    ForEach(routines.all, id: \.routine.id) { info in
                        RoutineRow(
                            shell: shell, info: info, isChosen: info.routine.id == routines.chosen?.routine.id
                        ) { routines.chosenID = info.routine.id }
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
            }
            HStack {
                Button("New Routine…") { shell.makeRoutine(from: "") }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
    }
}

extension ShellModel {
    /// A card of its run is open now.
    fileprivate func waitsForAnswer(_ info: RoutineInfo) -> Bool {
        guard let run = info.runs.first(where: { $0.state == .running }), let id = run.chat.flatMap({ chats?.core?.app($0) })
        else {
            return false
        }
        return chats?.models[id]?.needsAnswer == true
    }
}

private struct RoutineRow: View {
    let shell: ShellModel
    let info: RoutineInfo
    let isChosen: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        let needsAnswer = shell.waitsForAnswer(info)
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: info.routine.plan.when.symbol).font(.system(size: 12, weight: .medium))
                    .foregroundStyle(info.isRunning ? Theme.accent : Theme.quiet).frame(width: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.routine.plan.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Text(info.status(needsAnswer: needsAnswer, isPaused: shell.center?.routines.arePaused == true)).font(
                        .system(size: 12)
                    )
                    .foregroundStyle(needsAnswer || info.routine.pausedBecause != nil ? Theme.warning : Theme.quiet)
                    .lineLimit(1).contentTransition(.opacity)
                }
                Spacer(minLength: 0)
            }
            .opacity(info.routine.on || info.isRunning ? 1 : 0.6)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isChosen ? Theme.field : isHovering ? Theme.hover : .clear)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(info.routine.plan.title)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("routine.row")
    }
}

extension When {
    var symbol: String {
        switch self {
        case .click: "hand.tap"
        case .once: "bell"
        case .days, .every: "clock"
        case .pageChange: "eye"
        }
    }
}

// MARK: - One routine

private struct RoutineDetails: View {
    let shell: ShellModel
    let routines: Routines
    let info: RoutineInfo
    @State private var isRemoving = false

    private var plan: RoutinePlan { info.routine.plan }
    private var id: String { info.routine.id }

    var body: some View {
        FadingScroll {
            VStack(alignment: .leading, spacing: 0) {
                head
                if plan.skill != nil {
                    let skill = routines.skill(of: plan)
                    Label {
                        Text(skill?.skill.title ?? "A skill that was removed")
                    } icon: {
                        SkillIcon(sites: skill?.skill.sites ?? [], id: skill?.galleryID ?? "", size: 15, color: Theme.accent)
                    }
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent).padding(.top, 14)
                }
                if !plan.task.isEmpty {
                    Text(plan.task).font(.system(size: 13)).foregroundStyle(Theme.ink).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 14)
                }
                facts.padding(.top, 18)
                runs.padding(.top, 26)
            }
            .padding(.horizontal, 24).padding(.vertical, 18)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .confirmationDialog("Remove “\(plan.title)”?", isPresented: $isRemoving) {
            Button("Remove", role: .destructive) { routines.remove(id) }
        } message: {
            Text("Its past runs are deleted too.")
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(plan.title).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                Spacer(minLength: 8)
                Toggle(
                    "On",
                    isOn: Binding {
                        info.routine.on
                    } set: {
                        routines.set(id, isOn: $0)
                    }
                )
                .toggleStyle(.switch).controlSize(.small).labelsHidden()
                .help(info.routine.on ? "Turn off" : "Turn on")
                .accessibilityLabel("Runs by itself")
            }
            // One line for everything it does, that changes in place.
            let needsAnswer = shell.waitsForAnswer(info), problem = routines.problem.flatMap { $0.id == id ? $0.text : nil }
            Text(problem ?? info.status(needsAnswer: needsAnswer, isPaused: routines.arePaused)).font(.system(size: 13))
                .foregroundStyle(
                    problem != nil || needsAnswer || info.routine.pausedBecause != nil ? Theme.warning : Theme.quiet
                )
                .fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                .accessibilityIdentifier("routine.status")
            HStack(spacing: 8) {
                let isOpen = info.isRunning || info.isWaiting
                Button {
                    if isOpen { routines.stop(id) } else { routines.start(id) }
                } label: {
                    // As wide as the longer word, so the others stay where they are.
                    ZStack {
                        Text("Run Now").opacity(isOpen ? 0 : 1).accessibilityHidden(isOpen)
                        Text("Stop").opacity(isOpen ? 1 : 0).accessibilityHidden(!isOpen)
                    }
                }
                if needsAnswer, let chat = info.runs.first(where: { $0.state == .running })?.chat {
                    Button("Answer") { shell.openRun(chat) }.buttonStyle(.main).keyboardShortcut(.defaultAction)
                }
                Button("Edit…") { routines.draft = RoutineDraft(routine: id, plan: plan) }
                Spacer(minLength: 0)
                Menu {
                    Button("Remove…", role: .destructive) { isRemoving = true }
                } label: {
                    Label("More for this routine", systemImage: "ellipsis").labelStyle(.iconOnly)
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.quiet)
                        .frame(width: 26, height: 26).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("More")
            }
            .padding(.top, 10)
        }
    }

    private var facts: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 7) {
            fact("Runs", routines.whenWords(plan))
            if let often = often { fact("How often", often) }
            if !plan.justRemind { more }
        }
    }

    @ViewBuilder private var more: some View {
        Group {
            fact("Sites", plan.sites.isEmpty ? "None" : plan.sites.joined(separator: ", "))
            fact("May", plan.mayAct ? "Read, press and type there" : "Only read there")
            if !plan.connectors.isEmpty {
                fact(
                    "Connectors",
                    plan.connectors.map { routines.name(ofConnector: $0) ?? "One that was removed" }.joined(separator: ", "))
            }
            if plan.notes { fact("Notes", "May read them") }
            fact("AI", routines.name(of: plan.ai))
        }
    }

    private func fact(_ name: String, _ text: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(Theme.quiet).gridColumnAlignment(.leading)
            Text(text).foregroundStyle(Theme.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 13))
        .accessibilityElement(children: .combine)
    }

    private var often: String? {
        RoutineEditor.often(plan, aWeek: Int(info.runsAWeek), countsForPlan: routines.countsForPlan(plan))
    }

    // MARK: Past runs

    private var runs: some View {
        VStack(alignment: .leading, spacing: 0) { runList }
    }

    @ViewBuilder private var runList: some View {
        Text("Past runs").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.quiet)
            .accessibilityAddTraits(.isHeader)
        if info.runs.isEmpty {
            Text("It has not run yet.").font(.system(size: 13)).foregroundStyle(Theme.quiet).padding(.top, 8)
        }
        LazyVStack(spacing: 0) {
            ForEach(info.runs, id: \.id) { run in
                RunRow(run: run, words: run.state == .running && shell.waitsForAnswer(info) ? "Waits for your answer" : run.words)
                {
                    if let chat = run.chat { shell.openRun(chat) }
                }
            }
        }
        .padding(.horizontal, -10).padding(.top, 4)
    }
}

private struct RunRow: View {
    let run: Run
    let words: String
    let open: () -> Void
    @State private var isHovering = false

    private var isBad: Bool {
        switch run.state {
        case .failed, .interrupted: true
        default: false
        }
    }

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 2) {
                let day = RoutineInfo.words(run.start)
                Text([day.prefix(1).uppercased() + day.dropFirst(), run.whyWords].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.quiet)
                Text(words).font(.system(size: 13)).foregroundStyle(isBad ? Theme.warning : Theme.ink).lineLimit(3)
                    .multilineTextAlignment(.leading).contentTransition(.opacity)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isHovering && run.chat != nil ? Theme.hover : .clear)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(run.chat == nil)
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityHint(run.chat == nil ? "" : "Shows everything it did")
    }
}

/// In Settings: the way to the page.
struct RoutineSettings: View {
    let shell: ShellModel
    let routines: Routines

    var body: some View {
        Section {
            LabeledContent {
                Button("Show…") { shell.showRoutines() }
            } label: {
                let on = routines.all.count { $0.routine.on }
                Text(
                    routines.all.isEmpty
                        ? "No routine yet" : routines.all.count == 1 ? "1 routine" : "\(routines.all.count) routines")
                if !routines.all.isEmpty {
                    Text(on == 1 ? "1 is on" : "\(on) are on").font(.caption).foregroundStyle(Theme.quiet)
                }
            }
            if let background = routines.background { rows(background) }
        } header: {
            Text("Routines")
        } footer: {
            Text(routines.background?.loginProblem ?? words).modifier(SettingsFooter())
        }
        // The switch may have been changed in System Settings meanwhile.
        .onAppear { routines.background?.readLogin() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            routines.background?.readLogin()
        }
    }

    private var words: String {
        let start = "Both need a routine that runs by itself. "
        let isOn = routines.background.map { $0.keepsRunning || $0.login != .off } ?? false
        return (isOn ? start : "They run while Selancar is open. ")
            + "A sleeping Mac is never woken. One that was missed runs once."
    }

    @ViewBuilder private func rows(_ background: Background) -> some View {
        SwitchRow(
            title: "Keep routines running after I quit", detail: "Selancar stays as a small icon in the menu bar",
            isOn: background.keepsRunning
        ) { background.setKeepsRunning($0) }
        SwitchRow(
            title: "Open at login",
            detail: background.login == .needsApproval
                ? "macOS waits for you to allow it" : "Starts only that icon, without a window",
            isOn: background.login != .off
        ) { background.setOpensAtLogin($0) }
        if background.login == .needsApproval {
            LabeledContent("Allow it in System Settings") { Button("Open…") { LoginItem.openSystemSettings() } }
        }
    }
}
