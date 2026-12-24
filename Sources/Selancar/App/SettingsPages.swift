import SelancarCore
import SwiftUI

/// What opens at the start, where files go, and other browsers. Part of General.
struct EverydaySettings: View {
    let shell: ShellModel
    let center: WindowCenter
    @State private var start = Preferences.startChoice
    @State private var folder = DownloadCenter.folder
    @State private var asks = DownloadCenter.asksWhere

    var body: some View {
        Section {
            SettingPicker("When Selancar starts", selection: $start) {
                Text("Open my last tabs").tag(StartChoice.lastTabs)
                Text("Open a new tab").tag(StartChoice.newTab)
            }
            .onChange(of: start) { Preferences.startChoice = start }
        } footer: {
            Text("Pinned tabs always come back, and after a crash everything does.").modifier(SettingsFooter())
        }
        .settings(.start)
        Section("Downloads") {
            SettingRow("Save to") {
                Button(FileManager.default.displayName(atPath: folder.path)) { chooseFolder() }.help(folder.path)
            }
            SwitchRow(title: "Ask where to save", detail: "Before each download", isOn: asks) {
                asks = $0
                DownloadCenter.asksWhere = $0
            }
        }
        .settings(.downloads)
        Section("Other browsers") {
            SettingRow("Bookmarks, history and open tabs") { Button("Import…") { shell.openImport() } }
            FollowRow(shell: shell, follower: center.follower)
        }
        .settings(.importing)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = folder
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        DownloadCenter.folder = url
        folder = url
    }
}

private struct FollowRow: View {
    let shell: ShellModel
    let follower: ChromeFollower
    @State private var sources: [OtherBrowser.Profile] = []

    var body: some View {
        let following = follower.following
        Group {
            SwitchRow(
                title: "Keep up to date from Chrome", detail: detail, isOn: following != nil,
                isAvailable: following != nil || (!sources.isEmpty && !shell.space.isPrivate)
            ) { isOn in
                if isOn, let source = sources.first {
                    follower.follow(source, into: shell.space.profile.id)
                } else {
                    follower.stop()
                }
            }
            if let following, sources.count > 1 {
                SettingPicker(
                    "Chrome profile",
                    selection: Binding(
                        get: { following.source.id },
                        set: { id in
                            if let source = sources.first(where: { $0.id == id }) {
                                follower.follow(source, into: following.target)
                            }
                        })
                ) { ForEach(sources) { Text($0.name).tag($0.id) } }
            }
        }
        .task { sources = await Importer.profiles(of: ChromeFollower.browser) }
    }

    private var detail: String {
        guard let following = follower.following else {
            return sources.isEmpty ? "Chrome was not found on this Mac" : "New bookmarks and history, once an hour"
        }
        if follower.isUpdating { return "Updating…" }
        guard let last = following.last else { return "Once an hour" }
        return
            "Last updated \(last.formatted(date: Calendar.current.isDateInToday(last) ? .omitted : .abbreviated, time: .shortened))"
    }
}

/// Part of Tabs.
struct SleepSettings: View {
    let look: LookSettings
    let sites: SiteSettings
    /// The engine decides when.
    let hasClock: Bool
    @State private var site = ""
    @State private var isWrong = false

    var body: some View {
        Section {
            SettingPicker("Memory saving", selection: Binding(get: { look.memorySaving }, set: { look.set($0) })) {
                ForEach(MemorySaving.allCases) { Text($0.title).tag($0) }
            }
        } footer: {
            Text(
                look.memorySaving == .off
                    ? "Tabs never sleep. That needs more memory."
                    : "\(look.memorySaving.summary(byChromium: hasClock)) without use, sooner when memory runs short. They come back where you left them. "
                        + "Pages that play, record, or hold text you typed stay awake."
            )
            .modifier(SettingsFooter())
        }
        .settings(.sleep)
        if look.memorySaving != .off {
            Section("Always awake") {
                ForEach(sites.rules.awake, id: \.self) { site in
                    SettingRow(site) {
                        Button("Remove") { sites.change { $0.allowSleep(site) } }.accessibilityLabel("Remove \(site)")
                    }
                }
                LabeledContent {
                    Button("Add") { add() }.disabled(site.isEmpty)
                } label: {
                    PromptField("Site", text: $site, prompt: "mail.example.com").accessibilityLabel("Site").onSubmit(add)
                        .foregroundStyle(isWrong ? Theme.warning : Theme.ink).quietField()
                }
            }
            .settings(.sleep)
            .onChange(of: site) { isWrong = false }
        }
    }

