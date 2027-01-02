import NuaCore
import SwiftUI

/// In Settings: every Quick Link of the profile in view, also the learned ones.
struct QuickLinkSettings: View {
    let shell: ShellModel

    var body: some View {
        let links = shell.space.quickLinks
        Section {
            ForEach(links.book.links.sorted { $0.used > $1.used }) { link in
                HStack(spacing: 8) {
                    SiteIcon(site: link.example?.siteName ?? link.host, size: 16, store: shell.store)
                    SwitchRow(
                        title: link.name, detail: say("\(link.usage) opens \(link.example?.shortAddress ?? link.host)"),
                        tag: link.origin == .learned ? say("Learned") : nil, isOn: link.isOn
                    ) { isOn in links.change { $0.turn(link.id, on: isOn) } }
                    Button(say("Edit…")) { links.draft = .init(link: link) }.accessibilityLabel(say("Edit \(link.name)"))
                    RemoveButton(name: link.name) {
                        let old = links.book
                        links.change { $0.remove(link.id) }
                        return { links.change { $0.putBack(from: old) } }
                    }
                }
                .setting(link.name)
            }
            SwitchRow(
                title: say("Suggest Quick Links"),
                detail: say("When you change the same part of an address again and again, at most once a day"),
                isOn: links.book.suggests
            ) { isOn in links.change { $0.suggests = isOn } }
            SettingRow(say("Your own")) { Button(say("Add Quick Link…")) { links.draft = .init() } }
        } header: {
            SettingsHeading(
                say("Quick Links"),
                about:
                    say(
                        "Type the code of a ticket, such as PROJ-300, to open it. Nua learns a code after one visit, on this Mac only and never in a private window."
                    )
            )
        }
        .settings(.quickLinks)
        .sheet(item: Bindable(links).draft) { QuickLinkForm(shell: shell, draft: $0) }
        .disabled(shell.space.isPrivate)
    }
}

/// Makes or changes one: the address, which part of it changes, and what is typed.
struct QuickLinkForm: View {
    let shell: ShellModel
    let draft: QuickLinks.Draft
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var blanks: [Int] = []
    @State private var name = ""
    @State private var word = ""
    @State private var problem: String?
    /// Names follow the marked part until the person writes their own.
    @State private var hasOwnNames = false
    @State private var search: Task<Void, Never>?

