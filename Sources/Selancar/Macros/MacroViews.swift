import SelancarCore
import SwiftUI

/// In the address bar, only where a macro is on.
struct MacroMark: View {
    let shell: ShellModel
    var tab: TabID?
    static func width(_ shell: ShellModel, _ tab: TabID?) -> CGFloat { shell.showsMacroMark(tab) ? 28 : 0 }

    var body: some View {
        if shell.showsMacroMark(tab) {
            let isPaused = shell.areMacrosPaused(tab), count = shell.macros.fitting(shell.barPage(tab)?.url).count
            IconButton(
                symbol: isPaused ? "pause.circle" : BrowserCommand.showMacros.symbol,
                label: isPaused
                    ? say("Macros are paused on this site")
                    : say(count, "1 macro is on for this page", "\(count) macros are on for this page"),
                keys: shell.keys(.showMacros), size: 28, iconSize: 12
            ) { shell.act(on: tab) { shell.openMacros(!shell.macroDesk.isOpen) } }
            .contextMenu {
                Button(isPaused ? say("Go On on This Site") : say("Pause on This Site")) {
                    shell.act(on: tab) { shell.pauseMacrosHere(!isPaused) }
                }
                Button(say("All Macros…")) { shell.openSettings(.macros) }
            }
        }
    }
}

/// What macros have to say over the page. Each card has the height it is given here.
struct MacroCards: View {
    let shell: ShellModel
    let limit: CGFloat

    static func heights(_ shell: ShellModel, limit: CGFloat) -> [CGFloat] {
        let desk = shell.macroDesk
        return [
            shell.showsMacros ? min(MacroCard.height(shell), limit) : nil,
            shell.macroRepair.map { min(MacroRepairCard.height($0), limit) },
            shell.macroQuestion.map { min(MacroQuestionCard.height($0.question), limit) },
            shell.showsBlanks ? desk.asks.map { min(MacroBlanksCard.height($0), limit) } : nil,
            shell.showsRecorder ? MacroRecorderCard.height : nil,
            shell.showsTrial ? desk.trial.map { MacroTrialCard.height($0, shell) } : nil,
        ].compactMap { $0 }
    }

    var body: some View {
        let desk = shell.macroDesk
        if shell.showsMacros { MacroCard(shell: shell).frame(height: min(MacroCard.height(shell), limit)) }
        if let repair = shell.macroRepair {
            MacroRepairCard(shell: shell, repair: repair).frame(height: min(MacroRepairCard.height(repair), limit)).id(repair.id)
        }
        if let asked = shell.macroQuestion {
            MacroQuestionCard(shell: shell, asked: asked).frame(height: min(MacroQuestionCard.height(asked.question), limit))
                .id(asked.id)
        }
        if shell.showsBlanks, let filling = desk.asks {
            MacroBlanksCard(shell: shell, filling: filling).frame(height: min(MacroBlanksCard.height(filling), limit))
                .id(filling.id)
        }
        if shell.showsRecorder, let recorder = desk.recorder {
            MacroRecorderCard(shell: shell, recorder: recorder).frame(height: MacroRecorderCard.height)
        }
        if shell.showsTrial, let trial = desk.trial {
            MacroTrialCard(shell: shell, trial: trial).frame(height: MacroTrialCard.height(trial, shell))
        }
    }
}

extension ShellModel {
    fileprivate var showsBlanks: Bool { view == .page && macroDesk.asks?.tab == store.activeID }
    fileprivate var showsRecorder: Bool { view == .page && macroDesk.recorder?.tab == store.activeID }
    fileprivate var showsTrial: Bool { view == .page && macroDesk.trial != nil }
}

/// The macros of this site, and the ready ones that would fit.
private struct MacroCard: View {
    let shell: ShellModel
    private static let row: CGFloat = 44
    private static let most = 5

    private static func ready(_ shell: ShellModel) -> [ReadyMacro] {
        let all = shell.macrosHere, url = shell.store.activePage?.url
        return ReadyMacro.allCases.filter { ready in
            (ready.sites.isEmpty || ready.macro().covers(url)) && !all.contains { $0.origin == .ready(ready.rawValue) }
        }
    }

