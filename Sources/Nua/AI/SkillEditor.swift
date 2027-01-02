import NuaAI
import NuaCore
import SwiftUI

/// Everything a skill says, to write by hand or to let AI improve. What AI wrote stands beside the old text first.
struct SkillEditor: View {
    let shell: ShellModel
    let skills: Skills
    @State private var draft: Skills.Draft
    let close: () -> Void

    @State private var sites: String
    @State private var starts: String
    @State private var wish = ""
    /// What AI suggests, until the person takes it or not.
    @State private var suggestion: SkillText?
    @State private var asking: Task<Void, Never>?
    @State private var problem: String?
    @State private var isSaving = false

    init(shell: ShellModel, skills: Skills, draft: Skills.Draft, close: @escaping () -> Void) {
        self.shell = shell
        self.skills = skills
        self.close = close
        _draft = State(initialValue: draft)
        _sites = State(initialValue: draft.text.sites.joined(separator: ", "))
        _starts = State(initialValue: draft.text.starts.joined(separator: ", "))
    }

    private var isEmpty: Bool { draft.text.text.trimmed.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            if let suggestion {
                compare(suggestion)
            } else {
                Text(draft.skill == nil ? say("New skill") : say("Change the skill")).words(17, .semibold)
                    .foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.formEdge + 14).padding(.top, 22)
                form
            }
            HStack(spacing: 10) {
                Text(problem ?? note).words(12).foregroundStyle(problem == nil ? Theme.quiet : Theme.warning)
                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("skill.note")
                Spacer(minLength: 8)
                if let suggestion {
                    Button(say("Keep the Old Text")) { self.suggestion = nil }.keyboardShortcut(.cancelAction)
                    Button(say("Use This Text")) {
                        draft.text = suggestion
                        self.suggestion = nil
                        wish = ""
                    }
                    .buttonStyle(.main).keyboardShortcut(.defaultAction)
                } else {
                    Button(say("Cancel")) {
                        asking?.cancel()
                        close()
                    }
                    .keyboardShortcut(.cancelAction)
                    Button(draft.skill == nil ? say("Add Skill") : say("Save"), action: save).buttonStyle(.main)
                        .keyboardShortcut(.defaultAction)
                        .disabled(isSaving || asking != nil || isEmpty || draft.text.title.trimmed.isEmpty)
                }
            }
            .padding(.horizontal, Theme.formEdge).padding(.vertical, 16)
        }
        .frame(width: 620, height: 620)
        .background(Theme.surface)
        .buttonStyle(.quiet)
        .onDisappear { asking?.cancel() }
    }

    private var note: String {
        if asking != nil { return say("AI is writing…") }
        if let same = skills.like(draft.text.title, except: draft.skill?.id) { return say("Looks like your skill “\(same)”") }
        if case .gallery? = draft.skill?.source { return say("It is your own version once you change it.") }
        return ""
    }

    private var form: some View {
        FadingScroll {
            CardForm {
                Section {
                    SettingField(say("Name"), text: $draft.text.title, prompt: say("Weekly report"), width: 330)
                    SettingField(
                        say("When to use it"), text: $draft.text.description, prompt: say("Use it for…"), width: 330, lines: 1...3
                    )
                    SettingField(say("Only on these sites"), text: $sites, prompt: say("Everywhere"), width: 330)
                    if !sites.trimmed.isEmpty {
                        SettingField(say("Begins at"), text: $starts, prompt: say("The front page"), width: 330)
                        if (SiteName.all(in: sites)?.count ?? 0) > 1 {
                            SettingPicker(say("Needs"), selection: $draft.text.opensAll) {
                                Text(say("One of them")).tag(false)
                                Text(say("All of them")).tag(true)
                            }
                        }
                    }
                    SwitchRow(title: say("Starts as soon as it is chosen"), detail: "", isOn: draft.text.atOnce) {
                        draft.text.atOnce = $0
                    }
                } footer: {
                    Text(say("AI sees the name and when to use it. It reads the rest only when it uses the skill."))
                        .modifier(SettingsFooter())
                }
                Section(say("What AI should do")) {
                    TextEditor(text: $draft.text.text).words(13).scrollContentBackground(.hidden)
                        .slimScrollBar().padding(.leading, -5).frame(minHeight: 190).accessibilityLabel(say("What AI should do"))
                }
                if shell.center != nil {
                    Section {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            PromptField(
                                say("Let AI write"), text: $wish,
                                prompt: isEmpty || draft.chat != nil
                                    ? say("Say what the skill is for") : say("Say what should be better"),
                                axis: .vertical
                            )
                            .quietArea(1...3).accessibilityIdentifier("skill.wish")
                            if asking == nil {
                                Button(draft.chat == nil ? say("Ask AI") : say("Write It from the Chat"), action: ask)
                                    .disabled(wish.trimmed.isEmpty && draft.chat == nil)
                            } else {
                                Button(say("Stop")) { asking?.cancel() }
                            }
                        }
                    } header: {
                        Text(say("Let AI write"))
                    } footer: {
                        Text(say("You see the old and the new text before anything changes.")).modifier(SettingsFooter())
                    }
                }
            }
            .padding(.horizontal, Theme.formEdge).padding(.bottom, 12)
        }
        .disabled(isSaving)
        .opacity(asking == nil ? 1 : 0.55).animation(.easeOut(duration: 0.15), value: asking == nil)
    }

    private func compare(_ new: SkillText) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(say("AI suggests this text")).words(15, .semibold).foregroundStyle(Theme.ink)
            SkillCompare(old: isEmpty ? nil : draft.text.words, new: new.words, maxHeight: 440)
            Spacer(minLength: 0)
        }
        .padding(20)
    }

    private func ask() {
        problem = nil
        asking = Task {
            defer { asking = nil }
            do {
                let (new) = try await write()
                if !Task.isCancelled { suggestion = new }
            } catch is CancellationError {
            } catch { problem = AICenter.words(error) }
        }
    }

    private func write() async throws -> SkillText {
        guard let center = shell.center else { throw CancellationError() }
        let engine = try await center.open()
        guard let core = center.shared.core else { throw CancellationError() }
        // The first time it is written from the chat. After that, what is there is improved.
        let question: String
        if let chat = draft.chat {
            question = try await engine.skillQuestionForChat(chat: chat, wish: wish)
        } else {
            question = core.skillQuestion(old: draft.text, wish: wish)
        }
        let new = try core.readSkillAnswer(old: draft.text, answer: try await center.answerOnce(question))
        draft.chat = nil
        return new
    }

    private func save() {
        guard let names = SiteName.all(in: sites) else { return problem = say("One of the sites is not the name of a site.") }
        draft.text.sites = names
        // The core says which of them is on none of the sites.
        draft.text.starts = names.isEmpty ? [] : starts.split { $0 == "," || $0.isWhitespace }.map(String.init)
        isSaving = true
        Task {
            if await skills.save(draft) { close() } else { problem = skills.problem }
            isSaving = false
        }
    }
}