    private var links: QuickLinks { shell.space.quickLinks }
    private var url: URL? { URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)) }
    private var parts: AddressParts? { url.flatMap(AddressParts.init) }

    private func made() throws(QuickLink.Problem) -> QuickLink {
        guard let url else { throw .address }
        guard !links.book.words(besides: draft.link?.id).contains(word.lowercased()) else { throw .taken }
        return try QuickLink(
            id: draft.link?.id ?? "own-" + UUID().uuidString, from: url, blanks: blanks, name: name, word: word,
            origin: draft.link?.origin == .ai ? .ai : .own, codes: draft.link?.codes ?? [])
    }

    var body: some View {
        SheetForm(title: draft.link == nil ? say("Make a Quick Link") : say("Change the Quick Link"), width: 540, height: 460) {
            Section {
                SettingField(say("Address"), text: $address, prompt: "https://example.com/orders/5734", width: 330)
                    .autocorrectionDisabled()
                if let parts, parts.count > 0 {
                    SettingRow(say("What changes")) {
                        Flow(spacing: 6) {
                            ForEach(0..<parts.count, id: \.self) { index in part(index, parts) }
                        }
                    }
                }
                SettingField(
                    say("Name"), text: Binding(get: { name }, set: { (name, hasOwnNames) = ($0, true) }), prompt: say("Orders"),
                    width: 330)
                SettingField(
                    say("Short word"), text: Binding(get: { word }, set: { (word, hasOwnNames) = ($0, true) }), prompt: "order",
                    width: 330
                )
                .autocorrectionDisabled()
            } footer: {
                Text(footer).modifier(SettingsFooter()).foregroundStyle(problem == nil ? Theme.quiet : Theme.warning)
            }
            if shell.ai.isOn(.chat), !examples.isEmpty {
                AIItem(.chat, "quicklink", shell.ai) {
                    Section {
                        ForEach(examples, id: \.self) {
                            Text($0.absoluteString).words(12).foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(
                                .middle)
                        }
                        SettingRow("") {
                            Button(search == nil ? say("Find It with AI") : say("Looking…"), action: askAI).disabled(
                                search != nil)
                        }
                    } footer: {
                        Text(say("Not sure what changes? Only the addresses above are sent, when you press the button."))
                            .modifier(SettingsFooter())
                    }
                }
            }
        } buttons: {
            Spacer()
            Button(say("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(draft.link == nil ? say("Add") : say("Save"), action: save).buttonStyle(.main).keyboardShortcut(.defaultAction)
                .disabled(address.isEmpty || name.isEmpty)
        }
        .onAppear(perform: begin)
        .onDisappear { search?.cancel() }
        .onChange(of: address) { old, _ in
            problem = nil
            guard !old.isEmpty || blanks.isEmpty else { return }
            blanks = url.map(QuickLink.likelyBlanks) ?? []
            suggestNames()
        }
        .onChange(of: name) { problem = nil }
        .onChange(of: word) { problem = nil }
    }

    /// One piece of the address. A click says that it changes.
    private func part(_ index: Int, _ parts: AddressParts) -> some View {
        let isBlank = blanks.contains(index)
        return Toggle(
            isOn: Binding(
                get: { isBlank },
                set: { isOn in
                    problem = nil
                    // Two are the most, so the oldest makes room.
                    blanks = isOn ? (blanks + [index]).suffix(2) : blanks.filter { $0 != index }
                    suggestNames()
                })
        ) {
            Text(parts.text(index)).lineLimit(1).truncationMode(.middle)
        }
        .toggleStyle(.chip)
        .accessibilityHint(say("Marks the part that changes"))
    }

    private var footer: String {
        if let problem { return problem }
        guard let link = try? made(), let example = link.example else {
            return say("Paste an address of the site, then mark the part that changes.")
        }
        return say("“\(link.usage)” opens \(example.shortAddress)")
    }

    private func begin() {
        if let link = draft.link {
            (name, word, hasOwnNames) = (link.name, link.word ?? "", true)
            address = link.example?.absoluteString ?? ""
            blanks = link.marked
        } else {
            address = draft.address
            blanks = url.map(QuickLink.likelyBlanks) ?? []
            suggestNames()
        }
    }

    private func suggestNames() {
        guard !hasOwnNames, let url, !blanks.isEmpty else { return }
        (name, word) = QuickLink.names(for: url, blanks: blanks, taken: links.book.words())
    }

    private func save() {
        do throws(QuickLink.Problem) {
            let new = try made()
            links.change { $0.keep(new) }
            dismiss()
        } catch { problem = error.words }
    }

    // MARK: With AI

    /// This address and up to two others of the same shape that were opened before. Shown before they are sent.
    private var examples: [URL] {
        guard let url, let parts, parts.count > 0, !parts.looksSecret else { return [] }
        let others = shell.space.library.recent.map(\.url).filter { $0 != url && parts.isLike($0) }
        return [url] + others.prefix(2)
    }

    private func askAI() {
        let urls = examples
        guard let center = shell.center, !urls.isEmpty else { return }
        search = Task {
            let answer = try? await center.answerOnce(QuickLinks.question(for: urls))
            guard !Task.isCancelled else { return }
            search = nil
            if let answer, let found = QuickLinks.read(answer, for: urls) {
                (blanks, name, word, hasOwnNames) = (found.blanks, found.name, found.word, true)
            } else {
                problem = say("AI found nothing that leads to exactly these addresses.")
            }
        }
    }
}
