import SelancarAI
import SelancarCore
import SwiftUI

/// In Settings: the connectors the person added.
struct ConnectorSettings: View {
    let connectors: Connectors
    @State private var isAdding = false
    @State private var looksAt: Looked?

    private struct Looked: Identifiable { var id: String }

    var body: some View {
        Section {
            ForEach(connectors.all, id: \.id) { connector in
                LabeledContent {
                    Button("Show") { looksAt = Looked(id: connector.id) }.accessibilityLabel("Show \(connector.name)")
                } label: {
                    HStack(spacing: 10) {
                        ConnectorIcon(connector: connector)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(connector.name).lineLimit(1)
                            Text(connectors.words(for: connector)).font(.caption).foregroundStyle(Theme.quiet)
                                .foregroundStyle(connectors.problems[connector.id] == nil ? Theme.quiet : Theme.warning)
                                .lineLimit(2).contentTransition(.opacity)
                        }
                    }
                }
            }
            LabeledContent {
                Button("Add…") { isAdding = true }
            } label: {
                Text(connectors.all.isEmpty ? "No connector yet" : "Another connector")
                Text("A program on this Mac or a web address that speaks MCP").font(.caption).foregroundStyle(Theme.quiet)
            }
        } header: {
            Text("Connectors")
        } footer: {
            Text(
                "A chat only uses the connectors you choose for it with the + button. AI may look things up by itself. Everything else asks you first."
            )
            .modifier(SettingsFooter())
        }
        .sheet(isPresented: $isAdding) {
            AddConnector(connectors: connectors) { added in
                isAdding = false
                if let added { looksAt = Looked(id: added) }
            }
            .labeledContentStyle(.automatic)
        }
        .sheet(item: $looksAt) { looked in
            ConnectorPage(connectors: connectors, id: looked.id) { looksAt = nil }.labeledContentStyle(.automatic)
        }
    }
}

private struct ConnectorIcon: View {
    let connector: Connector

    var body: some View {
        let isProgram = if case .program = connector.place { true } else { false }
        Image(systemName: isProgram ? "terminal" : "globe").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.quiet)
            .frame(width: 20).accessibilityLabel(isProgram ? "On this Mac" : "On the web")
    }
}

// MARK: - Adding

/// One field for everything people have at hand: an address, a command, or the text of a guide. Then what Selancar
/// understood, to check before anything is started.
struct AddConnector: View {
    let connectors: Connectors
    /// With the id of the new one.
    let close: (String?) -> Void

    @State private var text = ""
    @State private var found: [Draft] = []
    @State private var problem: String?
    @State private var isBusy = false

