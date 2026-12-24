import SelancarAI
import SelancarCore
import SwiftUI

/// All skills, in a window of its own.
struct SkillsView: View {
    let shell: ShellModel

    var body: some View {
        Group {
            if let skills = shell.skills, shell.ai.isOn(.chat) {
                SkillsPage(shell: shell, skills: skills)
            } else {
                Text("Skills need AI chat. You can turn it on in Settings, under AI.").font(.system(size: 13))
                    .foregroundStyle(Theme.quiet).padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 620, idealWidth: 820, maxWidth: .infinity, minHeight: 420, idealHeight: 620, maxHeight: .infinity)
        .background(Theme.surface)
        .tint(Theme.accent)
        .buttonStyle(.quiet)
    }
}

private struct SkillsPage: View {
    let shell: ShellModel
    @Bindable var skills: Skills
    @Environment(MotionSettings.self) private var motion
    @State private var query = ""
    @State private var asksAddress = false

    var body: some View {
        Group {
            if !skills.all.isEmpty {
                HStack(spacing: 0) {
                    list.frame(width: 250)
                    Rectangle().fill(Theme.hairline).frame(width: 1)
                    if let skill = skills.chosen {
                        SkillDetails(shell: shell, skills: skills, skill: skill).id(skill.id)
                    }
                }
            } else if skills.hasRead {
                empty
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { _ = try? await shell.center?.open() }
        .sheet(item: $skills.draft) { draft in
            SkillEditor(shell: shell, skills: skills, draft: draft) { skills.draft = nil }.environment(motion)
        }
        .sheet(item: skills.review(inGallery: false)) { review in
            SkillReview(skills: skills) { skills.review = nil }.environment(motion).id(review.id)
        }
        .sheet(isPresented: $asksAddress) { SkillAddress(skills: skills) { asksAddress = false } }
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Image(systemName: BrowserCommand.showSkills.symbol).font(.system(size: 26, weight: .light))
                .foregroundStyle(Theme.quiet).padding(.bottom, 6).accessibilityHidden(true)
            Text("No skill yet").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            Text(
                "A skill tells AI how you want a kind of task done, so you do not explain it each time. Type / in a chat to use one."
            )
            .font(.system(size: 13)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center).frame(maxWidth: 380)
            HStack(spacing: 8) {
                Button("Open Gallery") { shell.showGallery() }
                Button("New Skill…") { shell.makeSkill() }.buttonStyle(.main)
            }
            .padding(.top, 12)
            problem
        }
        .padding(32)
    }

    private var found: [Skill] {
        let sorted = skills.all.sorted { $0.skill.title.localizedStandardCompare($1.skill.title) == .orderedAscending }
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return sorted }
        let items = SkillItem.search(sorted.map(\.item), query: query)
        return items.compactMap { skills[$0.id] }
    }