/// Something from elsewhere, or from the Gallery: all of it, before it is added.
struct SkillReview: View {
    let shell: ShellModel
    let skills: Skills
    let close: () -> Void
    @State private var isAdding = false
    /// The sites its text names, once the person took them.
    @State private var suggested: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let review = skills.review {
                if let package = review.package {
                    PackageReview(shell: shell, skills: skills, package: package, source: review.source, close: close)
                } else if let draft = review.draft {
                    one(draft, review)
                } else {
                    several(review)
                }
            }
        }
        .padding(20).frame(width: 600).background(Theme.surface).buttonStyle(.quiet)
    }

    private func one(_ draft: SkillDraft, _ review: Skills.Review) -> some View {
        let isUpdate = review.old != nil, words = draft.skill.words
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(isUpdate ? say("Update “\(words.title)”?") : words.title).words(17, .semibold)
                    .foregroundStyle(Theme.ink).lineLimit(2)
                Spacer(minLength: 8)
                if review.item == nil { NotReviewed() }
            }
            // In a low window it scrolls, or the text would be left with no height at all.
            FadingScroll(upTo: 480) { about(draft, review) }.frame(minHeight: 150)
            ForEach(warnings(draft), id: \.self) { warning in
                Label(warning, sign: "exclamationmark.triangle").words(12).foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let update = review.item.flatMap(skills.update(of:)) {
                UpdateNotes(asks: skills.asks(update), isEdited: update.isEdited)
            }
            SkillPowers()
            HStack {
                if let problem = skills.problem { Text(problem).words(12).foregroundStyle(Theme.warning) }
                Spacer()
                Button(isUpdate ? say("Keep Mine") : say("Cancel"), action: close).keyboardShortcut(.cancelAction)
                Button(isUpdate ? say("Update") : say("Add")) {
                    isAdding = true
                    Task {
                        if await skills.add(review) { close() }
                        isAdding = false
                    }
                }
                .buttonStyle(.main).keyboardShortcut(.defaultAction).disabled(isAdding)
            }
        }
    }

    private func about(_ draft: SkillDraft, _ review: Skills.Review) -> some View {
        let words = draft.skill.words
        return VStack(alignment: .leading, spacing: 12) {
            if review.old == nil { Text(words.about).words(13).foregroundStyle(Theme.quiet).lineLimit(4) }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 6) {
                fact(say("Maker"), words.maker.isEmpty ? say("Not named") : OurName.shown(words.maker))
                fact(say("Sites"), SkillCompare.sites(words.sites))
                if !words.begins.isEmpty { fact(say("Begins"), words.begins.joined(separator: "\n")) }
                fact(say("From"), origin(draft.source))
                if !draft.skill.license.isEmpty { fact(say("License"), draft.skill.license) }
            }
            if review.item == nil { sites(named: draft) }
            SkillCompare(old: review.old?.skill.words, new: words, maxHeight: 300)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Its text has web addresses, and it says nothing about sites. The person decides, and nothing is set before.
    @ViewBuilder private func sites(named draft: SkillDraft) -> some View {
        let found = SkillHosts.suggested(for: draft.skill.text, sites: suggested.isEmpty ? draft.skill.sites : [])
        if !found.isEmpty {
            Toggle(
                say("Only for \(say(all: found)), which its text names"),
                isOn: Binding(
                    get: { !suggested.isEmpty },
                    set: { isOn in
                        suggested = isOn ? found : []
                        skills.review?.draft?.skill.sites = suggested
                    })
            )
            .toggleStyle(.tick)
        }
    }

    private func warnings(_ draft: SkillDraft) -> [String] {
        var all = draft.warnings
        if !draft.leftOut.isEmpty {
            all.append(say("Left out, because Nua runs no programs: \(draft.leftOut.joined(separator: ", "))"))
        }
        if skills.review?.old == nil, let same = skills.like(draft.skill.title, except: nil) {
            all.append(say("You have a skill that looks the same: \(same)"))
        }
        return all
    }

    private func origin(_ source: SkillSource) -> String {
        switch source {
        case .gallery: say("The Gallery")
        case .file(let name): name
        case .address(let url): url
        case .own, .ai: say("This Mac")
        }
    }

    private func fact(_ name: String, _ text: String) -> some View {
        GridRow {
            Text(name).words(13).foregroundStyle(Theme.quiet)
            Text(text).words(13).foregroundStyle(Theme.ink).textSelection(.enabled).lineLimit(3)
        }
        .accessibilityElement(children: .combine)
    }

    private func several(_ review: Skills.Review) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(
                review.found.isEmpty
                    ? say("No skill was found there")
                    : review.found.contains(where: \.isPackage)
                        ? say("\(review.found.count) packages and skills were found")
                        : say("\(review.found.count) skills were found")
            )
            .words(17, .semibold).foregroundStyle(Theme.ink)
            Text(say("Choose one to read it. Nothing is added yet.")).words(13).foregroundStyle(Theme.quiet)
            FadingScroll {
                LazyVStack(spacing: 2) {
                    ForEach(review.found, id: \.place) { found in
                        ListRow(
                            symbol: found.isPackage ? "shippingbox" : "text.book.closed", title: found.name, detail: found.place,
                            isChosen: false
                        ) {
                            Task { await skills.read(found, isOnline: review.isOnline) }
                        }
                    }
                }
            }
            .frame(height: 300).disabled(skills.isBusy)
            HStack {
                if let problem = skills.problem { Text(problem).words(12).foregroundStyle(Theme.warning) }
                Spacer()
                Button(say("Cancel"), action: close).keyboardShortcut(.cancelAction)
            }
        }
    }
}

