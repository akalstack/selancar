import SelancarAI
import SelancarCore
import SwiftUI

/// Everything about AI in one place: the switches, who can answer, and what it may do.
struct AISettingsView: View {
    let shell: ShellModel

    var body: some View {
        if let center = shell.center { ModelSettings(shell: shell, center: center) }
        // The one place where AI is still named when it is off: here it can be turned on again.
        Section {
            AISwitches(ai: shell.ai, explains: true)
        } footer: {
            Text(say("On means ready, not running. AI starts with the first question.")).modifier(SettingsFooter())
        }
        if shell.ai.isOn(.chat) { WritingSettings(look: shell.look) }
        if let center = shell.center {
            if shell.ai.isOn(.chat) { ThemePicturesSetting(center: center) }
            WhoAnswers(center: center)
            if center.shared.otherApps.isAvailable, !shell.space.isPrivate {
                OtherAppsSettings(shell: shell, apps: center.shared.otherApps)
            }
            if shell.hasRoutines { RoutineSettings(shell: shell, routines: center.routines) }
            MemorySettings(shell: shell, memory: center.memory)
            Permissions(center: center, shell: shell)
            if !shell.space.isPrivate { ReplaySettings(replays: center.shared.replays) }
            GallerySettings(shell: shell)
        } else if shell.hasRoutines, let routines = shell.profile.routines {
            // Those that only run a macro go on.
            RoutineSettings(shell: shell, routines: routines)
        }
    }
}

/// The keys of the input.
private struct WritingSettings: View {
    let look: LookSettings

    var body: some View {
        Section {
            SettingPicker(
                say("While AI works, Return"),
                selection: Binding(get: { look.sendsWhenDone }, set: { look.setSendsWhenDone($0) }),
                isSideBySide: true
            ) {
                Text(say("Sends now")).tag(false)
                Text(say("Sends when done")).tag(true)
            }
            SwitchRow(title: say("Return makes a new line"), detail: "", isOn: look.returnMakesNewLine) {
                look.setReturnMakesNewLine($0)
            }
        } header: {
            Text(say("Writing"))
        } footer: {
            Text(
                look.returnMakesNewLine
                    ? say(
                        "In a chat, Command-Return sends, and Shift-Command-Return does the other of the two. In a new tab, Return still opens and asks."
                    )
                    : say("Command-Return does the other of the two. Shift-Return and Option-Return make a new line.")
            )
            .modifier(SettingsFooter())
        }
    }
}

private struct WhoAnswers: View {
    let center: AICenter
    @State private var isAdding = false
    @State private var new: [AIProvider] = []

    var body: some View {
        Section {
            ForEach(AICore.apps) { AIAppRow(center: center, provider: $0) }
            if let failure = center.failure { Text(failure).foregroundStyle(Theme.warning) }
        } header: {
            HStack {
                Text(say("AI apps on this Mac"))
                Spacer()
                if center.looking.isEmpty {
                    WordLink(title: say("Look Again")) { Task { await center.look() } }
                } else {
                    ProgressView().controlSize(.small)
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if !new.isEmpty {
                    Text(say("New: \(say(all: new.map(\.title)))."))
                }
                Text(
                    say(
                        "Selancar uses the login and plan these apps already have, unless you give it a key. It never sees their passwords."
                    )
                )
            }
            .modifier(SettingsFooter())
        }
        .onAppear {
            // Told once.
            new = AICore.newApps()
            AICore.rememberApps()
        }
        .task { await center.look() }
        Section {
            ForEach(center.sources.filter { $0.provider == .other }) { source in
                LabeledContent {
                    HStack(spacing: 10) {
                        Button(say("Remove")) { if let id = source.connection { Task { await center.removeAPI(id) } } }
                        SwitchButton(title: source.name, isOn: !source.isOff) { isOn in
                            if let id = source.connection { Task { await center.setOn(isOn, api: id) } }
                        }
                    }
                } label: {
                    Text(source.name)
                    Text(details(source)).words(12).foregroundStyle(Theme.quiet)
                }
            }
            if showsOpenCode { OpenCodeRow(helper: center.shared.openCode) }
            LabeledContent {
                Button(say("Add a Model…")) { isAdding = true }
            } label: {
                Text(say("Local model or API"))
                Text(say("Ollama, LM Studio, OpenAI, Anthropic and others")).words(12).foregroundStyle(Theme.quiet)
            }
        } header: {
            Text(say("Added models"))
        } footer: {
            Text(say("Keys are kept in the Mac's Keychain.")).modifier(SettingsFooter())
        }
        .sheet(isPresented: $isAdding) { AddModel(center: center) { isAdding = false }.asSheet() }
    }

    /// Only where something needs it, or could be removed.
    private var showsOpenCode: Bool {
        let helper = center.shared.openCode
        return helper.isHere || helper.progress != nil
            || center.sources.contains { $0.provider == .other || $0.way == .key && $0.version == nil }
    }

    private func details(_ source: AISource) -> String {
        if source.isOff { return say("Off") }
        let models = source.models.count == 1 ? source.models[0].name : say("\(source.models.count) models")
        return [models, source.place, source.models.allSatisfy(\.canAct) ? nil : say("some only read")].compactMap { $0 }
            .joined(separator: ", ")
    }
}

private struct Permissions: View {
    let center: AICenter
    let shell: ShellModel
    @State private var isDeleting = false

