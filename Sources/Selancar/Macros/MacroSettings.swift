import AppKit
import SelancarCore
import SwiftUI
import UniformTypeIdentifiers

/// In Settings: every macro, with a switch for this profile, and the ready ones.
struct MacroSettings: View {
    let shell: ShellModel

    var body: some View {
        let macros = shell.macros
        Section {
            ForEach(macros.all) { macro in
                HStack(spacing: 8) {
                    SiteIcon(site: macro.sites.first ?? "", size: 16, store: shell.store)
                    SwitchRow(
                        title: macro.name, detail: "\(macro.trigger.words), on \(macro.sites.formatted(.list(type: .and)))",
                        isOn: macros.choices.isOn(macro.id)
                    ) { isOn in macros.change { $0.turn(macro.id, on: isOn) } }
                    Button("Edit…") { macros.draft = .init(macro: macro, isNew: false) }.accessibilityLabel("Edit \(macro.name)")
                    Menu {
                        Button("Save as a File…") { shell.export(macro) }
                        Button("Remove") { shell.remove(macro) }
                    } label: {
                        Sign("ellipsis")
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More for \(macro.name)")
                }
                .setting(macro.name)
            }
            SettingRow(macros.all.isEmpty ? "None yet" : "") {
                HStack(spacing: 8) {
                    Button("From a File…") { shell.openMacroFile() }
                    Button("New Macro…") { macros.draft = .init(macro: Macro(name: "", sites: []), isNew: true) }
                }
            }
        } header: {
            Text("Macros")
        } footer: {
            Text(
                "A macro repeats clicks on a site, without AI. One that starts by itself can never buy, send, post, delete or sign in, and in any other such a step asks you first."
            )
            .modifier(SettingsFooter())
        }
        .settings(.macros)
        .sheet(item: Bindable(macros).draft) { MacroForm(shell: shell, draft: $0) }
        .disabled(shell.space.isPrivate)
        Section {
            ForEach(ReadyMacro.allCases) { ready in
                let mine = macros.all.first { $0.origin == .ready(ready.rawValue) }
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ready.title).words(13, .medium).foregroundStyle(Theme.ink)
                        Text(ready.about).words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    if mine == nil {
                        Button("Add") {
                            if ready.sites.isEmpty {
                                macros.draft = .init(macro: ready.macro(), isNew: true)
                            } else {
                                macros.save(ready.macro(), isOn: true)
                            }
                        }
                        .accessibilityLabel("Add \(ready.title)")
                    } else {
                        Text("Added").words(12).foregroundStyle(Theme.quiet)
                    }
                }
                .setting(ready.title)
            }
        } header: {
            Text("Ready to Use")
        } footer: {
            Text("They press what you could press yourself. None of them blocks, hides or speeds up ads.").modifier(
                SettingsFooter())
        }
        .disabled(shell.space.isPrivate)
    }
}

extension ShellModel {
    func remove(_ macro: Macro) {
        let undo = macros.remove(macro)
        notify(Notice(text: "“\(macro.name)” was removed", kind: "macro", action: ("Undo", undo)))
    }

    func export(_ macro: Macro) {
        guard let data = try? MacroFile.write(macro) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = macro.name.replacing("/", with: "-") + ".json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try data.write(to: url) } catch { notify(Notice(text: "The file could not be saved", kind: "macro")) }
    }

    /// It opens in the editor, so nobody adds one without having seen its steps and sites.
    func openMacroFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? .max
        guard size <= MacroFile.mostBytes, let data = try? Data(contentsOf: url), let macro = MacroFile.read(data) else {
            return notify(Notice(text: "This file is no macro that Selancar can use", kind: "macro"))
        }
        macros.draft = .init(
            macro: macro, isNew: true, note: "This macro is from a file. Look at its sites and steps before you save it.")
    }
}

/// Makes or changes one: where it works, when it starts, and its steps.
struct MacroForm: View {
    let shell: ShellModel
    let draft: Macros.Draft
    @Environment(\.dismiss) private var dismiss
    @State private var macro: Macro
    @State private var sites: String
    @State private var opened: MacroStep.ID?
    @State private var problem: String?
    @State private var isOn: Bool
    @State private var inPrivate: Bool
    @State private var recordsKeys = false