    static func height(_ shell: ShellModel) -> CGFloat {
        let mine = min(most, shell.macrosHere.count), ready = shell.canMakeMacros ? ready(shell).count : 0
        return 12 + 38 + CGFloat(max(1, mine)) * row + (ready > 0 ? 28 + CGFloat(ready) * row : 0) + 40 + 50
    }

    var body: some View {
        let macros = shell.macros, site = shell.store.activePage?.url?.siteName ?? ""
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(say("Macros on \(site)")).words(13, .semibold).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.head)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                IconButton(symbol: "xmark", label: say("Close"), iconSize: 11) { shell.openMacros(false) }
            }
            .frame(height: 38)
            if shell.macrosHere.isEmpty {
                Text(say("None yet. Record what you do, or right-click a button on the page.")).words(12).foregroundStyle(
                    Theme.quiet
                )
                .frame(maxWidth: .infinity, alignment: .leading).frame(height: Self.row)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(shell.macrosHere) { macro in
                            HStack(spacing: 6) {
                                SwitchRow(title: macro.name, detail: macro.trigger.words, isOn: macros.choices.isOn(macro.id)) {
                                    isOn in
                                    macros.change { $0.turn(macro.id, on: isOn) }
                                }
                                IconButton(symbol: "play", label: say("Run \(macro.name)"), iconSize: 11) {
                                    shell.openMacros(false)
                                    shell.runMacro(macro)
                                }
                                IconButton(symbol: "pencil", label: say("Edit \(macro.name)"), iconSize: 11) {
                                    shell.editMacro(macro)
                                }
                            }
                            .frame(height: Self.row)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: CGFloat(min(Self.most, shell.macrosHere.count)) * Self.row)
            }
            let ready = shell.canMakeMacros ? Self.ready(shell) : []
            if !ready.isEmpty {
                Text(say("Ready to use")).words(12, .medium).foregroundStyle(Theme.quiet).frame(height: 28, alignment: .bottom)
                    .accessibilityAddTraits(.isHeader)
                ForEach(ready) { one in
                    SwitchRow(title: one.title, detail: one.about, isOn: false) { _ in shell.useReady(one, on: site) }
                        .help(one.about).frame(height: Self.row)
                }
            }
            SwitchRow(title: say("Pause on this site"), detail: "", isOn: shell.areMacrosPaused) { shell.pauseMacrosHere($0) }
                .frame(height: 40)
            HStack(spacing: 8) {
                if shell.canRecord { ChoiceButton(title: say("Record"), isMain: true) { shell.startRecording() } }
                ChoiceButton(title: say("All Macros…"), isMain: false) { shell.openSettings(.macros) }
            }
            .frame(height: 44)
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(FloatingPanel(shape: Rounded(Theme.sheetRadius)))
        .onExitCommand { shell.openMacros(false) }
        .accessibilityElement(children: .contain).accessibilityLabel(say("Macros on this page"))
    }
}

extension ShellModel {
    /// A private window leaves nothing behind.
    var canMakeMacros: Bool { !space.isPrivate }

    /// Turns a ready macro on, on one more site when it has none of its own.
    func useReady(_ ready: ReadyMacro, on site: String) {
        let known = macros.all.first { $0.origin == .ready(ready.rawValue) }
        var macro = known ?? ready.macro()
        if ready.sites.isEmpty, !macro.sites.contains(site), macro.sites.count < MacroRules.mostSites { macro.sites.append(site) }
        guard !macro.sites.isEmpty else { return }
        macros.save(macro, isOn: true)
    }
}

extension Macro.Trigger {
    var words: String {
        switch self {
        case .byHand: say("When you start it")
        case .appears: say("By itself, when it appears")
        case .opens: say("By itself, when a page opens")
        }
    }
}

/// A step that counts. It is never answered by a key that was meant for the page.
private struct MacroQuestionCard: View {
    let shell: ShellModel
    let asked: MacroDesk.Asked

