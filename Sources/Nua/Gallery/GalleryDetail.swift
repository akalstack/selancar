import AppKit
import NuaAI
import NuaCore
import SwiftUI

/// One page for each thing, the same before and after it is added.
struct GalleryDetail: View {
    let shell: ShellModel
    let model: GalleryModel
    let shelf: GalleryShelf
    let entry: GalleryEntry
    let layout: GalleryLayout
    @State private var isRemoving = false

    var body: some View {
        let state = shell.state(of: entry), like = shelf.like(entry)
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 16) {
                GalleryBack(
                    shell: shell, model: model, else: .part(entry.isAdded ? .added : entry.isConnector ? .connectors : .skills))
                head(state)
            }
            if entry.isConnector {
                ConnectorParts(shell: shell, entry: entry, state: state, facts: facts, layout: layout)
            } else {
                SkillPartsOfPage(shell: shell, model: model, entry: entry, facts: facts, layout: layout)
            }
            if !like.isEmpty {
                GallerySection(title: more) {
                    GalleryRows(shell: shell, model: model, entries: like, layout: layout, name: "like")
                }
            }
        }
        .confirmationDialog(say("Remove \(entry.title)?"), isPresented: $isRemoving) {
            Button(say("Remove"), role: .destructive, action: remove)
        } message: {
            Text(
                entry.isConnector
                    ? say("Its key and sign-in are removed from this Mac. Chats go on without it. This cannot be undone.")
                    : say("You can add it again at any time."))
        }
    }

    private var more: String {
        guard let service = entry.service, let known = shell.skills?.book[service: service] else { return say("More like this") }
        return say("More for \(known.name)")
    }

    private func remove() {
        let own = entry.item == nil
        if let id = entry.connector?.id { shell.center?.connectors.remove(id) }
        if let skill = entry.skill { shell.removeSkill(skill.id, named: entry.title) }
        // Its page goes with it.
        if own { model.open(.part(.added)) }
    }

    private func head(_ state: GalleryEntry.State) -> some View {
        // The buttons stand at the end of the name, or below it when there is no room.
        let sides =
            layout.hasOneColumn ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(spacing: 16))
        return sides {
            HStack(spacing: 16) {
                GalleryIcon(entry: entry, connectors: shell.center?.connectors, size: 64)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(entry.title).words(20, .semibold).foregroundStyle(Theme.ink).lineLimit(2)
                            .accessibilityAddTraits(.isHeader)
                        if entry.isBeta { GalleryTag(text: say("Beta")) }
                    }
                    Text(entry.line).words(13).foregroundStyle(Theme.quiet).fixedSize(
                        horizontal: false, vertical: true
                    )
                    .textSelection(.enabled)
                    if let connector = entry.connector, let connectors = shell.center?.connectors {
                        // One line for everything it does, that changes in place.
                        Text(connectors.words(for: connector)).words(12.5, .medium)
                            .foregroundStyle(state.needsPerson ? Theme.warning : state == .ready ? Theme.fine : Theme.quiet)
                            .fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                            .accessibilityIdentifier("connector.status")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                if entry.isAdded { menu }
                if let skill = entry.skill {
                    Button(say("Edit…")) {
                        shell.claimGallery(model)
                        shell.skills?.draft = Skills.Draft(skill: skill, text: skill.skill)
                    }
                }
                if state == .signingIn, let id = entry.connector?.id {
                    Button(say("Cancel")) { shell.center?.connectors.cancelSignIn(id) }
                }
                // A key or an app is entered below, and its button stands there.
                if !(state == .new && entry.asksForMore) && state != .needsApp && !(state == .needsSignIn && entry.signIn == .key)
                {
                    GalleryButton(shell: shell, model: model, entry: entry, isLarge: true)
                }
            }
        }
    }

    private var menu: some View {
        Menu {
            if let connector = entry.connector, let connectors = shell.center?.connectors {
                Button(say("Test")) { connectors.look(at: connector.id) }.disabled(connectors.work[connector.id] != nil)
                Button(say("Copy Address")) { copy(Connectors.place(of: connector)) }
                if connector.signedIn { Button(say("Sign Out")) { connectors.signOut(connector.id) } }
            }
            if let skill = entry.skill { Button(say("Save as a File…")) { shell.skills?.share(skill) } }
            Divider()
            if entry.isConnector {
                Button(say("Remove…"), role: .destructive) { isRemoving = true }
            } else {
                Button(say("Remove"), role: .destructive, action: remove)
            }
        } label: {
            Label(say("More for \(entry.title)"), sign: "ellipsis").labelStyle(.iconOnly).words(12, .semibold)
                .foregroundStyle(Theme.quiet).frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help(say("More"))
    }

    private func copy(_ text: String) {
        if Clipboard.take(text) { shell.notify(Notice(text: say("Copied"))) }
    }

    // MARK: Facts

    private var facts: [Fact] {
        var all = [Fact(say("By"), OurName.shown(entry.maker))]
        if entry.isConnector {
            all.append(Fact(say("Sign-in"), signIn))
        } else {
            all.append(Fact(say("Works on"), SkillCompare.sites(entry.sites)))
            if let name = entry.skill?.name ?? entry.item?.id { all.append(Fact(say("Type"), "/\(name)")) }
        }
        // Only what was read by us says so.
        switch entry.skill?.source {
        case .own: all.append(Fact(say("From"), say("Made by you")))
        case .ai: all.append(Fact(say("From"), say("Suggested by AI")))
        case .file, .address: all.append(Fact(say("Checked by"), say("Not reviewed"), isWarning: true))
        default:
            all.append(
                Fact(say("Checked by"), entry.item == nil ? say("Not reviewed") : "Nua", isWarning: entry.item == nil))
        }
        return all
    }

    private var signIn: String {
        guard let signIn = entry.signIn else {
            return entry.connector?.signedIn == true ? say("In your browser") : say("Added by address")
        }
        return switch signIn {
        case .browser: say("In your browser")
        case .website: say("On its website")
        case .app: say("With an app you register")
        case .key: say("With a key")
        case .none: say("Not needed")
        }
    }
}

