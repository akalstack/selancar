import SelancarAI
import SelancarCore
import SwiftUI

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
        SheetForm(title: say("Add an app by address"), width: 480, height: 460) {
            Section {
                PromptField(
                    say("Command or web address"), text: $text, prompt: say("A command or an https:// address"),
                    axis: .vertical, at: .topLeading
                )
                .quietArea(2...6).autocorrectionDisabled().accessibilityIdentifier("connector.text")
            } footer: {
                Text(
                    problem
                        ?? say(
                            "Any app with an MCP server works. You can also paste the text that its guide gives for other AI apps."
                        )
                )
                .modifier(SettingsFooter())
                .foregroundStyle(problem == nil ? Theme.quiet : Theme.warning)
            }
            ForEach($found) { $draft in fields($draft) }
        } buttons: {
            Spacer()
            Button(say("Cancel")) { close(nil) }.keyboardShortcut(.cancelAction)
            Button(found.count > 1 ? say("Add \(found.count) Apps") : say("Add"), action: add)
                .buttonStyle(.main).keyboardShortcut(.defaultAction).disabled(found.isEmpty || isBusy)
        }
        .task(id: text) { await understand() }
    }

    @ViewBuilder private func fields(_ draft: Binding<Draft>) -> some View {
        Section {
            SettingField(say("Name"), text: draft.name)
            switch draft.wrappedValue.place {
            case .program(let command, let args, _):
                SettingRow(say("Starts")) {
                    Text(([command] + args).joined(separator: " ")).font(.system(size: 12, design: .monospaced))
                        .multilineTextAlignment(.trailing).textSelection(.enabled)
                }
                ForEach(draft.wrappedValue.names, id: \.self) { name in
                    SettingField(name, text: value(name, of: draft), isSecret: true)
                }
            case .web(let address, let headers):
                SettingRow(say("Address")) { Text(address).multilineTextAlignment(.trailing).textSelection(.enabled) }
                if headers.isEmpty {
                    SettingField(say("Key"), text: draft.key, prompt: say("Only if it needs one"), isSecret: true)
                } else {
                    ForEach(draft.wrappedValue.names, id: \.self) { name in
                        SettingField(name, text: value(name, of: draft), isSecret: true)
                    }
                }
            }
        } footer: {
            Text(warning(draft.wrappedValue)).modifier(SettingsFooter())
        }
    }

    private func warning(_ draft: Draft) -> String {
        switch draft.place {
        case .program: say("This program runs on your Mac and can do what you can do. Only add one you trust.")
        case .web(let address, _): say("What a chat asks this app goes to: \(AICore.place(of: address)).")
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
                            ConnectorIcon(connectors: shell.center?.connectors, id: connector.id, size: 18)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(connector.name).words(13).foregroundStyle(Theme.ink).lineLimit(1)
                                Text(connector.detail).words(11).foregroundStyle(Theme.quiet).lineLimit(1)
                            }
                        } trailing: {
                            if isChosen { PickerCheck() }
                        }
                        .id(index)
                        .accessibilityAddTraits(isChosen ? .isSelected : [])
                    }
                    PickerRow(shell: shell, index: picker.connectors.count, height: Self.row) {
                        Sign("plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.symbol)
                        Text(
                            picker.connectors.isEmpty
                                ? say("Add an app in the Gallery…") : say("Add or change in the Gallery…")
                        )
                        .words(13).foregroundStyle(Theme.ink)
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