    private var list: some View {
        VStack(spacing: 0) {
            SearchField(text: $query, prompt: "Search skills").padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 4)
            FadingScroll {
                LazyVStack(spacing: 2) {
                    ForEach(found, id: \.id) { skill in
                        ListRow(
                            symbol: skill.symbol, title: skill.skill.title,
                            detail: skill.skill.sites.isEmpty ? skill.skill.description : SkillCompare.sites(skill.skill.sites),
                            isPale: skill.offIn.contains(shell.profile.id), isChosen: skill.id == skills.chosen?.id
                        ) { skills.chosenID = skill.id }
                    }
                    if found.isEmpty {
                        Text("No skill matches").font(.system(size: 13)).foregroundStyle(Theme.quiet).padding(.top, 24)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
            }
            VStack(alignment: .leading, spacing: 6) {
                problem
                HStack(spacing: 8) {
                    Button("New Skill…") { shell.makeSkill() }
                    Spacer(minLength: 0)
                    Menu {
                        Button("From the Gallery…") { shell.showGallery() }
                        Button("From a File or Folder…") { skills.choose() }
                        Button("From GitHub…") { asksAddress = true }
                        if shell.canMakeSkillOfChat { Button("From This Chat…") { shell.makeSkillOfChat() } }
                    } label: {
                        Label("Add a skill", systemImage: "plus").labelStyle(.iconOnly).font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.quiet).frame(width: 26, height: 26).contentShape(Rectangle())
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Add one from elsewhere")
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
    }

    @ViewBuilder private var problem: some View {
        if let problem = skills.problem, skills.draft == nil, skills.review == nil, !asksAddress {
            Text(problem).font(.system(size: 12)).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("skills.problem")
        }
    }
}

extension Skill {
    var symbol: String { skill.sites.isEmpty ? "text.book.closed" : "globe" }
}

private struct SkillDetails: View {
    let shell: ShellModel
    let skills: Skills
    let skill: Skill
    @State private var isRemoving = false
    @State private var versions: [SkillVersion] = []
    @State private var older: Older?

    private struct Older: Identifiable {
        let version: SkillVersion
        var id: UInt32 { version.number }
    }

    var body: some View {
        FadingScroll {
            VStack(alignment: .leading, spacing: 0) {
                head
                facts.padding(.top, 18)
                switches.padding(.top, 18)
                heading("What it tells AI").padding(.top, 24).padding(.bottom, 8)
                SkillCompare(old: nil, new: skill.skill.words, maxHeight: .infinity)
                if !skill.leftOut.isEmpty {
                    Text(
                        "Left out when it was added, because Selancar runs no programs: \(skill.leftOut.joined(separator: ", "))"
                    )
                    .font(.system(size: 12)).foregroundStyle(Theme.quiet).padding(.top, 8)
                    .fixedSize(horizontal: false, vertical: true)
                }
                if !versions.isEmpty { earlier.padding(.top, 24) }
            }
            .padding(.horizontal, 24).padding(.vertical, 18)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: skill.changedAt) { versions = await skills.versions(of: skill.id) }
        .confirmationDialog("Remove “\(skill.skill.title)”?", isPresented: $isRemoving) {
            Button("Remove", role: .destructive) { skills.remove(skill.id) }
        } message: {
            Text("Its earlier versions are deleted too. Chats that used it stay.")
        }
        .sheet(item: $older) { older in
            VersionSheet(now: skill.skill.words, version: older.version) {
                self.older = nil
            } bringBack: {
                self.older = nil
                Task { await skills.bringBack(skill.id, older.version) }
            }
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(skill.skill.title).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
            Text(skill.skill.description).font(.system(size: 13)).foregroundStyle(Theme.quiet)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            HStack(spacing: 8) {
                let item = skill.item
                if skill.offIn.contains(shell.profile.id) {
                    Button("Turn On") { skills.set(skill.id, isOn: true, in: shell.profile.id) }.buttonStyle(.main)
                        .help("Turns it on in this profile")
                } else {
                    Button("Use") {
                        shell.useInNewTab(item, from: .pointer)
                        (shell.stage as? NSView)?.window?.makeKeyAndOrderFront(nil)
                    }
                    .buttonStyle(.main).help("Opens a new tab where you can add to it and send it")
                }
                Button("Edit…") { skills.draft = Skills.Draft(skill: skill, text: skill.skill) }
                Spacer(minLength: 0)
                Menu {
                    Button("Save as a File…") { skills.share(skill) }
                    Divider()
                    Button("Remove…", role: .destructive) { isRemoving = true }
                } label: {
                    Label("More for this skill", systemImage: "ellipsis").labelStyle(.iconOnly)
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.quiet)
                        .frame(width: 26, height: 26).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("More")
            }
            .padding(.top, 10)
        }
    }

    private var facts: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 7) {
            fact("Type", "/\(skill.name)")
            fact("Sites", SkillCompare.sites(skill.skill.sites))
            fact("From", skill.origin)
            if !skill.skill.maker.isEmpty { fact("Maker", skill.skill.maker) }
        }
    }

    private func fact(_ name: String, _ text: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(Theme.quiet).gridColumnAlignment(.leading)
            Text(text).foregroundStyle(Theme.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 13)).accessibilityElement(children: .combine)
    }

    private var switches: some View {
        VStack(alignment: .leading, spacing: 12) {
            SwitchRow(
                title: "AI may choose it by itself", detail: "The chat says when it did. You can always start it with /",
                isOn: skill.aiPicks
            ) { skills.setAIPicks(skill.id, $0) }
            let profiles = shell.windows?.skillProfiles ?? [(shell.profile.id, "this profile")]
            ForEach(profiles, id: \.id) { profile in
                SwitchRow(
                    title: profiles.count == 1 ? "On" : "On in \(profile.name)", detail: "",
                    isOn: !skill.offIn.contains(profile.id)
                ) { skills.set(skill.id, isOn: $0, in: profile.id) }
            }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.quiet).accessibilityAddTraits(.isHeader)
    }

    private var earlier: some View {
        VStack(alignment: .leading, spacing: 4) {
            heading("Earlier versions")
            ForEach(versions, id: \.number) { version in
                HStack {
                    Text(
                        "Until \(Date(timeIntervalSince1970: TimeInterval(version.until)).formatted(date: .abbreviated, time: .shortened))"
                    )
                    .font(.system(size: 13)).foregroundStyle(Theme.ink)
                    Spacer()
                    Button("Compare…") { older = Older(version: version) }
                }
                .frame(minHeight: 30)
            }
        }
    }
}

private struct VersionSheet: View {
    let now: SkillWords
    let version: SkillVersion
    let close: () -> Void
    let bringBack: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Bring this version back?").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            SkillCompare(old: now, new: version.skill.words, maxHeight: 380)
            Text("The text of now is kept as an earlier version.").font(.system(size: 12)).foregroundStyle(Theme.quiet)
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Bring Back", action: bringBack).buttonStyle(.main).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 640).background(Theme.surface).buttonStyle(.quiet)
    }
}

/// A quiet field that searches the list below it.
struct SearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.quiet)
                .accessibilityHidden(true)
            PromptField(prompt, text: $text, prompt: prompt).textFieldStyle(.plain).labelsHidden().font(.system(size: 13))
                .foregroundStyle(Theme.ink).autocorrectionDisabled().accessibilityLabel(prompt)
                .onExitCommand { text = "" }
        }
        .padding(.horizontal, 9).frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.field))
    }
}

/// In Settings: the way to the windows.
struct SkillSettings: View {
    let shell: ShellModel
    let skills: Skills

    var body: some View {
        Section {
            LabeledContent {
                HStack(spacing: 8) {
                    Button("Gallery…") { shell.showGallery() }
                    Button("Show…") { shell.showSkills() }
                }
            } label: {
                Text(skills.all.count == 1 ? "1 skill" : "\(skills.all.count) skills")
                Text("Type / in a chat to use one").font(.caption).foregroundStyle(Theme.quiet)
            }
        } header: {
            Text("Skills")
        }
    }
}