struct Fact {
    let name: String
    let value: String
    let isWarning: Bool

    init(_ name: String, _ value: String, isWarning: Bool = false) {
        (self.name, self.value, self.isWarning) = (name, value, isWarning)
    }
}

/// What there is to know, one below the other, on a card.
struct FactRows: View {
    let facts: [Fact]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(facts, id: \.name) { fact in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(fact.name).words(13).foregroundStyle(Theme.quiet)
                    Text(fact.value).words(13, .medium).foregroundStyle(fact.isWarning ? Theme.warning : Theme.ink)
                        .lineLimit(1).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(.horizontal, 14).frame(height: 32)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// A quiet box on a page.
struct GalleryBox<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).words(13, .semibold).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            content
        }
        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).card()
    }
}

/// Two boxes beside each other, or below each other.
struct GalleryPair<A: View, B: View>: View {
    let layout: GalleryLayout
    @ViewBuilder let first: A
    @ViewBuilder let second: B

    var body: some View {
        if layout.hasOneColumn {
            VStack(spacing: 12) {
                first; second
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                first; second
            }.fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// What AI does by itself, or what it asks for first.
struct GalleryPower: View {
    let isAsked: Bool
    var name: String?
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Sign(isAsked ? "hand.raised" : "checkmark").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isAsked ? Theme.accent : Theme.fine).frame(width: 16).accessibilityHidden(true)
            Text("\(Text(name.map { "\($0) " } ?? "").fontWeight(.semibold))\(text)").words(13).foregroundStyle(
                Theme.ink
            )
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - A skill

private struct SkillPartsOfPage: View {
    let shell: ShellModel
    let model: GalleryModel
    let entry: GalleryEntry
    let facts: [Fact]
    let layout: GalleryLayout
    @State private var versions: [SkillVersion] = []
    @State private var older: Older?
    @Environment(MotionSettings.self) private var motion

    private struct Older: Identifiable {
        let version: SkillVersion
        var id: UInt32 { version.number }
    }

    /// The person's own text counts, once there is one.
    private var words: SkillWords? {
        if let skill = entry.skill { return skill.skill.words }
        if case .skill(let skill)? = entry.item?.what { return skill.words }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(spacing: 12) {
                if let example = entry.item?.example, !example.isEmpty { tryIt(example) }
                GalleryPair(layout: layout) {
                    GalleryBox(title: say("What it may do")) {
                        GalleryPower(
                            isAsked: false,
                            text: entry.sites.isEmpty
                                ? say("Reads the page you are on") : say("Works only on \(say(all: entry.sites))"))
                        GalleryPower(isAsked: true, text: say("Asks before it sends, buys or deletes"))
                        SkillPowers()
                    }
                } second: {
                    FactRows(facts: facts).padding(.vertical, 6).frame(maxHeight: .infinity, alignment: .top).card()
                }
                if entry.skill != nil { switches }
            }
            if let words { text(words) }
            if !versions.isEmpty { earlier }
        }
        .task(id: entry.skill) {
            if let id = entry.skill?.id { versions = await shell.skills?.versions(of: id) ?? [] } else { versions = [] }
        }
        .sheet(item: $older) { older in
            if let skill = entry.skill {
                VersionSheet(now: skill.skill.words, version: older.version) {
                    self.older = nil
                } bringBack: {
                    self.older = nil
                    Task { await shell.skills?.bringBack(skill.id, older.version) }
                }
                .environment(motion)
            }
        }
    }

    private func tryIt(_ example: String) -> some View {
        Button {
            shell.tryOut(entry, example)
        } label: {
            SkillPicture(entry: entry, example: example).frame(height: 148).clipShape(Rounded(Theme.cardRadius))
                .overlay(alignment: .bottomTrailing) {
                    Text(say("Try it")).words(12.5, .medium).foregroundStyle(Theme.accent).padding(16)
                }
                .contentShape(Rounded(Theme.cardRadius))
        }
        .buttonStyle(PressStyle(scale: 0.99, radius: Theme.cardRadius)).help(say("Opens a new tab with this in the input"))
        .accessibilityLabel(say("Try it: \(example)"))
    }

    @ViewBuilder private var switches: some View {
        if let skill = entry.skill, let skills = shell.skills {
            VStack(alignment: .leading, spacing: 8) {
                SwitchRow(
                    title: say("AI may choose it by itself"),
                    detail: say("The chat says when it did. You can always start it with /"),
                    isOn: skill.aiPicks
                ) { skills.setAIPicks(skill.id, $0) }
                let profiles = shell.windows?.skillProfiles ?? [(shell.profile.id, say("this profile"))]
                ForEach(profiles, id: \.id) { profile in
                    SwitchRow(
                        title: say(profiles.count, "On", "On in \(profile.name)"), detail: "",
                        isOn: !skill.offIn.contains(profile.id)
                    ) { skills.set(skill.id, isOn: $0, in: profile.id) }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8).card()
        }
    }

    private func text(_ words: SkillWords) -> some View {
        let isLong = words.text.count > 420 || words.text.split(separator: "\n", omittingEmptySubsequences: false).count > 7
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(say("What it tells AI")).words(15, .semibold).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if isLong {
                    WordLink(title: model.showsText ? say("Show less") : say("Show all")) { model.showsText.toggle() }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                if !words.about.isEmpty { Text(words.about).words(13).foregroundStyle(Theme.quiet) }
                Text(words.text).words(13).lineSpacing(3).foregroundStyle(Theme.ink)
                    .lineLimit(isLong && !model.showsText ? 7 : nil).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !words.files.isEmpty {
                    Text(say("With \(say(all: words.files))")).words(12).foregroundStyle(Theme.quiet)
                }
            }
            .padding(14).card()
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var earlier: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(say("Earlier versions")).words(15, .semibold).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(versions, id: \.number) { version in
                    HStack {
                        Text(
                            say(
                                "Until \(Date(timeIntervalSince1970: TimeInterval(version.until)).formatted(date: .abbreviated, time: .shortened))"
                            )
                        )
                        .words(13).foregroundStyle(Theme.ink)
                        Spacer()
                        Button(say("Compare…")) { older = Older(version: version) }
                    }
                    .padding(.horizontal, 14).frame(minHeight: 40)
                }
            }
            .padding(.vertical, 4).card()
        }
    }
}

// MARK: - A connector

private struct ConnectorParts: View {
    let shell: ShellModel
    let entry: GalleryEntry
    let state: GalleryEntry.State
    let facts: [Fact]
    let layout: GalleryLayout
    @State private var clientID = ""
    @State private var secret = ""