    private struct Draft: Identifiable {
        let id = UUID()
        var name: String
        var place: NewPlace
        /// For a web address.
        var key = ""
        var names: [String]
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    PromptField(
                        "Command or web address", text: $text, prompt: "A command or an https:// address",
                        axis: .vertical
                    )
                    .labelsHidden().multilineTextAlignment(.leading).lineLimit(2...6).autocorrectionDisabled()
                    .accessibilityIdentifier("connector.text")
                } footer: {
                    Text(problem ?? "You can also paste the text that a connector's guide gives for other AI apps.")
                        .modifier(SettingsFooter())
                        .foregroundStyle(problem == nil ? Theme.quiet : Theme.warning)
                }
                ForEach($found) { $draft in fields($draft) }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).slimScrollBar()
            HStack {
                Spacer()
                Button("Cancel") { close(nil) }.keyboardShortcut(.cancelAction)
                Button(found.count > 1 ? "Add \(found.count) Connectors" : "Add", action: add)
                    .buttonStyle(.main).keyboardShortcut(.defaultAction).disabled(found.isEmpty || isBusy)
            }
            .padding(.horizontal, Theme.formEdge).padding(.vertical, 16)
        }
        .frame(width: 460, height: 460)
        .background(Theme.surface)
        .buttonStyle(.quiet)
        .task(id: text) { await understand() }
    }

    @ViewBuilder private func fields(_ draft: Binding<Draft>) -> some View {
        Section {
            TextField("Name", text: draft.name)
            switch draft.wrappedValue.place {
            case .program(let command, let args, _):
                SettingRow("Starts") {
                    Text(([command] + args).joined(separator: " ")).font(.system(size: 12, design: .monospaced))
                        .multilineTextAlignment(.trailing).textSelection(.enabled)
                }
                ForEach(draft.wrappedValue.names, id: \.self) { name in SecureField(name, text: value(name, of: draft)) }
            case .web(let address, let headers):
                SettingRow("Address") { Text(address).multilineTextAlignment(.trailing).textSelection(.enabled) }
                if headers.isEmpty {
                    PromptField("Key", text: draft.key, prompt: "Only if it needs one", isSecret: true, at: .trailing)
                } else {
                    ForEach(draft.wrappedValue.names, id: \.self) { name in SecureField(name, text: value(name, of: draft)) }
                }
            }
        } footer: {
            Text(warning(draft.wrappedValue)).modifier(SettingsFooter())
        }
    }

    private func warning(_ draft: Draft) -> String {
        switch draft.place {
        case .program: "This program runs on your Mac and can do what you can do. Only add one you trust."
        case .web(let address, _): "What a chat asks this connector goes to: \(AICore.place(of: address))."
        }
    }

    private func value(_ name: String, of draft: Binding<Draft>) -> Binding<String> {
        Binding {
            switch draft.wrappedValue.place {
            case .program(_, _, let env): env[name] ?? ""
            case .web(_, let headers): headers[name] ?? ""
            }
        } set: { value in
            switch draft.wrappedValue.place {
            case .program(let command, let args, var env):
                env[name] = value
                draft.wrappedValue.place = .program(command: command, args: args, env: env)
            case .web(let address, var headers):
                headers[name] = value
                draft.wrappedValue.place = .web(address: address, headers: headers)
            }
        }
    }

    private func understand() async {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return (found, problem) = ([], nil) }
        do {
            let next = try await connectors.understand(typed)
            guard !Task.isCancelled else { return }
            found = next.map { new in
                let names =
                    switch new.place {
                    case .program(_, _, let env): env.keys.sorted()
                    case .web(_, let headers): headers.keys.sorted()
                    }
                return Draft(name: new.name, place: new.place, names: names)
            }
            problem = nil
        } catch {
            // Half an address is no mistake yet.
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            (found, problem) = ([], AICenter.words(error))
        }
    }

    private func add() {
        isBusy = true
        Task {
            defer { isBusy = false }
            var last: String?
            do {
                for draft in found {
                    var place = draft.place
                    if case .web(let address, _) = place, !draft.key.isEmpty {
                        place = .web(address: address, headers: ["Authorization": "Bearer \(draft.key)"])
                    }
                    last = try await connectors.add(NewConnector(name: draft.name, place: place))
                }
                close(last)
            } catch { problem = AICenter.words(error) }
        }
    }
}

// MARK: - One connector

/// What it can do, what of that asks first, and the sign-in.
struct ConnectorPage: View {
    let connectors: Connectors
    let id: String
    let close: () -> Void
    @State private var isRemoving = false
    @State private var clientID = ""
    @State private var secret = ""

    var body: some View {
        VStack(spacing: 0) {
            if let connector = connectors[id] {
                Form {
                    status(connector)
                    if connectors.needApp.contains(id) { app }
                    tools(connector.tools.filter { $0.asks == .reads }, "May run by itself")
                    tools(connector.tools.filter { $0.asks != .reads }, "Asks you first")
                }
                .formStyle(.grouped).scrollContentBackground(.hidden).slimScrollBar()
                HStack {
                    Button("Remove…", role: .destructive) { isRemoving = true }
                    Spacer()
                    Button("Done", action: close).buttonStyle(.main).keyboardShortcut(.defaultAction)
                }
                .padding(.horizontal, Theme.formEdge).padding(.vertical, 16)
                .confirmationDialog("Remove \(connector.name)?", isPresented: $isRemoving) {
                    Button("Remove", role: .destructive) {
                        close()
                        connectors.remove(id)
                    }
                } message: {
                    Text("Its key and sign-in are removed from this Mac. Chats go on without it.")
                }
            }
        }
        .frame(width: 480, height: 540)
        .background(Theme.surface)
        .buttonStyle(.quiet)
    }