    private static func detail(_ question: MacroQuestion) -> String {
        (question.details + [say("The macro “\(question.macro)” wants to do this.")]).joined(separator: "\n")
    }
    static func height(_ question: MacroQuestion) -> CGFloat {
        PageCardSize.height(detail: detail(question)) + PageCardSize.text(question.text, width: PageCardSize.width - 80) - 14
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Sign("checkmark.shield").font(.system(size: 18)).foregroundStyle(Theme.accent)
                    .frame(width: PageCardSize.icon, height: PageCardSize.icon).background(Rounded(8).fill(Theme.field))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(asked.question.text).words(13, .semibold).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(Self.detail(asked.question)).font(Font(PageCardSize.font)).foregroundStyle(Theme.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: PageCardSize.gap)
            HStack(spacing: 8) {
                Button {
                    shell.answerMacro(asked.id, false)
                } label: {
                    Text(say("Don’t")).frame(maxWidth: .infinity)
                }
                Button {
                    shell.answerMacro(asked.id, true)
                } label: {
                    Text(say("Do It Once")).frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.quiet)
        }
        .padding(PageCardSize.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.isFloating, true)
        .background(FloatingPanel(shape: Rounded(Theme.sheetRadius)))
        .accessibilityElement(children: .contain).accessibilityLabel(say("Selancar asks. \(asked.question.text)"))
    }
}

/// The old step and the new one. Nothing is saved before a yes.
private struct MacroRepairCard: View {
    let shell: ShellModel
    let repair: MacroRepair

    private static let about = say("The new step was tried on the page and found what it means.")
    private static func lines(_ repair: MacroRepair) -> [(String, String)] {
        [(say("Before"), repair.before), (say("Now"), repair.after)]
    }
    private static let width = PageCardSize.width - 28
    static func height(_ repair: MacroRepair) -> CGFloat {
        12 + 38 + lines(repair).reduce(0) { $0 + 18 + PageCardSize.text($1.1, width: width) + 8 }
            + PageCardSize.text(about, width: width) + 8 + 44
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(say("Repair step \(repair.index + 1) of “\(repair.old.name)”?")).words(13, .semibold).foregroundStyle(Theme.ink)
                .lineLimit(1).frame(height: 38).accessibilityAddTraits(.isHeader)
            ForEach(Self.lines(repair), id: \.0) { title, words in
                Text(title).words(12, .medium).foregroundStyle(Theme.quiet).frame(height: 18, alignment: .top)
                Text(words).font(Font(PageCardSize.font)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true).padding(.bottom, 8)
            }
            Text(Self.about).font(Font(PageCardSize.font)).foregroundStyle(Theme.quiet)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                ChoiceButton(title: say("Save the Repair"), isMain: true) { shell.answer(repair, saves: true) }
                ChoiceButton(title: say("Edit…"), isMain: false) {
                    shell.answer(repair, saves: false)
                    shell.editMacro(repair.new)
                }
                ChoiceButton(title: say("Don’t"), isMain: false) { shell.answer(repair, saves: false) }
            }
            .frame(height: 44)
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(FloatingPanel(shape: Rounded(Theme.sheetRadius)))
        .onExitCommand { shell.answer(repair, saves: false) }
        .accessibilityElement(children: .contain).accessibilityLabel(say("A repair of the macro \(repair.old.name)"))
    }
}

/// What a macro needs to know before it begins.
private struct MacroBlanksCard: View {
    let shell: ShellModel
    let filling: MacroDesk.Filling
    @FocusState private var focus: String?
    static func height(_ filling: MacroDesk.Filling) -> CGFloat { 12 + 38 + CGFloat(filling.macro.blanks.count) * 58 + 52 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(filling.macro.name).words(13, .semibold).foregroundStyle(Theme.ink).lineLimit(1).frame(height: 38)
                .accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(filling.macro.blanks, id: \.name) { blank in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(blank.name).words(12, .medium).foregroundStyle(Theme.quiet).lineLimit(1).accessibilityHidden(
                                true)
                            PromptField(blank.name, text: text(blank.name), prompt: "").quietField().focused(
                                $focus, equals: blank.name
                            )
                            .onSubmit { shell.answerBlanks(true) }
                        }
                        .frame(height: 58, alignment: .top)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            HStack(spacing: 8) {
                ChoiceButton(title: say("Run"), isMain: true) { shell.answerBlanks(true) }
                ChoiceButton(title: say("Cancel"), isMain: false) { shell.answerBlanks(false) }
            }
            .frame(height: 46)
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(FloatingPanel(shape: Rounded(Theme.sheetRadius)))
        .onExitCommand { shell.answerBlanks(false) }
        .onAppear { focus = filling.macro.blanks.first?.name }
        .accessibilityElement(children: .contain).accessibilityLabel(say("What \(filling.macro.name) needs to know"))
    }