    private func add() {
        if sites.change({ $0.keepAwake(site) }) { site = "" } else { isWrong = true }
    }
}

struct PrivacySettings: View {
    let shell: ShellModel
    let center: WindowCenter
    @State private var range = HistoryRange.hour
    @State private var kinds: Set<Space.Clearing> = [.history, .siteData]
    @State private var isAsking = false
    @State private var isBusy = false
    @State private var isDone = false

    var body: some View {
        let space = shell.space
        Section {
            SettingPicker("Time", selection: $range) { ForEach(HistoryRange.allCases) { Text($0.title).tag($0) } }
            ForEach(Space.Clearing.allCases) { kind in
                SwitchRow(title: kind.rawValue, detail: "", isOn: kinds.contains(kind)) {
                    if $0 { kinds.insert(kind) } else { kinds.remove(kind) }
                }
            }
            SettingRow(isDone ? "Cleared" : isBusy ? "Clearing…" : "Bookmarks and downloaded files stay") {
                Button("Clear…") { isAsking = true }.disabled(kinds.isEmpty || isBusy)
            }
            .confirmationDialog("Clear \(range.title.lowercased())?", isPresented: $isAsking) {
                Button("Clear", role: .destructive) { clear() }
            } message: {
                Text(kinds.contains(.siteData) ? "Sites will ask you to sign in again." : "This cannot be undone.")
            }
        } header: {
            Text(
                space.isPrivate
                    ? "Clear browsing data of this private window"
                    : center.hasSeveralProfiles ? "Clear browsing data of \(space.profile.displayName)" : "Clear browsing data")
        }
        .settings(.privacy)
        .onChange(of: range) { isDone = false }
        .onChange(of: kinds) { isDone = false }
        if let playback = space.playback { PlaybackSettings(playback: playback) { _ = shell.store.open($0, from: .pointer) } }
        WarningSettings(engine: space.engine)
        NameSettings(engine: space.engine)
        DeviceSettings(engine: space.engine)
        SitePermissionRows(sites: space.sites)
        // Chromium's own page has what people seldom need. Every value is there only once, so the two never disagree.
        if space.engine.choices != nil {
            Section {
                SettingRow("More engine settings", "Certificates, languages, fonts and other rare things") {
                    Button("Open") { shell.openEngineSettings() }.accessibilityLabel("Open more engine settings")
                }
            }
        }
    }

    private func clear() {
        isBusy = true
        Task {
            await shell.space.clear(kinds, range)
            isBusy = false
            isDone = true
        }
    }
}

private struct SitePermissionRows: View {
    let sites: SiteSettings

    private struct Row: Identifiable {
        let site: String, kind: SitePermission, isAllowed: Bool
        var id: String { site + kind.rawValue }
        var name: String { URL(string: site)?.siteName ?? site }
    }

    var body: some View {
        let rows = sites.permissions.sorted { $0.key < $1.key }.flatMap { site, answers in
            answers.sorted { $0.key.rawValue < $1.key.rawValue }.map { Row(site: site, kind: $0.key, isAllowed: $0.value) }
        }
        Section {
            if rows.isEmpty {
                Text("No site has asked yet.").foregroundStyle(Theme.quiet)
            }
            ForEach(rows) { row in
                LabeledContent {
                    ChoiceMenu(
                        "\(row.name) \(row.kind.title)",
                        selection: Binding(
                            get: { Bool?.some(row.isAllowed) },
                            set: { answer in sites.setPermission(answer, [row.kind], for: row.site) })
                    ) {
                        Text("Allow").tag(Bool?.some(true))
                        Text("Don’t allow").tag(Bool?.some(false))
                        Divider()
                        Text("Ask again").tag(Bool?.none)
                    }
                } label: {
                    Label {
                        Text(row.name) + Text("  \(row.kind.title)").foregroundStyle(Theme.quiet)
                    } icon: {
                        Sign(row.kind.symbol).foregroundStyle(Theme.symbol).frame(width: 20)
                    }
                    .help(row.site)
                }
                .setting("\(row.name) \(row.kind.title)")
            }
        } header: {
            Text("What sites may use")
        } footer: {
            Text(
                "A site asks before it uses your camera, microphone or location, sends notifications, or needs something else of your Mac."
            )
            .modifier(SettingsFooter())
        }
        .settings(.permissions)
    }
}