    init(shell: ShellModel, draft: Macros.Draft) {
        (self.shell, self.draft) = (shell, draft)
        _macro = State(initialValue: draft.macro)
        _sites = State(initialValue: draft.macro.sites.joined(separator: ", "))
        let choices = shell.macros.choices
        _isOn = State(initialValue: draft.isNew || choices.isOn(draft.macro.id))
        _inPrivate = State(initialValue: choices.isInPrivate(draft.macro.id))
    }

    private var macros: Macros { shell.macros }

    var body: some View {
        SheetForm(title: draft.isNew ? "New Macro" : "Change the Macro", width: 600, height: 560) {
            Section {
                SettingField("Name", text: $macro.name, prompt: "Download the report", width: 320)
                SettingField("Works on", text: $sites, prompt: "example.com, shop.example.com", width: 320)
                    .autocorrectionDisabled()
                SettingRow("Starts") {
                    ChoiceMenu("Starts", selection: $macro.trigger) {
                        ForEach(Macro.Trigger.allCases, id: \.self) { Text($0.words).tag($0) }
                    }
                }
                if macro.trigger == .opens {
                    SettingField("Only on pages that begin with", text: $macro.path, prompt: "/watch", width: 220)
                        .autocorrectionDisabled()
                }
                SettingRow("Keys") {
                    ShortcutField(
                        label: macro.keys.flatMap(Shortcut.init(text:))?.label, isRecording: recordsKeys,
                        toggle: { recordsKeys.toggle() },
                        press: take
                    )
                    .accessibilityLabel("Keys that start it")
                }
            } footer: {
                if let note = draft.note { Text(note).modifier(SettingsFooter()) }
            }
            Section {
                ForEach(Array(macro.steps.enumerated()), id: \.element.id) { index, step in row(index, step) }
                SettingRow(macro.steps.isEmpty ? "No steps yet" : "") { add }
            } header: {
                Text("Steps")
            }
            if !macro.blanks.isEmpty || macro.steps.contains(where: { !$0.act.blanksUsed.isEmpty }) {
                Section {
                    ForEach($macro.blanks, id: \.name) { $blank in
                        HStack(spacing: 8) {
                            SettingField("{\(blank.name)}", text: $blank.usual, prompt: "What stands in it at first", width: 260)
                            Button("Remove") { macro.blanks.removeAll { $0.name == blank.name } }
                                .accessibilityLabel("Remove \(blank.name)")
                        }
                    }
                    ForEach(missing, id: \.self) { name in
                        SettingRow("{\(name)}") { Button("Ask for It") { macro.blanks.append(.init(name: name)) } }
                    }
                } header: {
                    Text("Asked before it begins")
                }
            }
            Section {
                SwitchRow(title: "On in this profile", detail: "", isOn: isOn) { isOn = $0 }
                SwitchRow(title: "Also in private windows", detail: "", isOn: inPrivate) { inPrivate = $0 }
            } footer: {
                Text(problem ?? "").modifier(SettingsFooter()).foregroundStyle(Theme.warning)
            }
        } buttons: {
            Button("Try It…", action: tryIt).disabled(macro.steps.isEmpty)
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Save", action: save).buttonStyle(.main).keyboardShortcut(.defaultAction)
        }
        .onChange(of: macro) { problem = nil }
        .onChange(of: sites) { problem = nil }
    }

    // MARK: Steps

    private var missing: [String] {
        var known = Set(macro.blanks.map(\.name)), found: [String] = []
        for step in macro.steps {
            for name in step.act.blanksUsed where !known.contains(name) && !found.contains(name) { found.append(name) }
            if let made = step.act.made { known.insert(made) }
        }
        return found
    }

