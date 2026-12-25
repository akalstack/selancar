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
            SettingPicker(say("When Selancar starts"), selection: $start) {
                Text(say("Open my last tabs")).tag(StartChoice.lastTabs)
                Text(say("Open a new tab")).tag(StartChoice.newTab)
            }
            .onChange(of: start) { Preferences.startChoice = start }
        } footer: {
            Text(say("Pinned tabs always come back, and after a crash everything does.")).modifier(SettingsFooter())
        }
        .settings(.start)
        Section(say("Downloads")) {
            SettingRow(say("Save to")) {
                Button(FileManager.default.displayName(atPath: folder.path)) { chooseFolder() }.help(folder.path)
            }
            SwitchRow(title: say("Ask where to save"), detail: say("Before each download"), isOn: asks) {
                asks = $0
                DownloadCenter.asksWhere = $0
            }
        }
        .settings(.downloads)
        Section(say("Other browsers")) {
            SettingRow(say("Bookmarks, history, tabs, passwords and sign-ins")) { Button(say("Import…")) { shell.openImport() } }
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
        panel.prompt = say("Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        DownloadCenter.folder = url
        folder = url
    }
}

private struct FollowRow: View {
    let shell: ShellModel
    let follower: ChromeFollower
    @State private var sources: [OtherBrowser.Profile] = []
    @State private var isRefused = false

    var body: some View {
        let following = follower.following
        Group {
            SwitchRow(
                title: say("Keep up to date from Chrome"), detail: detail, isOn: following != nil,
                isAvailable: following != nil || ((!sources.isEmpty || isRefused) && !shell.space.isPrivate)
            ) { isOn in
                if isOn, isRefused {
                    Task { await open() }
                } else if isOn, let source = sources.first {
                    follower.follow(source, into: shell.space.profile.id)
                } else {
                    follower.stop()
                }
            }
            if let following, sources.count > 1 {
                SettingPicker(
                    say("Chrome profile"),
                    selection: Binding(
                        get: { following.source.id },
                        set: { id in
                            if let source = sources.first(where: { $0.id == id }) {
                                follower.follow(source, into: following.target)
                            }
                        })
                ) { ForEach(sources) { Text($0.name).tag($0.id) } }
            }
            if following != nil, isRefused || follower.isRefused {
                SettingRow(say("macOS closed the folder of Chrome again")) {
                    Button(say("Allow Access")) { Task { await open() } }
                }
            }
        }
        .task { await look() }
    }

    private func look() async {
        isRefused = await Importer.access(to: ChromeFollower.browser) == .refused
        sources = isRefused ? [] : await Importer.profiles(of: ChromeFollower.browser)
    }

    /// After a click, and only for this folder.
    private func open() async {
        let door = ChromeFollower.browser.door(in: AppFolders.otherBrowsers)
        guard
            let chosen = SetupModel.askForFolder(
                door, say("macOS keeps this folder closed. Allow access, so Selancar can bring new bookmarks and history.")),
            OtherBrowser.isSame(chosen, door)
        else { return }
        await look()
        guard !isRefused else { return }
        if follower.following != nil {
            await follower.update()
        } else if let source = sources.first {
            follower.follow(source, into: shell.space.profile.id)
        }
    }

