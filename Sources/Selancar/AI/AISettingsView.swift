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
            AISwitches(ai: shell.ai)
        } footer: {
            Text("On means ready, not running. AI starts with the first question.").modifier(SettingsFooter())
        }
        if shell.ai.isOn(.chat) { WritingSettings(look: shell.look) }
        if let center = shell.center {
            WhoAnswers(center: center)
            if shell.ai.isOn(.connectors) { ConnectorSettings(connectors: center.connectors) }
            if shell.hasRoutines { RoutineSettings(shell: shell, routines: center.routines) }
            MemorySettings(shell: shell, memory: center.memory)
            Permissions(center: center, shell: shell)
            SkillSettings(shell: shell, skills: center.shared.skills)
        }
    }
}

/// The keys of the input.
private struct WritingSettings: View {
    let look: LookSettings

    var body: some View {
        Section {
            SettingPicker(
                "While AI works, Return", selection: Binding(get: { look.sendsWhenDone }, set: { look.setSendsWhenDone($0) })
            ) {
                Text("Sends now").tag(false)
                Text("Sends when done").tag(true)
            }
            Toggle(
                "Return makes a new line",
                isOn: Binding(get: { look.returnMakesNewLine }, set: { look.setReturnMakesNewLine($0) }))
        } header: {
            Text("Writing")
        } footer: {
            Text(
                look.returnMakesNewLine
                    ? "In a chat, Command-Return sends, and Shift-Command-Return does the other of the two. In a new tab, Return still opens and asks."
                    : "Command-Return does the other of the two. Shift-Return and Option-Return make a new line."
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
                Text("AI apps on this Mac")
                Spacer()
                if center.looking.isEmpty {
                    Button("Look Again") { Task { await center.look() } }.buttonStyle(.link).font(.callout)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if !new.isEmpty {
                    Text("New: \(new.map(\.title).formatted(.list(type: .and).locale(Locale(identifier: "en")))).")
                }
                Text(
                    "Selancar uses the login and plan these apps already have, unless you give it a key. It never sees their passwords."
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
                        Button("Remove") { if let id = source.connection { Task { await center.removeAPI(id) } } }
                        SwitchButton(title: source.name, isOn: !source.isOff) { isOn in
                            if let id = source.connection { Task { await center.setOn(isOn, api: id) } }
                        }
                    }
                } label: {
                    Text(source.name)
                    Text(details(source)).font(.caption).foregroundStyle(Theme.quiet)
                }
            }
            if showsOpenCode { OpenCodeRow(helper: center.shared.openCode) }
            LabeledContent {
                Button("Add a Model…") { isAdding = true }
            } label: {
                Text("Local model or API")
                Text("Ollama, LM Studio, OpenAI, Anthropic and others").font(.caption).foregroundStyle(Theme.quiet)
            }
        } header: {
            Text("Added models")
        } footer: {
            Text("Keys are kept in the Mac's Keychain.").modifier(SettingsFooter())
        }
        .sheet(isPresented: $isAdding) { AddModel(center: center) { isAdding = false }.labeledContentStyle(.automatic) }
    }

    /// Only where something needs it, or could be removed.
    private var showsOpenCode: Bool {
        let helper = center.shared.openCode!
        return helper.isHere || helper.progress != nil
            || center.sources.contains { $0.provider == .other || $0.way == .key && $0.version == nil }
    }