/// The address of a skill on GitHub. Only this click goes online.
struct SkillAddress: View {
    let skills: Skills
    let close: () -> Void
    @State private var address = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(say("Add a skill or a package from GitHub")).words(15, .semibold).foregroundStyle(Theme.ink)
            Text(
                say(
                    "Paste the address of a repository, a folder or a SKILL.md. A package made for Claude works too. You can read all of it before it is added."
                )
            )
            .words(13).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            PromptField(say("Address"), text: $address, prompt: "https://github.com/…").quietField()
                .focused($isFocused).autocorrectionDisabled()
            HStack {
                if let problem = skills.problem {
                    Text(problem).words(12).foregroundStyle(Theme.warning).fixedSize(
                        horizontal: false, vertical: true)
                }
                Spacer()
                Button(say("Cancel"), action: close).keyboardShortcut(.cancelAction)
                Button(skills.isBusy ? say("Reading…") : say("Read")) {
                    Task {
                        await skills.open(address: address.trimmed)
                        if skills.problem == nil { close() }
                    }
                }
                .buttonStyle(.main).keyboardShortcut(.defaultAction).disabled(address.trimmed.isEmpty || skills.isBusy)
            }
        }
        .padding(20).frame(width: 460).background(Theme.surface).buttonStyle(.quiet)
        .onAppear { isFocused = true }
    }
}

extension String { var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) } }