    private var detail: String {
        guard let following = follower.following else {
            return sources.isEmpty && !isRefused
                ? say("Chrome was not found on this Mac") : say("New bookmarks and history, once an hour")
        }
        if follower.isUpdating { return say("Updating…") }
        guard let last = following.last else { return say("Once an hour") }
        return
            say(
                "Last updated \(last.formatted(date: Calendar.current.isDateInToday(last) ? .omitted : .abbreviated, time: .shortened))"
            )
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
            SettingPicker(say("Memory saving"), selection: Binding(get: { look.memorySaving }, set: { look.set($0) })) {
                ForEach(MemorySaving.allCases) { Text($0.title).tag($0) }
            }
        } footer: {
            Text(
                look.memorySaving == .off
                    ? say("Tabs never sleep. That needs more memory.")
                    : say(
                        "\(look.memorySaving.summary(byChromium: hasClock)) without use, sooner when memory runs short. They come back where you left them. Pages that play, record, or hold text you typed stay awake."
                    )
            )
            .modifier(SettingsFooter())
        }
        .settings(.sleep)
        if look.memorySaving != .off {
            Section(say("Always awake")) {
                ForEach(sites.rules.awake, id: \.self) { site in
                    SettingRow(site) {
                        Button(say("Remove")) { sites.change { $0.allowSleep(site) } }.accessibilityLabel(say("Remove \(site)"))
                    }
                }
                LabeledContent {
                    Button(say("Add")) { add() }.disabled(site.isEmpty)
                } label: {
                    PromptField(say("Site"), text: $site, prompt: "mail.example.com").accessibilityLabel(say("Site")).onSubmit(
                        add
                    )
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
            SettingPicker(say("Time"), selection: $range) { ForEach(HistoryRange.allCases) { Text($0.title).tag($0) } }
            ForEach(Space.Clearing.allCases) { kind in
                SwitchRow(title: kind.title, detail: "", isOn: kinds.contains(kind)) {
                    if $0 { kinds.insert(kind) } else { kinds.remove(kind) }
                }
            }
            SettingRow(isDone ? say("Cleared") : isBusy ? say("Clearing…") : say("Bookmarks and downloaded files stay")) {
                Button(say("Clear…")) { isAsking = true }.disabled(kinds.isEmpty || isBusy)
            }
            .confirmationDialog(range.question, isPresented: $isAsking) {
                Button(say("Clear"), role: .destructive) { clear() }
            } message: {
                Text(kinds.contains(.siteData) ? say("Sites will ask you to sign in again.") : say("This cannot be undone."))
            }
        } header: {
            Text(
                space.isPrivate
                    ? say("Clear browsing data of this private window")
                    : center.hasSeveralProfiles
                        ? say("Clear browsing data of \(space.profile.displayName)") : say("Clear browsing data"))
        }
        .settings(.privacy)
        .onChange(of: range) { isDone = false }
        .onChange(of: kinds) { isDone = false }
        if let playback = space.playback { PlaybackSettings(playback: playback) { _ = shell.store.open($0, from: .pointer) } }
        BlockingSettings(blocking: space.blocking)
        WarningSettings(engine: space.engine)
        NameSettings(engine: space.engine)
        DeviceSettings(engine: space.engine)
        SitePermissionRows(sites: space.sites)
        // Chromium's own page has what people seldom need. Every value is there only once, so the two never disagree.
        if space.engine.choices != nil {
            Section {
                SettingRow(say("More engine settings"), say("Certificates, languages, fonts and other rare things")) {
                    EngineSettingButton(label: say("Open more engine settings")) { shell.openEngineSettings() }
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
                Text(say("No site has asked yet.")).foregroundStyle(Theme.quiet)
            }
            ForEach(rows) { row in
                LabeledContent {
                    ChoiceMenu(
                        "\(row.name) \(row.kind.title)",
                        selection: Binding(
                            get: { Bool?.some(row.isAllowed) },
                            set: { answer in sites.setPermission(answer, [row.kind], for: row.site) })
                    ) {
                        Text(say("Allow")).tag(Bool?.some(true))
                        Text(say("Don’t allow")).tag(Bool?.some(false))
                        Divider()
                        Text(say("Ask again")).tag(Bool?.none)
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
            Text(say("What sites may use"))
        } footer: {
            Text(
                say(
                    "A site asks before it uses your camera, microphone or location, sends notifications, or needs something else of your Mac."
                )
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
                            Button(color.title) { change(profile) { $0.color = color } }
                        }
                    } label: {
                        ProfileMark(profile: profile, size: 24)
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(say("Color of \(profile.displayName)"))
                    ProfileName(name: profile.name) { name in change(profile) { $0.name = name } }
                    Button(say("Proxy…")) { proxied = profile }.accessibilityLabel(say("Proxy of \(profile.displayName)"))
                    Button(say("Open")) { center.show(profile.id) }.accessibilityLabel(say("Open \(profile.displayName)"))
                    if center.hasSeveralProfiles {
                        Button(say("Delete…")) {
                            Task {
                                await center.readWhatGoes(with: profile.id)
                                removed = profile
                            }
                        }.accessibilityLabel(say("Delete \(profile.displayName)"))
                    }
                }
            }
            if center.hasSeveralProfiles {
                SwitchRow(
                    title: say("Glow in the profile's color"), detail: say("At the top of the sidebar"),
                    isOn: center.look.glowsInProfileColor
                ) {
                    center.look.setGlowsInProfileColor($0)
                }
                // Sites are added in the menu of a tab. Here they can be looked through and changed.
                ForEach(center.profiles.sites.keys.sorted(), id: \.self) { site in
                    SettingPicker(
                        say("Always open \(site) in"),
                        selection: Binding(get: { center.profiles.sites[site] }, set: { center.setHome(of: site, $0) })
                    ) {
                        ForEach(center.profiles.all) { profile in Text(profile.displayName).tag(Profile.ID?.some(profile.id)) }
                        Divider()
                        Text(say("The profile in view")).tag(Profile.ID?.none)
                    }
                }
            }
            SettingRow(say("Keep something apart")) {
                Button(say("Add Profile")) { center.addProfile(center.hasSeveralProfiles ? "" : say("Work")) }
            }
        } footer: {
            Text(
                center.ai.isOn(.chat)
                    ? say(
                        "Each profile has its own tabs, history, bookmarks, sign-ins and chats, so work and personal stay apart. Open a private window when nothing should be kept."
                    )
                    : say(
                        "Each profile has its own tabs, history, bookmarks and sign-ins, so work and personal stay apart. Open a private window when nothing should be kept."
                    )
            )
            .modifier(SettingsFooter())
        }
        .settings(.profiles)
        .sheet(item: $proxied) { profile in
            ProxyEditor(profile: profile, proxy: center.proxy(of: profile)) { center.proxyChanged(of: profile.id) }
        }
        .confirmationDialog(
            say("Delete \(removed?.displayName ?? "")?"),
            isPresented: Binding(get: { removed != nil }, set: { if !$0 { removed = nil } }),
            presenting: removed
        ) { profile in
            Button(say("Delete"), role: .destructive) { Task { await center.remove(profile.id) } }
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
        TextField(say("Name"), text: $text)
            .multilineTextAlignment(.leading).accessibilityLabel(say("Name of the profile")).quietField()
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
