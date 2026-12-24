import SelancarAI
import SelancarCore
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
            if let suggestion { compare(suggestion) } else { form }
            HStack(spacing: 10) {
                Text(problem ?? note).words(12).foregroundStyle(problem == nil ? Theme.quiet : Theme.warning)
                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("skill.note")
                Spacer(minLength: 8)
                if let suggestion {
                    Button("Keep the Old Text") { self.suggestion = nil }.keyboardShortcut(.cancelAction)
                    Button("Use This Text") {
                        draft.text = suggestion
                        self.suggestion = nil
                        wish = ""
                    }
                    .buttonStyle(.main).keyboardShortcut(.defaultAction)
                } else {
                    Button("Cancel") {
                        asking?.cancel()
                        close()
                    }
                    .keyboardShortcut(.cancelAction)
                    Button(draft.skill == nil ? "Add Skill" : "Save", action: save).buttonStyle(.main)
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
        if asking != nil { return "AI is writing…" }
        if let same = skills.like(draft.text.title, except: draft.skill?.id) { return "Looks like your skill “\(same)”" }
        if case .gallery? = draft.skill?.source { return "It is your own version once you change it." }
        return ""
    }

    private var form: some View {
        FadingScroll {
            CardForm {
                Section {
                    SettingField("Name", text: $draft.text.title, prompt: "Weekly report", width: 330)
                    SettingField("When to use it", text: $draft.text.description, prompt: "Use it for…", width: 330, lines: 1...3)
                    SettingField("Only on these sites", text: $sites, prompt: "Everywhere", width: 330)
                    if !sites.trimmed.isEmpty {
                        SettingField("Begins at", text: $starts, prompt: "The front page", width: 330)
                        if (SiteName.all(in: sites)?.count ?? 0) > 1 {
                            SettingPicker("Needs", selection: $draft.text.opensAll) {
                                Text("One of them").tag(false)
                                Text("All of them").tag(true)
                            }
                        }
                    }
                    Toggle("Starts as soon as it is chosen", isOn: $draft.text.atOnce)
                } footer: {
                    Text("AI sees the name and when to use it. It reads the rest only when it uses the skill.")
                        .modifier(SettingsFooter())
                }
                Section("What AI should do") {
                    TextEditor(text: $draft.text.text).words(13).scrollContentBackground(.hidden)
                        .frame(minHeight: 190).accessibilityLabel("What AI should do")
                }
                if shell.center != nil {
                    Section {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            PromptField(
                                "Let AI write", text: $wish,
                                prompt: isEmpty || draft.chat != nil ? "Say what the skill is for" : "Say what should be better",
                                axis: .vertical
                            )
                            .quietArea(1...3).accessibilityIdentifier("skill.wish")
                            if asking == nil {
                                Button(draft.chat == nil ? "Ask AI" : "Write It from the Chat", action: ask)
                                    .disabled(wish.trimmed.isEmpty && draft.chat == nil)
                            } else {
                                Button("Stop") { asking?.cancel() }
                            }
                        }
                    } header: {
                        Text("Let AI write")
                    } footer: {
                        Text("You see the old and the new text before anything changes.").modifier(SettingsFooter())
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
            Text("AI suggests this text").words(15, .semibold).foregroundStyle(Theme.ink)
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
        guard let names = SiteName.all(in: sites) else { return problem = "One of the sites is not the name of a site." }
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
                Text(isUpdate ? "Update “\(words.title)”?" : words.title).words(17, .semibold)
                    .foregroundStyle(Theme.ink).lineLimit(2)
                Spacer(minLength: 8)
                if review.item == nil { NotReviewed() }
            }
            if !isUpdate { Text(words.about).words(13).foregroundStyle(Theme.quiet).lineLimit(4) }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 6) {
                fact("Maker", words.maker.isEmpty ? "Not named" : words.maker)
                fact("Sites", SkillCompare.sites(words.sites))
                if !words.begins.isEmpty { fact("Begins", words.begins.joined(separator: "\n")) }
                fact("From", origin(draft.source))
                if !draft.skill.license.isEmpty { fact("License", draft.skill.license) }
            }
            if review.item == nil { sites(named: draft) }
            SkillCompare(old: review.old?.skill.words, new: words, maxHeight: 300)
            ForEach(warnings(draft), id: \.self) { warning in
                Label(warning, sign: "exclamationmark.triangle").words(12).foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            SkillPowers()
            HStack {
                if let problem = skills.problem { Text(problem).words(12).foregroundStyle(Theme.warning) }
                Spacer()
                Button(isUpdate ? "Keep Mine" : "Cancel", action: close).keyboardShortcut(.cancelAction)
                Button(isUpdate ? "Update" : "Add") {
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

    /// Its text has web addresses, and it says nothing about sites. The person decides, and nothing is set before.
    @ViewBuilder private func sites(named draft: SkillDraft) -> some View {
        let found = SkillHosts.suggested(for: draft.skill.text, sites: suggested.isEmpty ? draft.skill.sites : [])
        if !found.isEmpty {
            Toggle(
                "Only for \(found.formatted(.list(type: .and))), which its text names",
                isOn: Binding(
                    get: { !suggested.isEmpty },
                    set: { isOn in
                        suggested = isOn ? found : []
                        skills.review?.draft?.skill.sites = suggested
                    })
            )
            .toggleStyle(.checkbox).words(13)
        }
    }

    private func warnings(_ draft: SkillDraft) -> [String] {
        var all = draft.warnings
        if !draft.leftOut.isEmpty {
            all.append("Left out, because Selancar runs no programs: \(draft.leftOut.joined(separator: ", "))")
        }
        if skills.review?.old == nil, let same = skills.like(draft.skill.title, except: nil) {
            all.append("You have a skill that looks the same: \(same)")
        }
        return all
    }

    private func origin(_ source: SkillSource) -> String {
        switch source {
        case .gallery: "The Gallery"
        case .file(let name): name
        case .address(let url): url
        case .own, .ai: "This Mac"
        }
    }

    private func fact(_ name: String, _ text: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(Theme.quiet)
            Text(text).foregroundStyle(Theme.ink).textSelection(.enabled).lineLimit(3)
        }
        .words(13).accessibilityElement(children: .combine)
    }

    private func several(_ review: Skills.Review) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(
                review.found.isEmpty
                    ? "No skill was found there"
                    : review.found.contains(where: \.isPackage)
                        ? "\(review.found.count) packages and skills were found" : "\(review.found.count) skills were found"
            )
            .words(17, .semibold).foregroundStyle(Theme.ink)
            Text("Choose one to read it. Nothing is added yet.").words(13).foregroundStyle(Theme.quiet)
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
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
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
            Text("Add a skill or a package from GitHub").words(15, .semibold).foregroundStyle(Theme.ink)
            Text(
                "Paste the address of a repository, a folder or a SKILL.md. A package made for Claude works too. You can read all of it before it is added."
            )
            .words(13).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            PromptField("Address", text: $address, prompt: "https://github.com/…", inset: 6).textFieldStyle(.roundedBorder)
                .labelsHidden().focused($isFocused).autocorrectionDisabled()
            HStack {
                if let problem = skills.problem {
                    Text(problem).words(12).foregroundStyle(Theme.warning).fixedSize(
                        horizontal: false, vertical: true)
                }
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button(skills.isBusy ? "Reading…" : "Read") {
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