    @ViewBuilder private func row(_ index: Int, _ step: MacroStep) -> some View {
        let isOpen = opened == step.id
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("\(index + 1)").words(12).monospacedDigit().foregroundStyle(Theme.quiet).frame(
                    width: 20, alignment: .trailing)
                Button {
                    opened = isOpen ? nil : step.id
                } label: {
                    Text(step.words(names: macros.name)).words(13).foregroundStyle(Theme.ink).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Changes this step")
                IconButton(symbol: "chevron.up", label: "Move Step \(index + 1) Up", iconSize: 10) {
                    macro.steps.swapAt(index, index - 1)
                }
                .disabled(index == 0)
                IconButton(symbol: "chevron.down", label: "Move Step \(index + 1) Down", iconSize: 10) {
                    macro.steps.swapAt(index, index + 1)
                }
                .disabled(index == macro.steps.count - 1)
                IconButton(symbol: "xmark", label: "Remove Step \(index + 1)", iconSize: 10) { macro.steps.remove(at: index) }
            }
            .frame(minHeight: 34)
            if isOpen { MacroStepFields(act: act(step.id), others: others).padding(.leading, 28).padding(.vertical, 6) }
        }
    }

    private var others: [Macro] { macros.all.filter { $0.id != macro.id } }

    private func act(_ id: MacroStep.ID) -> Binding<MacroAct> {
        Binding(
            get: { macro.steps.first { $0.id == id }?.act ?? .pause(seconds: 1) },
            set: { new in if let index = macro.steps.firstIndex(where: { $0.id == id }) { macro.steps[index].act = new } })
    }

    private var add: some View {
        Menu("Add Step") {
            let button = MacroTarget(role: "button", names: [""]), field = MacroTarget(role: "textField", names: [""])
            choice("Press a button or link", .click(button))
            choice("Type into a field", .type(field, text: "", sends: false))
            choice("Choose from a list", .choose(MacroTarget(role: "select", names: [""]), option: ""))
            choice("Press Return", .key(.enter))
            choice("Press Escape", .key(.escape))
            Divider()
            choice("Wait for something", .wait(button))
            choice("Wait a moment", .pause(seconds: 1))
            choice("Scroll down", .scroll(.down))
            choice("Open a page", .open("https://\(sites.split(separator: ",").first.map(String.init) ?? "")/"))
            choice("Close the page it opened", .close)
            Divider()
            choice("Copy text", .copy(MacroTarget(role: "other", names: [""]), into: "Text"))
            choice("Hide something", .hide(MacroTarget(role: "other", names: [""])))
            choice("Give something back", .give("{Text}"))
            if shell.ai.isOn(.chat) { choice("Ask AI", .ask("", into: "Answer")) }
            if let other = others.first { choice("Run another macro", .run(other.id, values: [:])) }
        }
        .fixedSize()
    }

    private func choice(_ title: String, _ act: MacroAct) -> some View {
        Button(title) {
            let step = MacroStep(act)
            macro.steps.append(step)
            opened = step.id
        }
        .disabled(macro.steps.count >= MacroRules.mostSteps)
    }

    // MARK: Saving

    private func take(_ event: NSEvent) {
        let isPlain = event.modifierFlags.isDisjoint(with: [.command, .control, .option])
        if isPlain, event.keyCode == 53 {
            recordsKeys = false
        } else if isPlain, event.keyCode == 51 || event.keyCode == 117 {
            (macro.keys, recordsKeys) = (nil, false)
        } else if let shortcut = Shortcut(event: event) {
            if let wrong = shortcut.problem { return problem = wrong.text }
            if let command = shell.look.shortcuts.command(for: shortcut) {
                return problem = "These keys belong to “\(command.title)”."
            }
            if let other = others.first(where: { $0.keys == shortcut.text }) {
                return problem = "These keys belong to “\(other.name)”."
            }
            (macro.keys, recordsKeys) = (shortcut.text, false)
        }
    }

    private func made() -> Macro? {
        var new = macro
        new.name = String(new.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        new.sites = SiteName.all(in: sites) ?? []
        if !new.path.isEmpty, !new.path.hasPrefix("/") { new.path = "/" + new.path }
        if new.trigger != .opens { new.path = "" }
        if let wrong = macros.problem(of: new) {
            problem = wrong.text
            return nil
        }
        return new
    }

    private func save() {
        guard let new = made() else { return }
        macros.save(new, isOn: isOn)
        macros.change { $0.setInPrivate(new.id, inPrivate) }
        dismiss()
    }

    /// On the page that was in view before Settings.
    private func tryIt() {
        guard let new = made() else { return }
        dismiss()
        shell.tryOnItsPage(new)
    }
}

