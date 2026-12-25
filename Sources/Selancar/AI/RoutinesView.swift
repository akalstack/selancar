import SelancarAI
import SelancarCore
import SwiftUI

/// All routines, and what each of them did, in a window of its own.
struct RoutinesView: View {
    let shell: ShellModel

    var body: some View {
        Group {
            if shell.hasRoutines, let routines = shell.profile.routines {
                RoutinesPage(shell: shell, routines: routines)
            } else {
                EmptyState(
                    symbol: BrowserCommand.showRoutines.symbol,
                    text: say("Routines are off. You can turn them on in Settings, under AI.")
                ) { Button(say("Open Settings")) { shell.openSettings(.ai) } }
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
                PanelSheet(listWidth: 236) {
                    list
                } content: {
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
            _ = try? await (shell.center ?? shell.profile.resting)?.open()
            // It says which AI runs them, and whose plan they count toward.
            if let center = shell.center, center.defaultChoice == nil { await routines.look() }
        }
        .sheet(item: $routines.draft) { draft in
            RoutineEditor(routines: routines, draft: draft) { routines.draft = nil }.environment(motion)
        }
    }

    private var empty: some View {
        EmptyState(
            symbol: BrowserCommand.showRoutines.symbol, title: say("No routine yet"),
            text:
                say(
                    "A routine does a task again, with AI, a macro or both: when you click it, at set times, or when a page changes. It only opens the sites you choose. Buying, sending, posting and deleting always wait for you."
                )
        ) { Button(say("New Routine…")) { shell.makeRoutine(from: "") }.buttonStyle(.main) }
    }

    private var list: some View {
        VStack(spacing: 0) {
            if routines.arePaused {
                HStack(spacing: 8) {
                    Text(say("Routines are paused")).words(12).foregroundStyle(Theme.quiet)
                    Spacer(minLength: 0)
                    Button(say("Resume")) { withAnimation(motion.fade) { routines.resume() } }
                        .accessibilityHint(say("Routines run by themselves again"))
                }
                .padding(.leading, 9).padding(.bottom, 8)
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
                .padding(.bottom, 8)
            }
            SideListButton(title: say("New Routine…"), symbol: "plus", isChosen: false) { shell.makeRoutine(from: "") }
        }
    }
}

extension ShellModel {
    /// A card of its run is open now.
    fileprivate func waitsForAnswer(_ info: RoutineInfo) -> Bool {
        if info.asks != nil { return true }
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
                Sign(info.routine.plan.when.symbol).font(.system(size: 12, weight: .medium))
                    .foregroundStyle(info.isRunning ? Theme.accent : Theme.symbol).frame(width: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.routine.plan.title).words(13, .medium).foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    let routines = shell.profile.routines
                    Text(
                        info.status(
                            needsAnswer: needsAnswer, isPaused: routines?.arePaused == true,
                            rests: routines?.restsBecause(info.routine.plan))
                    ).words(12)
                        .foregroundStyle(needsAnswer || info.routine.pausedBecause != nil ? Theme.warning : Theme.quiet)
                        .lineLimit(1).contentTransition(.opacity)
                }
                Spacer(minLength: 0)
            }
            .opacity(info.routine.on || info.isRunning ? 1 : 0.6)
            .padding(.horizontal, 9).padding(.vertical, 8)
            .background { if isChosen { QuietField() } else if isHovering { Rounded(Theme.buttonRadius).fill(Theme.hover) } }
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
                        Text(skill?.skill.title ?? say("A skill that was removed"))
                    } icon: {
                        SkillIcon(sites: skill?.skill.sites ?? [], id: skill?.galleryID ?? "", size: 15, color: Theme.accent)
                    }
                    .words(13, .medium).foregroundStyle(Theme.accent).padding(.top, 14)
                }
                if !plan.task.isEmpty {
                    Text(plan.task).words(13).foregroundStyle(Theme.ink).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 14)
                }
                facts.padding(14).frame(maxWidth: .infinity, alignment: .leading).card().padding(.top, 18)
                runs.padding(.top, 26)
            }
            .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 24)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .confirmationDialog(say("Remove “\(plan.title)”?"), isPresented: $isRemoving) {
            Button(say("Remove"), role: .destructive) { routines.remove(id) }
        } message: {
            Text(say("Its past runs are deleted too."))
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(plan.title).words(20, .semibold).foregroundStyle(Theme.ink).lineLimit(2)
                Spacer(minLength: 8)
                SwitchButton(title: say("Runs by itself"), isOn: info.routine.on) { routines.set(id, isOn: $0) }
                    .help(info.routine.on ? say("Turn off") : say("Turn on"))
            }
            // One line for everything it does, that changes in place.
            let needsAnswer = shell.waitsForAnswer(info), problem = routines.problem.flatMap { $0.id == id ? $0.text : nil }
            Text(
                problem
                    ?? info.status(
                        needsAnswer: needsAnswer, isPaused: routines.arePaused, rests: routines.restsBecause(plan))
            ).words(13)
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
                        Text(say("Run Now")).opacity(isOpen ? 0 : 1).accessibilityHidden(isOpen)
                        Text(say("Stop")).opacity(isOpen ? 1 : 0).accessibilityHidden(!isOpen)
                    }
                }
                .disabled(!isOpen && routines.restsBecause(plan) != nil)
                if needsAnswer, let run = info.runs.first(where: { $0.state == .running }) {
                    let chat = run.chat ?? RoutineMacros.name(of: run.id)
                    Button(say("Answer")) { shell.openRun(chat) }.buttonStyle(.main).keyboardShortcut(.defaultAction)
                }
                Button(say("Edit…")) { routines.draft = RoutineDraft(routine: id, plan: plan) }
                Spacer(minLength: 0)
                Menu {
                    Button(say("Remove…"), role: .destructive) { isRemoving = true }
                } label: {
                    Label(say("More for this routine"), sign: "ellipsis").labelStyle(.iconOnly)
                        .words(12, .semibold).foregroundStyle(Theme.quiet)
                        .frame(width: 26, height: 26).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help(say("More"))
            }
            .padding(.top, 10)
        }
    }

    private var facts: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 20, verticalSpacing: 10) {
            fact(say("Runs"), routines.whenWords(plan))
            if let often = often { fact(say("How often"), often) }
            if let what = plan.runsMacro { fact(say("Macro"), what.name) }
            if plan.isMacroAlone {
                fact(say("Sites"), plan.sites.joined(separator: ", "))
                fact(say("AI"), say("None. It costs nothing of a plan"))
            } else if !plan.justRemind {
                more
            }
        }
    }

    @ViewBuilder private var more: some View {
        Group {
            fact(say("Sites"), plan.sites.isEmpty ? say("None") : plan.sites.joined(separator: ", "))
            fact(say("May"), plan.mayAct ? say("Read, press and type there") : say("Only read there"))
            if !plan.connectors.isEmpty {
                fact(
                    say("Connectors"),
                    plan.connectors.map { routines.name(ofConnector: $0) ?? say("One that was removed") }.joined(separator: ", "))
            }
            if plan.notes { fact(say("Notes"), say("May read them")) }
            fact(say("AI"), routines.name(of: plan.ai))
        }
    }

    private func fact(_ name: String, _ text: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(Theme.quiet).gridColumnAlignment(.leading)
            Text(text).foregroundStyle(Theme.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .words(13)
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
        Text(say("Past runs")).words(15, .semibold).foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
        if info.runs.isEmpty {
            Text(say("It has not run yet.")).words(13).foregroundStyle(Theme.quiet).padding(.top, 8)
        }
        LazyVStack(spacing: 0) {
            ForEach(info.runs, id: \.id) { run in
                RunRow(
                    run: run,
                    words: run.state == .running && shell.waitsForAnswer(info) ? say("Waits for your answer") : run.words
                ) {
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
                    .words(12).monospacedDigit().foregroundStyle(Theme.quiet)
                Text(words).words(13).foregroundStyle(isBad ? Theme.warning : Theme.ink).lineLimit(3)
                    .multilineTextAlignment(.leading).contentTransition(.opacity)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(
                Rounded(8).fill(isHovering && run.chat != nil ? Theme.hover : .clear)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(run.chat == nil)
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityHint(run.chat == nil ? "" : say("Shows everything it did"))
    }
}

/// In Settings: the way to the page.
struct RoutineSettings: View {
    let shell: ShellModel
    let routines: Routines

    var body: some View {
        Section {
            LabeledContent {
                Button(say("Show…")) { shell.showRoutines() }
            } label: {
                let on = routines.all.count { $0.routine.on }
                Text(
                    routines.all.isEmpty
                        ? say("No routine yet") : say(routines.all.count, "1 routine", "\(routines.all.count) routines"))
                if !routines.all.isEmpty {
                    Text(say(on, "1 is on", "\(on) are on")).words(12).foregroundStyle(Theme.quiet)
                }
            }
            if let background = routines.background { rows(background) }
        } header: {
            Text(say("Routines"))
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
        let isOn = routines.background.map { $0.keepsRunning || $0.login != .off } ?? false
        return isOn
            ? say("Both need a routine that runs by itself. A sleeping Mac is never woken. One that was missed runs once.")
            : say("They run while Selancar is open. A sleeping Mac is never woken. One that was missed runs once.")
    }

    @ViewBuilder private func rows(_ background: Background) -> some View {
        SwitchRow(
            title: say("Keep routines running after I quit"), detail: say("Selancar stays as a small icon in the menu bar"),
            isOn: background.keepsRunning
        ) { background.setKeepsRunning($0) }
        SwitchRow(
            title: say("Open at login"),
            detail: background.login == .needsApproval
                ? say("macOS waits for you to allow it") : say("Starts only that icon, without a window"),
            isOn: background.login != .off
        ) { background.setOpensAtLogin($0) }
        if background.login == .needsApproval {
            LabeledContent(say("Allow it in System Settings")) { Button(say("Open…")) { LoginItem.openSystemSettings() } }
        }
    }
}
