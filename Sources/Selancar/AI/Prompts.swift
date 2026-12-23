import AppKit
import SelancarCore
import SwiftUI

/// The person's own prompts, and the ready ones for popular Apps.
@Observable
final class Prompts {
    private(set) var all = Preferences.load("prompts", [SavedPrompt]())
    /// App actions are on by default. They only run when they are chosen.
    private(set) var offersReady = Preferences.load("readyPrompts", true)
    /// From a file, for the person to read. It is only added after that.
    var incoming: SavedPrompt?
    /// Why a file could not be read.
    var problem: String?

    @discardableResult
    func add(title: String, text: String, sites: [String] = []) -> SavedPrompt {
        let prompt = SavedPrompt(title: title, text: text, sites: sites)
        all.append(prompt)
        save()
        return prompt
    }

    func remove(_ id: SavedPrompt.ID) {
        all.removeAll { $0.id == id }
        save()
    }

    func setOffersReady(_ offers: Bool) {
        offersReady = offers
        Preferences.save(offers, "readyPrompts")
    }

    // MARK: Files

    func open(_ file: URL) {
        (incoming, problem) = (nil, nil)
        do {
            // Not more than one that is allowed, however large the file is.
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            let data = try handle.read(upToCount: SavedPrompt.longestFile + 1) ?? Data()
            guard let text = String(data: data, encoding: .utf8) else {
                throw data.count > SavedPrompt.longestFile ? SavedPrompt.FileProblem.tooLong : .noAction
            }
            incoming = try SavedPrompt(file: text)
        } catch { problem = (error as? SavedPrompt.FileProblem)?.words ?? "This file could not be opened." }
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.prompt = "Read"
        panel.message = "Choose an App action. You can read it before it is added."
        panel.begin { [self] in if $0 == .OK, let file = panel.url { open(file) } }
    }

    static func export(_ prompt: SavedPrompt) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = prompt.fileName
        panel.isExtensionHidden = false
        panel.begin {
            guard $0 == .OK, let place = panel.url else { return }
            do { try Data(prompt.file.utf8).write(to: place, options: .atomic) } catch { NSAlert(error: error).runModal() }
        }
    }

    private func save() { Preferences.save(all, "prompts") }

    /// Those for the page in view.
    func offered(on url: URL?) -> [SavedPrompt] {
        ((offersReady ? SavedPrompt.ready : []) + all).filter { $0.fits(url) }
    }
}

extension ShellModel {
    /// What can be asked with one click right now. Empty while AI chat is off.
    var offeredPrompts: [SavedPrompt] {
        chats?.core == nil ? [] : prompts.offered(on: view == .page ? store.activePage?.url : nil)
    }

    /// A file from the Finder. It is only shown, in Settings.
    func read(action file: URL) {
        guard center != nil else { return notify(Notice(text: "App actions need AI, which is off")) }
        openSettings(.ai)
        prompts.open(file)
    }

    func run(_ prompt: SavedPrompt, from origin: ActionOrigin) {
        guard offeredPrompts.contains(prompt) else { return }
        // Another task goes on in its own chat.
        if chat?.isRunning == true { newChat() }
        if view == .page, !isAssistantOpen { toggleAssistant(from: origin) }
        ask(prompt.text, on: prompt.sites)
    }
}

/// In Settings: everything that is offered, with its words.
struct PromptSettings: View {
    let prompts: Prompts
    @State private var isAdding = false
    @State private var isReading = false
    @State private var isOver = false

    var body: some View {
        @Bindable var prompts = prompts
        Section {
            ForEach(prompts.all) { prompt in
                LabeledContent {
                    PromptMenu(prompt: prompt) { prompts.remove(prompt.id) }
                } label: {
                    PromptWords(prompt: prompt)
                }
            }
            LabeledContent {
                Button("Add…") { isAdding = true }
                    .sheet(isPresented: $isAdding) { AddPrompt(prompts: prompts) { isAdding = false } }
            } label: {
                Text("Your own prompt")
                Text("Shows beside a page and in the command bar. One with sites stays on them.").foregroundStyle(Theme.quiet)
            }
            LabeledContent {
                Button("Choose…") { prompts.choose() }
            } label: {
                Text("From a file")
                Text(prompts.problem ?? (isOver ? "Let go to read it" : "Someone shared an App action? Read it here first."))
                    .foregroundStyle(Theme.quiet)
                    .foregroundStyle(prompts.problem != nil && !isOver ? Theme.warning : isOver ? Theme.accent : Theme.quiet)
            }
            .contentShape(.rect)
            .dropDestination(for: URL.self) { files, _ in
                guard let file = files.first(where: \.isFileURL) else { return false }
                prompts.open(file)
                return true
            } isTargeted: {
                isOver = $0
            }
            .sheet(item: $prompts.incoming) { action in
                IncomingAction(action: action) { isWanted in
                    if isWanted { prompts.add(title: action.title, text: action.text, sites: action.sites) }
                    prompts.incoming = nil
                }
            }
            LabeledContent("What App actions say") {
                Button("Read…") { isReading = true }
                    .sheet(isPresented: $isReading) { ReadyPrompts { isReading = false } }
            }
            SwitchRow(
                title: "App actions", detail: "Ready prompts for Gmail, Calendar, GitHub and others",
                isOn: prompts.offersReady
            ) { prompts.setOffersReady($0) }
        } header: {
            Text("Saved prompts")
        }
    }
}

