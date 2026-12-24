import AppKit
import SelancarAI
import SelancarCore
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
            facts
            if entry.isConnector {
                ConnectorParts(shell: shell, entry: entry, state: state, layout: layout)
            } else {
                SkillPartsOfPage(shell: shell, model: model, entry: entry, layout: layout)
            }
            if !like.isEmpty {
                GallerySection(title: more) {
                    GalleryRows(shell: shell, model: model, entries: like, layout: layout, name: "like")
                }
            }
        }
        .confirmationDialog("Remove \(entry.title)?", isPresented: $isRemoving) {
            Button("Remove", role: .destructive, action: remove)
        } message: {
            Text(
                entry.isConnector
                    ? "Its key and sign-in are removed from this Mac. Chats go on without it."
                    : entry.item == nil ? "Its text and its earlier versions are removed." : "You can add it again at any time.")
        }
    }

    private var more: String {
        guard let service = entry.service, let app = shelf.app(service) else { return "More like this" }
        return "More for \(app.title)"
    }

    private func remove() {
        let own = entry.item == nil
        if let id = entry.connector?.id { shell.center?.connectors.remove(id) }
        if let id = entry.skill?.id { shell.skills?.remove(id) }
        // Its page goes with it.
        if own { model.open(.part(.added)) }
    }

    private func head(_ state: GalleryEntry.State) -> some View {
        HStack(alignment: .top, spacing: 18) {
            GalleryIcon(entry: entry, connectors: shell.center?.connectors, size: layout.isNarrow ? 64 : 84)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title).font(.system(size: 25, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                Text(entry.line).font(.system(size: 13.5)).foregroundStyle(Theme.quiet).fixedSize(
                    horizontal: false, vertical: true
                )
                .textSelection(.enabled)
                if let connector = entry.connector, let connectors = shell.center?.connectors {
                    // One line for everything it does, that changes in place.
                    Text(connectors.words(for: connector)).font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(state.needsPerson ? Theme.warning : state == .ready ? Theme.fine : Theme.quiet)
                        .fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                        .accessibilityIdentifier("connector.status")
                }
                HStack(spacing: 8) {
                    // A key or an app is entered below, and its button stands there.
                    if !(state == .new && entry.asksForMore) && state != .needsApp {
                        GalleryButton(shell: shell, model: model, entry: entry, isLarge: true)
                    }
                    if state == .signingIn, let id = entry.connector?.id {
                        Button("Cancel") { shell.center?.connectors.cancelSignIn(id) }
                    }
                    if let skill = entry.skill {
                        Button("Edit…") {
                            shell.claimGallery(model)
                            shell.skills?.draft = Skills.Draft(skill: skill, text: skill.skill)
                        }
                    }
                    if entry.isAdded { menu }
                }
                .padding(.top, 10)
            }
            Spacer(minLength: 0)
        }
    }

    private var menu: some View {
        Menu {
            if let connector = entry.connector, let connectors = shell.center?.connectors {
                Button("Test") { connectors.look(at: connector.id) }.disabled(connectors.work[connector.id] != nil)
                Button("Copy Address") { copy(Connectors.place(of: connector)) }
                if connector.signedIn { Button("Sign Out") { connectors.signOut(connector.id) } }
            }
            if let skill = entry.skill { Button("Save as a File…") { shell.skills?.share(skill) } }
            Divider()
            Button("Remove…", role: .destructive) { isRemoving = true }
        } label: {
            Label("More for \(entry.title)", systemImage: "ellipsis").labelStyle(.iconOnly).font(
                .system(size: 12, weight: .semibold)
            )
            .foregroundStyle(Theme.quiet).frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("More")
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Facts

    private var facts: some View {
        let all = factList
        return Flow(spacing: 0) {
            ForEach(Array(all.enumerated()), id: \.offset) { index, fact in
                VStack(alignment: .leading, spacing: 3) {
                    Text(fact.0).font(.system(size: 11.5)).foregroundStyle(Theme.quiet)
                    Text(fact.1).font(.system(size: 13, weight: .semibold)).foregroundStyle(fact.2 ? Theme.warning : Theme.ink)
                        .lineLimit(1).textSelection(.enabled)
                }
                .frame(minWidth: 96, maxWidth: 300, alignment: .leading)
                .padding(.trailing, 22).padding(.leading, index == 0 ? 0 : 22).padding(.vertical, 4)
                .overlay(alignment: .leading) { if index > 0 { Rectangle().fill(Theme.hairline).frame(width: 1) } }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var factList: [(String, String, Bool)] {
        var all = [("By", entry.maker, false)]
        if entry.isConnector {
            all.append(("Sign-in", signIn, false))
        } else {
            all.append(("Works on", SkillCompare.sites(entry.sites), false))
            if let name = entry.skill?.name ?? entry.item?.id { all.append(("Type", "/\(name)", false)) }
        }
        // Only what was read by us says so.
        switch entry.skill?.source {
        case .own: all.append(("From", "Made by you", false))
        case .ai: all.append(("From", "Suggested by AI", false))
        case .file, .address: all.append(("Checked by", "Not reviewed", true))
        default: all.append(("Checked by", entry.item == nil ? "Not reviewed" : "Selancar", entry.item == nil))
        }
        return all
    }

    private var signIn: String {
        guard let signIn = entry.signIn else {
            return entry.connector?.signedIn == true ? "In your browser" : "Added by address"
        }
        return switch signIn {
        case .browser: "In your browser"
        case .app: "With an app you register"
        case .key: "With a key"
        case .none: "Not needed"
        }
    }
}

/// A quiet box on a page.
struct GalleryBox<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            content
            Spacer(minLength: 0)
        }
        .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.field))
    }
}