extension ShellModel {
    /// The last page of its sites that is open here.
    fileprivate func tryOnItsPage(_ macro: Macro) {
        let open = store.recentIDs + store.tabs.all.map(\.id)
        guard let tab = open.first(where: { macro.covers(store.tabs[$0]?.url) }) else {
            macros.draft = .init(macro: macro, isNew: macros[macro.id] == nil)
            return notify(Notice(text: "Open a page of \(macro.sites.first ?? "its site") first, then try it", kind: "macro"))
        }
        store.select(tab, from: .keyboard)
        Task {
            for _ in 0..<100 where store.activePage?.isLoading != false { try? await Task.sleep(for: .milliseconds(100)) }
            tryMacro(macro, values: Dictionary(macro.blanks.map { ($0.name, $0.usual) }) { a, _ in a })
        }
    }
}

/// What one step needs.
private struct MacroStepFields: View {
    @Binding var act: MacroAct
    let others: [Macro]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if act.target != nil {
                SettingField("Is called", text: names, prompt: "Next; Weiter; Lanjut", width: 300)
                SettingField("Stands near", text: near, prompt: "Words around it, if several are called the same", width: 300)
            }
            switch act {
            case .type(let target, let text, let sends):
                SettingField(
                    "Text", text: Binding(get: { text }, set: { act = .type(target, text: $0, sends: sends) }),
                    prompt: "Words, or a blank such as {Date}", width: 300)
                Toggle(
                    "Press Return after it", isOn: Binding(get: { sends }, set: { act = .type(target, text: text, sends: $0) })
                )
                .toggleStyle(.tick)
            case .choose(let target, let option):
                SettingField("Choice", text: Binding(get: { option }, set: { act = .choose(target, option: $0) }), width: 300)
            case .pause(let seconds):
                Stepper(value: Binding(get: { seconds }, set: { act = .pause(seconds: $0) }), in: 1...60) {
                    Text(seconds == 1 ? "1 second" : "\(seconds.formatted()) seconds").words(13)
                }
            case .open(let address):
                SettingField("Address", text: Binding(get: { address }, set: { act = .open($0) }), width: 300)
                    .autocorrectionDisabled()
            case .copy(let target, let name):
                SettingField(
                    "Keep it as", text: Binding(get: { name }, set: { act = .copy(target, into: MacroMaker.blank($0)) }),
                    width: 200)
            case .ask(let question, let name):
                SettingField(
                    "Question", text: Binding(get: { question }, set: { act = .ask($0, into: name) }),
                    prompt: "Say in one sentence what this is about: {Text}", width: 300, lines: 2...5)
                SettingField(
                    "Keep the answer as", text: Binding(get: { name }, set: { act = .ask(question, into: MacroMaker.blank($0)) }),
                    width: 200)
            case .give(let text):
                SettingField("Text", text: Binding(get: { text }, set: { act = .give($0) }), width: 300)
            case .run(let id, let values):
                ChoiceMenu("Macro", selection: Binding(get: { id }, set: { act = .run($0, values: [:]) })) {
                    ForEach(others) { Text($0.name).tag($0.id) }
                }
                ForEach(others.first { $0.id == id }?.blanks ?? [], id: \.name) { blank in
                    SettingField(
                        blank.name,
                        text: Binding(
                            get: { values[blank.name] ?? "" },
                            set: { text in
                                var new = values
                                new[blank.name] = text.isEmpty ? nil : text
                                act = .run(id, values: new)
                            }), prompt: blank.usual, width: 300)
                }
            case .key, .scroll, .wait, .close, .hide, .click: EmptyView()
            }
        }
    }

    private var names: Binding<String> {
        Binding(
            get: { act.target?.names.joined(separator: "; ") ?? "" },
            set: { text in
                let parts = text.split(separator: ";", omittingEmptySubsequences: false).map { String($0.drop { $0 == " " }) }
                act.target?.names = Array(parts.prefix(MacroRules.mostNames))
            })
    }
    private var near: Binding<String> { Binding(get: { act.target?.near ?? "" }, set: { act.target?.near = $0 }) }
}