    private func details(_ source: AISource) -> String {
        if source.isOff { return "Off" }
        let models = source.models.count == 1 ? source.models[0].name : "\(source.models.count) models"
        return [models, source.place, source.models.allSatisfy(\.canAct) ? nil : "some only read"].compactMap { $0 }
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
                "What it may do in new chats",
                selection: Binding(
                    get: { Permission(center.settings?.defaultMode ?? .auto) },
                    set: { choice in if let mode = choice.mode { center.changeSettings { $0.defaultMode = mode } } })
            ) {
                // Full access is only ever given to one task.
                ForEach(Permission.allCases.filter { $0 != .fullAccess }, id: \.self) { Text($0.title).tag($0) }
            }
            // Like a site, it is only ever allowed on a card.
            if center.rules?.historyAllowed == true {
                SettingRow("Search my history") {
                    Button("Remove") { center.changeRules { $0.historyAllowed = false } }
                        .accessibilityLabel("Stop AI from searching my history")
                }
            }
            ForEach(sites, id: \.self) { site in
                SettingRow(site) {
                    Button("Remove") { center.changeRules { $0.alwaysAllowedSites.removeAll { $0 == site } } }
                        .accessibilityLabel("Remove \(site)")
                }
            }
            if sites.isEmpty { Text("No site is always allowed").foregroundStyle(Theme.quiet) }
        } header: {
            Text("What AI may do without asking")
        } footer: {
            Text(
                "Sites come here when you choose “Always on this site”, and your history once you allow it. Buying, sending and deleting still ask."
            )
            .modifier(SettingsFooter())
        }
        Section {
            SettingRow("Chats on this Mac") {
                Button("Delete All…", role: .destructive) { isDeleting = true }
            }
        }
        .confirmationDialog("Delete all chats?", isPresented: $isDeleting) {
            Button("Delete All Chats", role: .destructive) { shell.chats?.deleteAll() }
        } message: {
            Text("This cannot be undone.")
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
        VStack(spacing: 0) {
            Form {
                Section {
                    ForEach(local, id: \.address) { app in
                        LabeledContent {
                            Button("Use") { fill(app.name, app.address, tests: true) }
                        } label: {
                            Text(app.name)
                            Text("Running on this Mac").font(.caption).foregroundStyle(Theme.quiet)
                        }
                    }
                    SettingRow("Online service") {
                        Menu("Choose") {
                            ForEach(Self.known, id: \.0) { service in
                                Button(service.0) { fill(service.0, service.1, tests: false) }
                            }
                        }
                        .fixedSize()
                    }
                }
                Section {
                    PromptField("Name", text: $name, prompt: "My model", at: .trailing)
                    PromptField("Address", text: $address, prompt: "http://127.0.0.1:11434", at: .trailing)
                    PromptField("Key", text: $key, prompt: "Only if it needs one", isSecret: true, at: .trailing)
                } footer: {
                    Text(destination).modifier(SettingsFooter())
                }
                Section { result }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).slimScrollBar()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) {
                    work?.cancel(); close()
                }.keyboardShortcut(.cancelAction)
                if report?.problem == nil, report != nil {
                    Button("Add", action: add).buttonStyle(.main).keyboardShortcut(.defaultAction)
                } else {
                    Button("Test", action: test).buttonStyle(.main).keyboardShortcut(.defaultAction).disabled(
                        address.isEmpty || isBusy)
                }
            }
            .padding(.horizontal, Theme.formEdge).padding(.vertical, 16)
        }
        .frame(width: 440, height: 480)
        .background(Theme.surface)
        .buttonStyle(.quiet)
        .task { local = await center.localApps() }
        .onChange(of: [address, key]) {
            report = nil
            problem = nil
        }
    }

    /// Said before anything is sent.
    private var destination: String {
        guard !address.isEmpty else { return "Your questions and what AI reads go to this address." }
        return "Your questions and what AI reads go to: \(AICore.place(of: address))."
    }

    @ViewBuilder private var result: some View {
        if isBusy {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Trying it…").foregroundStyle(Theme.quiet)
            }
        } else if let problem {
            Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning)
        } else if let report {
            check("It answers", true)
            check(report.models.count == 1 ? "1 model" : "\(report.models.count) models", true)
            if let model = report.model {
                check(
                    model.canAct == false ? "\(model.id) can only read and chat" : "\(model.id) can use pages",
                    model.canAct != false)
                check(
                    model.readsPictures == true ? "It reads pictures" : "It does not read pictures", model.readsPictures == true)
            }
        } else {
            Text("Test checks the connection, finds the models and tries a small action.").foregroundStyle(Theme.quiet)
        }
    }

    private func check(_ text: String, _ isGood: Bool) -> some View {
        Label(text, systemImage: isGood ? "checkmark" : "minus").foregroundStyle(isGood ? Theme.ink : Theme.quiet)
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
        content.font(.caption).foregroundStyle(Theme.quiet).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