/// Two boxes beside each other, or below each other.
struct GalleryPair<A: View, B: View>: View {
    let layout: GalleryLayout
    @ViewBuilder let first: A
    @ViewBuilder let second: B

    var body: some View {
        if layout.isNarrow {
            VStack(spacing: 12) {
                first; second
            }
        } else {
            HStack(alignment: .top, spacing: 14) {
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
            Image(systemName: isAsked ? "hand.raised" : "checkmark").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isAsked ? Theme.accent : Theme.fine).frame(width: 16).accessibilityHidden(true)
            Text("\(Text(name.map { "\($0) " } ?? "").fontWeight(.semibold))\(text)").font(.system(size: 13)).foregroundStyle(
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
            GalleryPair(layout: layout) {
                if let example = entry.item?.example, !example.isEmpty { tryIt(example) }
            } second: {
                GalleryBox(title: "What it may do") {
                    GalleryPower(
                        isAsked: false,
                        text: entry.sites.isEmpty
                            ? "Reads the page you are on" : "Works only on \(entry.sites.formatted(.list(type: .and)))")
                    GalleryPower(isAsked: true, text: "Asks before it sends, buys or deletes")
                    SkillPowers()
                }
            }
            if entry.skill != nil { switches }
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
        GalleryBox(title: "Try it") {
            Button {
                shell.tryOut(entry, example)
            } label: {
                VStack(alignment: .trailing, spacing: 6) {
                    HStack(spacing: 6) {
                        SkillIcon(sites: entry.sites, id: entry.item?.id ?? "", size: 14, color: Theme.accent)
                        Text(entry.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.accent).lineLimit(1)
                    }
                    Text(example).font(.system(size: 13.5)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.bubble))
                }
                .frame(maxWidth: .infinity, alignment: .trailing).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.98, radius: 14)).help("Opens a new tab with this in the input")
            .accessibilityLabel("Try it: \(example)")
        }
    }

