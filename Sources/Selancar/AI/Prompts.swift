import SelancarCore
import SwiftUI

/// The person's own prompts, and the ready ones for popular Apps.
@Observable
final class Prompts {
    private(set) var all = Preferences.load("prompts", [SavedPrompt]())
    /// App actions are on by default. They only run when they are chosen.
    private(set) var offersReady = Preferences.load("readyPrompts", true)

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

    var body: some View {
        Section {
            ForEach(prompts.all) { prompt in
                LabeledContent {
                    Button("Remove") { prompts.remove(prompt.id) }.accessibilityLabel("Remove \(prompt.title)")
                } label: {
                    PromptWords(prompt: prompt)
                }
            }
            LabeledContent {
                Button("Add…") { isAdding = true }
                    .sheet(isPresented: $isAdding) { AddPrompt(prompts: prompts) { isAdding = false } }
            } label: {
                Text("Your own prompt")
                Text("Shows beside a page and in the command bar. One with sites stays on them.")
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
            Form { Section { ForEach(SavedPrompt.ready) { PromptWords(prompt: $0) } } }.formStyle(.grouped)
            HStack {
                Spacer()
                Button("Done", action: close).keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 460, height: 480)
    }
}

private struct PromptWords: View {
    let prompt: SavedPrompt

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(prompt.app.map { "\($0): \(prompt.title)" } ?? prompt.title)
            Text(prompt.text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !prompt.sites.isEmpty {
                Text("Only on \(prompt.sites.formatted(.list(type: .and)))").font(.caption).foregroundStyle(.tertiary)
            }
        }
        .accessibilityElement(children: .combine)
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
        let found = words.compactMap { word -> String? in
            guard case .address(let url)? = AddressInput(String(word)), url.host() != nil else { return nil }
            return url.siteName
        }
        return found.count == words.count ? found : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField("Name", text: $title, prompt: Text("Weekly report"))
                TextField("What AI should do", text: $text, prompt: Text("Turn this page into…"), axis: .vertical).lineLimit(
                    3...8)
                TextField("Only on these sites", text: $sites, prompt: Text("Everywhere"))
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Add") {
                    prompts.add(title: title.trimmed, text: text.trimmed, sites: sitesFound ?? [])
                    close()
                }
                .keyboardShortcut(.defaultAction).disabled(title.trimmed.isEmpty || text.trimmed.isEmpty || sitesFound == nil)
            }
            .padding(16)
        }
        .frame(width: 440)
    }
}

extension String { fileprivate var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) } }