    var body: some View {
        let sites = center.rules?.alwaysAllowedSites ?? []
        Section {
            SettingPicker(
                say("What it may do in new chats"),
                selection: Binding(
                    get: { Permission(center.settings?.defaultMode ?? .auto) },
                    set: { choice in if let mode = choice.mode { center.changeSettings { $0.defaultMode = mode } } })
            ) {
                // Full access is only ever given to one task.
                ForEach(Permission.allCases.filter { $0 != .fullAccess }, id: \.self) { Text($0.title).tag($0) }
            }
            // Like a site, it is only ever allowed on a card.
            if center.rules?.historyAllowed == true {
                SettingRow(say("Search my history")) {
                    Button(say("Remove")) { center.changeRules { $0.historyAllowed = false } }
                        .accessibilityLabel(say("Stop AI from searching my history"))
                }
            }
            ForEach(sites, id: \.self) { site in
                SettingRow(site) {
                    Button(say("Remove")) { center.changeRules { $0.alwaysAllowedSites.removeAll { $0 == site } } }
                        .accessibilityLabel(say("Remove \(site)"))
                }
            }
            if sites.isEmpty { Text(say("No site is always allowed")).foregroundStyle(Theme.quiet) }
        } header: {
            Text(say("What AI may do without asking"))
        } footer: {
            Text(
                say(
                    "Sites come here when you choose “Always on this site”, and your history once you allow it. Buying, sending and deleting still ask."
                )
            )
            .modifier(SettingsFooter())
        }
        Section {
            SettingRow(say("Chats on this Mac")) {
                Button(say("Delete All…"), role: .destructive) { isDeleting = true }
            }
        }
        .confirmationDialog(say("Delete all chats?"), isPresented: $isDeleting) {
            Button(say("Delete All Chats"), role: .destructive) { shell.chats?.deleteAll() }
        } message: {
            Text(say("This cannot be undone."))
        }
    }
}

/// Finds local apps by itself. For the rest: a name, an address and perhaps a key. Nothing is added before it was tried.
private struct AddModel: View {
    let center: AICenter
    let close: () -> Void
    @State private var local: [LocalApp] = []
    @State private var name = ""
    @State private var address = ""
    @State private var key = ""
    @State private var report: TestReport?
    @State private var problem: String?
    @State private var isBusy = false
    @State private var work: Task<Void, Never>?

    private static let known = [
        ("OpenAI", "https://api.openai.com/v1"), ("Anthropic", "https://api.anthropic.com/v1"),
        ("OpenRouter", "https://openrouter.ai/api/v1"),
        ("Google Gemini", "https://generativelanguage.googleapis.com/v1beta/openai"),
    ]