/// The words of the ready ones, so nobody has to trust them unread.
private struct ReadyPrompts: View {
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    ForEach(SavedPrompt.ready) { prompt in
                        LabeledContent {
                            PromptMenu(prompt: prompt)
                        } label: {
                            PromptWords(prompt: prompt)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Done", action: close).buttonStyle(.main).keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 460, height: 480)
        .buttonStyle(.quiet)
    }
}

private struct PromptWords: View {
    let prompt: SavedPrompt

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(prompt.app.map { "\($0): \(prompt.title)" } ?? prompt.title)
            Text(prompt.text).font(.caption).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            if !prompt.sites.isEmpty {
                Text("Only on \(prompt.sites.formatted(.list(type: .and)))").font(.caption).foregroundStyle(Theme.quiet)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PromptMenu: View {
    let prompt: SavedPrompt
    var remove: (() -> Void)?

    var body: some View {
        Menu {
            Button("Save as File…") { Prompts.export(prompt) }
            if let remove { Button("Remove", role: .destructive, action: remove) }
        } label: {
            Label("More for \(prompt.title)", systemImage: "ellipsis").labelStyle(.iconOnly)
                .frame(width: 24, height: 20).contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.borderless).menuIndicator(.hidden).fixedSize()
        .help("Save or remove")
    }
}

/// What someone else wrote. All of its words and sites are here to read, and nothing is added before that.
private struct IncomingAction: View {
    let action: SavedPrompt
    let close: (_ isWanted: Bool) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    LabeledContent("Name") { Text(action.title).multilineTextAlignment(.trailing) }
                    LabeledContent("Sites") {
                        Text(action.sites.isEmpty ? "Everywhere" : action.sites.joined(separator: "\n"))
                            .multilineTextAlignment(.trailing)
                    }
                } footer: {
                    Text(
                        action.sites.isEmpty
                            ? "AI may open any site while it works on this, as with your own questions."
                            : "AI stays on these sites while it works on this."
                    )
                    .modifier(SettingsFooter())
                }
                Section {
                    Text(action.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                } header: {
                    Text("What it tells AI")
                } footer: {
                    Text(
                        "It runs only when you choose it. It brings no permissions, so AI still asks before it sends, buys or deletes."
                    )
                    .modifier(SettingsFooter())
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden)
            HStack {
                Spacer()
                Button("Cancel") { close(false) }.keyboardShortcut(.cancelAction)
                Button("Add") { close(true) }.buttonStyle(.main).keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 460, height: 480)
        .background(Theme.surface)
        .buttonStyle(.quiet)
    }
}

private struct AddPrompt: View {
    let prompts: Prompts
    let close: () -> Void
    @State private var title = ""
    @State private var text = ""
    @State private var sites = ""

    /// Nil when one of them is no address.
    private var sitesFound: [String]? {
        let words = sites.split { $0 == "," || $0.isWhitespace }
        let found = words.compactMap { SavedPrompt.site(String($0)) }
        return found.count == words.count ? found : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                PromptField("Name", text: $title, prompt: "Weekly report", at: .trailing)
                PromptField("What AI should do", text: $text, prompt: "Turn this page into…", axis: .vertical, at: .topTrailing)
                    .lineLimit(
                        3...8)
                PromptField("Only on these sites", text: $sites, prompt: "Everywhere", at: .trailing)
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Add") {
                    prompts.add(title: title.trimmed, text: text.trimmed, sites: sitesFound ?? [])
                    close()
                }
                .buttonStyle(.main).keyboardShortcut(.defaultAction).disabled(
                    title.trimmed.isEmpty || text.trimmed.isEmpty || sitesFound == nil)
            }
            .padding(16)
        }
        .frame(width: 440)
        .buttonStyle(.quiet)
    }
}

extension String { fileprivate var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) } }