    var body: some View {
        let tools = entry.connector?.tools ?? []
        VStack(alignment: .leading, spacing: 26) {
            if state == .new, entry.signIn == .app { beginApp }
            if let ask = entry.item.flatMap(KeyAsk.init), state == .new || needsKey { enterKey(ask) }
            if state == .needsApp { enterApp }
            VStack(spacing: 12) {
                if !entry.note.isEmpty {
                    GalleryBox(title: say("Good to know")) {
                        Text(entry.note).words(13).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    }
                }
                GalleryPair(layout: layout) {
                    GalleryBox(title: say("What AI can do with it")) {
                        GalleryPower(isAsked: false, name: say("By itself:"), text: say("look things up in \(entry.title)"))
                        GalleryPower(
                            isAsked: true, name: say("Asks you first:"), text: say("anything that creates, changes or deletes"))
                    }
                } second: {
                    FactRows(facts: facts).padding(.vertical, 6).frame(maxHeight: .infinity, alignment: .top).card()
                }
                if entry.isWebsite {
                    GalleryBox(title: say("Works on its website while you are signed in")) {
                        Text(say("AI reads and uses the page you have open, and shows each step there.")).words(13)
                            .foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                        if let about {
                            WordLink(title: say("What the service says about connecting")) {
                                shell.store.open(about, from: .pointer)
                            }
                        }
                    }
                } else {
                    GalleryBox(title: say("You decide where")) {
                        if let connector = entry.connector {
                            SwitchRow(title: say("Use in new chats"), detail: "", isOn: connector.inNewChats) {
                                shell.center?.connectors.setInNewChats(connector.id, $0)
                            }
                        }
                        Text(
                            entry.isAdded
                                ? say("A chat uses it only when you choose it with the + button, or when this is on.")
                                : say("A chat uses it only when you choose it with the + button, or turn it on for new chats.")
                        )
                        .words(13).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let place, !entry.isWebsite {
                    GalleryBox(
                        title: isProgram
                            ? say("Runs on this Mac and can do what you can do") : say("What AI asks it goes to this address")
                    ) {
                        Text(place).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Theme.ink).textSelection(
                            .enabled
                        )
                        .lineLimit(4)
                        if let about {
                            WordLink(title: say("Read more")) { shell.store.open(about, from: .pointer) }
                        }
                    }
                }
            }
            group(
                say("By itself"), tools.filter { $0.asks == .reads },
                say("Its name and the app itself both say that it only reads."))
            group(say("Asks you first"), tools.filter { $0.asks != .reads }, "")
        }
    }

    private var place: String? {
        if let connector = entry.connector { return Connectors.place(of: connector) }
        if case .connector(let address, _, _, _, _)? = entry.item?.what { return address }
        return nil
    }

    private var isProgram: Bool { if case .program? = entry.connector?.place { true } else { false } }

    private var about: URL? {
        guard case .connector(_, _, let about, _, _)? = entry.item?.what, let url = URL(string: about), url.scheme == "https"
        else { return nil }
        return url
    }

    @ViewBuilder private func group(_ title: String, _ tools: [ConnectorTool], _ note: String) -> some View {
        if !tools.isEmpty {
            GallerySection(title: title, note: note) {
                let column = GridItem(.flexible(), spacing: 20, alignment: .topLeading)
                LazyVGrid(columns: Array(repeating: column, count: layout.hasOneColumn ? 1 : 2), alignment: .leading, spacing: 12)
                {
                    ForEach(tools, id: \.name) { tool in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Connectors.title(of: tool)).words(13, .medium).foregroundStyle(Theme.ink)
                                .lineLimit(2)
                            if !tool.description.isEmpty {
                                Text(tool.description).words(12).foregroundStyle(Theme.quiet).lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(tool.name).accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    /// The old one ended, or it works and something is missing.
    private var needsKey: Bool { state == .needsSignIn || lacks != nil }
    private var lacks: String? { entry.connector.flatMap { shell.center?.connectors.lacks[$0.id] } }

    private func enterKey(_ ask: KeyAsk) -> some View {
        let connectors = shell.center?.connectors, id = entry.connector?.id
        return GalleryBox(title: ask.title) {
            KeyEntry(
                ask: ask, problem: lacks ?? id.flatMap { connectors?.problems[$0] },
                open: { shell.store.open($0, from: .pointer) }
            ) { key in
                if let id { return connectors?.setKey(id, key) ?? () }
                connect(key)
            }
        }
    }

    private var beginApp: some View {
        GalleryBox(title: say("Your app")) {
            HStack(alignment: .firstTextBaseline) {
                Text(say("This service only lets apps in that it knows. You enter the one you made there next."))
                    .words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button(say("Connect")) { connect("") }.buttonStyle(.main)
            }
        }
    }

    private func connect(_ key: String) {
        guard let item = entry.item, case .connector(let address, _, _, _, _) = item.what else { return }
        shell.connect(item, at: address, key: key)
    }

    @ViewBuilder private var enterApp: some View {
        if let id = entry.connector?.id, let connectors = shell.center?.connectors {
            GalleryBox(title: say("Your app")) {
                Text(
                    say("This service only lets apps in that it knows. Make an app in its settings, and enter what it gives you.")
                )
                .words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text(say("Address to come back to")).words(13).foregroundStyle(Theme.quiet)
                    Text(connectors.returnAddress).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.ink)
                        .textSelection(.enabled)
                    Button(say("Copy")) {
                        if Clipboard.take(connectors.returnAddress) { shell.notify(Notice(text: say("Copied"))) }
                    }
                    .accessibilityLabel(say("Copy the address to come back to"))
                }
                if let about {
                    WordLink(title: say("What the service says about connecting")) {
                        shell.store.open(about, from: .pointer)
                    }
                }
                let signIn = {
                    if !clientID.trimmed.isEmpty { connectors.setApp(id, clientID: clientID.trimmed, secret: secret) }
                }
                field(say("Client ID"), $clientID, say("Client ID"), isSecret: false, signIn)
                field(say("Client secret"), $secret, say("Client secret, only if it gave you one"), signIn)
                Button(say("Sign In"), action: signIn).buttonStyle(.main).disabled(clientID.trimmed.isEmpty)
            }
        }
    }

    private func field(
        _ title: String, _ text: Binding<String>, _ prompt: String, isSecret: Bool = true, _ done: @escaping () -> Void
    ) -> some View {
        PromptField(title, text: text, prompt: prompt, isSecret: isSecret).textFieldStyle(.plain)
            .autocorrectionDisabled().onSubmit(done).accessibilityLabel(title).quietField(height: 32)
    }
}

extension ShellModel {
    /// With the words of the example in the input. Nothing is sent before the person does it.
    func tryOut(_ entry: GalleryEntry, _ example: String) {
        guard let skills else { return }
        Task {
            var skill = entry.skill
            if skill == nil, let item = entry.item { skill = await skills.addFromGallery(item, in: self) }
            guard let skill else { return }
            if skill.offIn.contains(profile.id) {
                return notify(Notice(text: say("\(skill.skill.title) is off in this profile")))
            }
            useInNewTab(skill.item, from: .pointer)
            input?.text = example
        }
    }
}

/// In Settings: the way to the Gallery.
struct GallerySettings: View {
    let shell: ShellModel

    var body: some View {
        let skills = shell.skills?.all.count ?? 0, connectors = shell.center?.connectors.all.count ?? 0
        Section {
            LabeledContent {
                Button(say("Open…")) { shell.openGallery(.part(.connectors)) }
            } label: {
                Text(say("Skills and apps"))
                Text(
                    say(skills, "1 skill", "\(skills) skills") + ", " + say(connectors, "1 app", "\(connectors) apps")
                )
                .words(12).foregroundStyle(Theme.quiet)
            }
        } header: {
            Text(say("Gallery"))
        } footer: {
            Text(
                say(
                    "A chat uses a connector only when you choose it. AI may look things up by itself. Everything else asks you first."
                )
            )
            .modifier(SettingsFooter())
        }
    }
}