    var body: some View {
        SheetForm(title: say("Add a model"), width: 460, height: 500) {
            Section {
                ForEach(local, id: \.address) { app in
                    LabeledContent {
                        Button(say("Use")) { fill(app.name, app.address, tests: true) }
                    } label: {
                        Text(app.name)
                        Text(say("Running on this Mac")).words(12).foregroundStyle(Theme.quiet)
                    }
                }
                SettingRow(say("Online service")) {
                    Menu {
                        ForEach(Self.known, id: \.0) { service in
                            Button(service.0) { fill(service.0, service.1, tests: false) }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Text(say("Choose"))
                            Sign("chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Theme.symbol).accessibilityHidden(true)
                        }
                    }
                    .menuStyle(.button).menuIndicator(.hidden).fixedSize()
                }
            }
            Section {
                SettingField(say("Name"), text: $name, prompt: say("My model"))
                SettingField(say("Address"), text: $address, prompt: "http://127.0.0.1:11434")
                SettingField(say("Key"), text: $key, prompt: say("Only if it needs one"), isSecret: true)
            } footer: {
                Text(destination).modifier(SettingsFooter())
            }
            Section { result }
        } buttons: {
            Spacer()
            Button(say("Cancel"), role: .cancel) {
                work?.cancel(); close()
            }.keyboardShortcut(.cancelAction)
            if report?.problem == nil, report != nil {
                Button(say("Add"), action: add).buttonStyle(.main).keyboardShortcut(.defaultAction)
            } else {
                Button(say("Test"), action: test).buttonStyle(.main).keyboardShortcut(.defaultAction).disabled(
                    address.isEmpty || isBusy)
            }
        }
        .task { local = await center.localApps() }
        .onChange(of: [address, key]) {
            report = nil
            problem = nil
        }
    }

    /// Said before anything is sent.
    private var destination: String {
        guard !address.isEmpty else { return say("Your questions and what AI reads go to this address.") }
        return say("Your questions and what AI reads go to: \(AICore.place(of: address)).")
    }

    @ViewBuilder private var result: some View {
        if isBusy {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(say("Trying it…")).foregroundStyle(Theme.quiet)
            }
        } else if let problem {
            Label(problem, sign: "exclamationmark.triangle").foregroundStyle(Theme.warning)
        } else if let report {
            check(say("It answers"), true)
            check(say(report.models.count, "1 model", "\(report.models.count) models"), true)
            if let model = report.model {
                check(
                    model.canAct == false ? say("\(model.id) can only read and chat") : say("\(model.id) can use pages"),
                    model.canAct != false)
                check(
                    model.readsPictures == true ? say("It reads pictures") : say("It does not read pictures"),
                    model.readsPictures == true)
            }
        } else {
            Text(say("Test checks the connection, finds the models and tries a small action.")).foregroundStyle(Theme.quiet)
        }
    }

    private func check(_ text: String, _ isGood: Bool) -> some View {
        Label(text, sign: isGood ? "checkmark" : "minus").foregroundStyle(isGood ? Theme.ink : Theme.quiet)
    }

    private func fill(_ name: String, _ address: String, tests: Bool) {
        self.name = name
        self.address = address
        if tests { test() }
    }

    private func test() {
        isBusy = true
        problem = nil
        report = nil
        work = Task {
            defer { isBusy = false }
            do {
                let next = try await center.testAPI(address: address, key: key.isEmpty ? nil : key)
                guard !Task.isCancelled else { return }
                report = next
                problem = next.problem?.text
            } catch {
                problem = AICenter.words(error)
            }
        }
    }

    private func add() {
        guard let report else { return }
        Task {
            do {
                try await center.addAPI(
                    name: name.isEmpty ? report.place : name, report: report, address: address, key: key.isEmpty ? nil : key)
                close()
            } catch {
                self.report = nil
                problem = AICenter.words(error)
            }
        }
    }
}

/// Below a group, on the same left edge as its titles.
struct SettingsFooter: ViewModifier {
    func body(content: Content) -> some View {
        content.words(11).foregroundStyle(Theme.quiet).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