    @ViewBuilder private var switches: some View {
        if let skill = entry.skill, let skills = shell.skills {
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
    }

    private func text(_ words: SkillWords) -> some View {
        let isLong = words.text.count > 420 || words.text.split(separator: "\n", omittingEmptySubsequences: false).count > 7
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("What it tells AI").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if isLong {
                    WordLink(title: model.showsText ? "Show less" : "Show all") { model.showsText.toggle() }
                }
            }
            if !words.about.isEmpty { Text(words.about).font(.system(size: 13)).foregroundStyle(Theme.quiet) }
            Text(words.text).font(.system(size: 13)).lineSpacing(3).foregroundStyle(Theme.ink)
                .lineLimit(isLong && !model.showsText ? 7 : nil).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !words.files.isEmpty {
                Text("With \(words.files.formatted(.list(type: .and)))").font(.system(size: 12)).foregroundStyle(Theme.quiet)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var earlier: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Earlier versions").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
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

// MARK: - A connector

private struct ConnectorParts: View {
    let shell: ShellModel
    let entry: GalleryEntry
    let state: GalleryEntry.State
    let layout: GalleryLayout
    @State private var key = ""
    @State private var clientID = ""
    @State private var secret = ""

    var body: some View {
        let tools = entry.connector?.tools ?? []
        VStack(alignment: .leading, spacing: 26) {
            if state == .new, entry.asksForMore { enterKey }
            if state == .needsApp { enterApp }
            GalleryPair(layout: layout) {
                GalleryBox(title: "What AI can do with it") {
                    GalleryPower(isAsked: false, name: "By itself:", text: "look things up in \(entry.title)")
                    GalleryPower(isAsked: true, name: "Asks you first:", text: "anything that creates, changes or deletes")
                }
            } second: {
                GalleryBox(title: "You decide where") {
                    if let connector = entry.connector {
                        SwitchRow(title: "Use in new chats", detail: "", isOn: connector.inNewChats) {
                            shell.center?.connectors.setInNewChats(connector.id, $0)
                        }
                    }
                    Text(
                        entry.isAdded
                            ? "A chat uses it only when you choose it with the + button, or when this is on."
                            : "A chat uses it only when you choose it with the + button, or turn it on for new chats."
                    )
                    .font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let place {
                VStack(alignment: .leading, spacing: 4) {
                    Text(isProgram ? "Runs on this Mac and can do what you can do" : "What AI asks it goes to this address")
                        .font(.system(size: 12)).foregroundStyle(Theme.quiet)
                    Text(place).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Theme.ink).textSelection(.enabled)
                        .lineLimit(4)
                    if let about {
                        WordLink(title: "Read more") { shell.store.open(about, from: .pointer) }.padding(.top, 4)
                    }
                }
            }
            group(
                "By itself", tools.filter { $0.asks == .reads }, "Its name and the connector itself both say that it only reads.")
            group("Asks you first", tools.filter { $0.asks != .reads }, "")
        }
    }

    private var place: String? {
        if let connector = entry.connector { return Connectors.place(of: connector) }
        if case .connector(let address, _, _)? = entry.item?.what { return address }
        return nil
    }

    private var isProgram: Bool { if case .program? = entry.connector?.place { true } else { false } }

    private var about: URL? {
        guard case .connector(_, _, let about)? = entry.item?.what, let url = URL(string: about), url.scheme == "https"
        else { return nil }
        return url
    }

    @ViewBuilder private func group(_ title: String, _ tools: [ConnectorTool], _ note: String) -> some View {
        if !tools.isEmpty {
            GallerySection(title: title, note: note) {
                let column = GridItem(.flexible(), spacing: 20, alignment: .topLeading)
                LazyVGrid(columns: Array(repeating: column, count: layout.isNarrow ? 1 : 2), alignment: .leading, spacing: 12) {
                    ForEach(tools, id: \.name) { tool in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Connectors.title(of: tool)).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                                .lineLimit(2)
                            if !tool.description.isEmpty {
                                Text(tool.description).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(tool.name).accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private var enterKey: some View {
        GalleryBox(title: entry.signIn == .key ? "Your key" : "Your app") {
            if entry.signIn == .key { field("Key", $key, "The key you made there", connect) }
            HStack(alignment: .firstTextBaseline) {
                Text(
                    entry.signIn == .key
                        ? "It goes to the Mac’s Keychain. AI does not see it."
                        : "This service only lets apps in that it knows. You enter the one you made there next."
                )
                .font(.system(size: 12)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Connect", action: connect).buttonStyle(.main).disabled(entry.signIn == .key && key.trimmed.isEmpty)
            }
        }
    }

    private func connect() {
        guard let item = entry.item, case .connector(let address, _, _) = item.what, entry.signIn != .key || !key.trimmed.isEmpty
        else { return }
        shell.connect(item, at: address, key: key.trimmed)
        key = ""
    }

    @ViewBuilder private var enterApp: some View {
        if let id = entry.connector?.id, let connectors = shell.center?.connectors {
            GalleryBox(title: "Your app") {
                Text("This service only lets apps in that it knows. Make an app in its settings, and enter what it gives you.")
                    .font(.system(size: 12)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("Address to come back to").font(.system(size: 13)).foregroundStyle(Theme.quiet)
                    Text(connectors.returnAddress).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.ink)
                        .textSelection(.enabled)
                }
                let signIn = {
                    if !clientID.trimmed.isEmpty { connectors.setApp(id, clientID: clientID.trimmed, secret: secret) }
                }
                field("Client ID", $clientID, "Client ID", isSecret: false, signIn)
                field("Client secret", $secret, "Client secret, only if it gave you one", signIn)
                Button("Sign In", action: signIn).buttonStyle(.main).disabled(clientID.trimmed.isEmpty)
            }
        }
    }

    private func field(
        _ title: String, _ text: Binding<String>, _ prompt: String, isSecret: Bool = true, _ done: @escaping () -> Void
    ) -> some View {
        PromptField(title, text: text, prompt: prompt, isSecret: isSecret, inset: 10).textFieldStyle(.plain)
            .font(.system(size: 13)).foregroundStyle(Theme.ink).autocorrectionDisabled().onSubmit(done).accessibilityLabel(title)
            .padding(.horizontal, 10).frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.input).strokeBorder(Theme.hairline))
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
            if skill.offIn.contains(profile.id) { return notify(Notice(text: "\(skill.skill.title) is off in this profile")) }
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
                Button("Open…") { shell.openGallery(.part(.connectors)) }
            } label: {
                Text("Skills and connectors")
                Text(
                    "\(skills == 1 ? "1 skill" : "\(skills) skills"), \(connectors == 1 ? "1 connector" : "\(connectors) connectors")"
                )
                .font(.caption).foregroundStyle(Theme.quiet)
            }
        } header: {
            Text("Gallery")
        } footer: {
            Text(
                "A chat uses a connector only when you choose it. AI may look things up by itself. Everything else asks you first."
            )
            .modifier(SettingsFooter())
        }
    }
}