struct ProfileSettings: View {
    let shell: ShellModel
    let center: WindowCenter
    @State private var removed: Profile?
    @State private var proxied: Profile?

    var body: some View {
        Section {
            ForEach(center.profiles.all) { profile in
                HStack(spacing: 10) {
                    Menu {
                        ForEach(TabGroup.Color.allCases, id: \.self) { color in
                            Button(color.rawValue.capitalized) { change(profile) { $0.color = color } }
                        }
                    } label: {
                        ProfileMark(profile: profile, size: 24)
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("Color of \(profile.displayName)")
                    ProfileName(name: profile.name) { name in change(profile) { $0.name = name } }
                    Button("Proxy…") { proxied = profile }.accessibilityLabel("Proxy of \(profile.displayName)")
                    Button("Open") { center.show(profile.id) }.accessibilityLabel("Open \(profile.displayName)")
                    if center.hasSeveralProfiles {
                        Button("Delete…") { removed = profile }.accessibilityLabel("Delete \(profile.displayName)")
                    }
                }
            }
            if center.hasSeveralProfiles {
                SwitchRow(
                    title: "Glow in the profile's color", detail: "At the top of the sidebar",
                    isOn: center.look.glowsInProfileColor
                ) {
                    center.look.setGlowsInProfileColor($0)
                }
                // Sites are added in the menu of a tab. Here they can be looked through and changed.
                ForEach(center.profiles.sites.keys.sorted(), id: \.self) { site in
                    SettingPicker(
                        "Always open \(site) in",
                        selection: Binding(get: { center.profiles.sites[site] }, set: { center.setHome(of: site, $0) })
                    ) {
                        ForEach(center.profiles.all) { profile in Text(profile.displayName).tag(Profile.ID?.some(profile.id)) }
                        Divider()
                        Text("The profile in view").tag(Profile.ID?.none)
                    }
                }
            }
            SettingRow("Keep something apart") {
                Button("Add Profile") { center.addProfile(center.hasSeveralProfiles ? "" : "Work") }
            }
        } footer: {
            Text(
                (center.ai.isOn(.chat)
                    ? "Each profile has its own tabs, history, bookmarks, sign-ins and chats, so work and personal stay apart. "
                    : "Each profile has its own tabs, history, bookmarks and sign-ins, so work and personal stay apart. ")
                    + "Open a private window when nothing should be kept."
            )
            .modifier(SettingsFooter())
        }
        .settings(.profiles)
        .sheet(item: $proxied) { profile in
            ProxyEditor(profile: profile, proxy: center.proxy(of: profile)) { center.proxyChanged(of: profile.id) }
        }
        .confirmationDialog(
            "Delete \(removed?.displayName ?? "")?",
            isPresented: Binding(get: { removed != nil }, set: { if !$0 { removed = nil } }),
            presenting: removed
        ) { profile in
            Button("Delete", role: .destructive) { Task { await center.remove(profile.id) } }
        } message: { profile in
            Text(center.whatGoes(with: profile.id))
        }
    }

    private func change(_ profile: Profile, _ body: (inout Profile) -> Void) {
        var profile = profile
        body(&profile)
        center.update(profile)
    }
}

/// The name of a profile stands in every window and in a file, so it is changed after typing and not with every letter.
private struct ProfileName: View {
    let name: String
    let change: (String) -> Void
    @State private var text = ""

    var body: some View {
        TextField("Name", text: $text)
            .multilineTextAlignment(.leading).accessibilityLabel("Name of the profile").quietField()
            .onChange(of: name, initial: true) { _, name in if text != name { text = name } }
            .task(id: text) {
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { save() }
            }
            .onSubmit(save)
            .onDisappear(perform: save)
    }

    private func save() { if text != name { change(text) } }
}