    private func status(_ connector: Connector) -> some View {
        Section {
            LabeledContent {
                if connectors.work[id] == .signingIn {
                    Button("Cancel") { connectors.cancelSignIn(id) }
                } else if connectors.needSignIn.contains(id) {
                    Button("Sign In…") { connectors.signIn(id) }.keyboardShortcut("s")
                } else {
                    Button("Test") { connectors.look(at: id) }.disabled(connectors.work[id] != nil)
                }
            } label: {
                HStack(spacing: 10) {
                    ConnectorIcon(connector: connector)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(connector.name).lineLimit(2)
                        // One line for everything it does, that changes in place.
                        Text(connectors.words(for: connector)).font(.caption)
                            .foregroundStyle(connectors.problems[id] == nil ? Theme.quiet : Theme.warning)
                            .fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                            .accessibilityIdentifier("connector.status")
                    }
                }
            }
            Text(Connectors.place(of: connector)).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.quiet)
                .textSelection(.enabled).lineLimit(4)
        }
    }

    private var app: some View {
        Section {
            SettingRow("Address to come back to") { Text(connectors.returnAddress).textSelection(.enabled) }
            TextField("Client ID", text: $clientID)
            PromptField("Client secret", text: $secret, prompt: "Only if it gave you one", isSecret: true, at: .trailing)
            SettingRow("") {
                Button("Sign In…") { connectors.setApp(id, clientID: clientID, secret: secret) }.disabled(clientID.isEmpty)
            }
        } footer: {
            Text("This service only lets apps in that it knows. Make an app in its settings, and enter what it gives you.")
                .modifier(SettingsFooter())
        }
    }

    @ViewBuilder private func tools(_ tools: [ConnectorTool], _ title: String) -> some View {
        if !tools.isEmpty {
            Section {
                ForEach(tools, id: \.name) { tool in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Connectors.title(of: tool)).lineLimit(2)
                        if !tool.description.isEmpty {
                            Text(tool.description).font(.caption).foregroundStyle(Theme.quiet).lineLimit(3)
                        }
                    }
                    .help(tool.name)
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text(title)
            } footer: {
                if title.hasPrefix("May") {
                    Text(
                        "Its name and the connector itself both say that it only reads. The words below each tool are the connector's own."
                    )
                    .modifier(SettingsFooter())
                }
            }
        }
    }
}

// MARK: - Beside the input

/// Which connectors this chat may use. None is chosen by itself.
struct ConnectorRows: View {
    let shell: ShellModel
    private static let row: CGFloat = 40

    static func size(_ picker: PickerModel) -> CGSize {
        CGSize(width: 300, height: CGFloat(min(8, picker.connectors.count + 1)) * row + PickerView.padding * 2)
    }

    var body: some View {
        let picker = shell.picker
        let chosen = shell.connectorIDs
        ScrollViewReader { scroll in
            FadingScroll {
                LazyVStack(spacing: 0) {
                    ForEach(Array(picker.connectors.enumerated()), id: \.element.id) { index, connector in
                        let isChosen = chosen.contains(connector.id)
                        PickerRow(shell: shell, index: index, height: Self.row) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(connector.name).font(.system(size: 13)).foregroundStyle(Theme.ink).lineLimit(1)
                                Text(connector.detail).font(.system(size: 11)).foregroundStyle(Theme.quiet).lineLimit(1)
                            }
                        } trailing: {
                            if isChosen { PickerCheck() }
                        }
                        .id(index)
                        .accessibilityAddTraits(isChosen ? .isSelected : [])
                    }
                    PickerRow(shell: shell, index: picker.connectors.count, height: Self.row) {
                        Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.quiet)
                        Text(picker.connectors.isEmpty ? "Add a connector in Settings…" : "Add or change in Settings…")
                            .font(.system(size: 13)).foregroundStyle(Theme.ink)
                    } trailing: {
                    }
                    .id(picker.connectors.count)
                }
                .padding(PickerView.padding)
            }
            .onChange(of: picker.selection) { old, new in if picker.followsSelection { scroll.follow(new, from: old) { $0 } } }
        }
    }
}