    private func text(_ name: String) -> Binding<String> {
        Binding(
            get: { shell.macroDesk.asks?.values[name] ?? "" }, set: { shell.macroDesk.asks?.values[name] = $0 })
    }
}

/// Stays for as long as something is recorded, and one click ends it.
private struct MacroRecorderCard: View {
    let shell: ShellModel
    let recorder: MacroRecorder
    static let height: CGFloat = 122

    var body: some View {
        let steps = recorder.maker.steps
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Circle().fill(Theme.warning).frame(width: 9, height: 9).accessibilityHidden(true)
                Text(say("Recording")).words(13, .semibold).foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                Text(say(steps.count, "1 step", "\(steps.count) steps")).words(12).monospacedDigit().foregroundStyle(
                    Theme.quiet)
            }
            .frame(height: 34).accessibilityElement(children: .combine)
            HStack(spacing: 6) {
                Text(steps.last?.words() ?? say("Do the steps on the page. Passwords and cards are left out.")).words(12)
                    .foregroundStyle(Theme.quiet).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                if !steps.isEmpty {
                    IconButton(symbol: "arrow.uturn.backward", label: say("Take Back the Last Step"), iconSize: 11) {
                        recorder.removeLast()
                    }
                }
            }
            .frame(height: 34)
            HStack(spacing: 8) {
                ChoiceButton(title: say("Stop"), isMain: true) { shell.stopRecording(keeps: true) }
                ChoiceButton(title: say("Discard"), isMain: false) { shell.stopRecording(keeps: false) }
            }
            .frame(height: 42)
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .background(FloatingPanel(shape: Rounded(Theme.sheetRadius)))
        .accessibilityElement(children: .contain).accessibilityLabel(say("Recording a macro"))
    }
}

/// One step after the other, each only after a click.
private struct MacroTrialCard: View {
    let shell: ShellModel
    let trial: MacroTrial

    private static func words(_ trial: MacroTrial, _ shell: ShellModel) -> String {
        if let problem = trial.problem { return say("Step \(trial.step + 1) does not work here. \(problem)") }
        if trial.isDone { return say("Every step works.") }
        return trial.macro.steps.indices.contains(trial.step) ? trial.macro.steps[trial.step].words(names: shell.macros.name) : ""
    }
    static func height(_ trial: MacroTrial, _ shell: ShellModel) -> CGFloat {
        12 + 36 + PageCardSize.text(words(trial, shell), width: PageCardSize.width - 28) + 8 + 44
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(trial.isDone ? say("Done") : say("Step \(trial.step + 1) of \(trial.macro.steps.count)")).words(13, .semibold)
                .foregroundStyle(Theme.ink).frame(height: 36).accessibilityAddTraits(.isHeader)
            Text(Self.words(trial, shell)).font(Font(PageCardSize.font))
                .foregroundStyle(trial.problem == nil ? Theme.quiet : Theme.warning).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                if trial.problem == nil, !trial.isDone {
                    ChoiceButton(title: say("Do It"), isMain: true) { trial.next() }.disabled(trial.isWorking)
                }
                ChoiceButton(title: say("Back to the Macro"), isMain: trial.isDone || trial.problem != nil) {
                    shell.closeTrial(trial)
                    shell.editMacro(trial.macro)
                }
                if !trial.isDone, trial.problem == nil {
                    ChoiceButton(title: say("End"), isMain: false) { shell.closeTrial(trial) }
                }
            }
            .frame(height: 44)
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(FloatingPanel(shape: Rounded(Theme.sheetRadius)))
        .accessibilityElement(children: .contain).accessibilityLabel(say("Trying \(trial.macro.name)"))
    }
}
