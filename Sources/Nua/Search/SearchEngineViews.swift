import AppKit
import NuaCore
import SwiftUI

/// The icon of a search engine, unchanged. One that was added by hand has its letter.
struct EngineIcon: View {
    let engine: SearchEngine
    var size: CGFloat = 16

    var body: some View {
        Group {
            if let image = Self.image(engine) {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
            } else {
                Text(engine.name.siteLetter).font(.system(size: size * 0.55, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.accent).frame(width: size, height: size)
                    .background(Rounded(size * 0.24).fill(Theme.accent.opacity(0.13)))
            }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }

    private static var images: [String: NSImage] = [:]

    static func image(_ engine: SearchEngine) -> NSImage? {
        guard engine.isReady else { return nil }
        if let image = images[engine.id] { return image }
        // In tests there is no app around the code.
        let folder =
            Bundle.main.resourceURL.map { $0.appending(path: "Search") }.flatMap {
                FileManager.default.fileExists(atPath: $0.path) ? $0 : nil
            } ?? sourceFile().appending(path: "../../../../Resources/Search").standardized
        let image = ["svg", "png"].lazy.compactMap { NSImage(contentsOf: folder.appending(path: "\(engine.id).\($0)")) }.first
        images[engine.id] = image
        return image
    }

    /// As small as a menu needs it. A menu does not make pictures smaller.
    static func menuImage(_ engine: SearchEngine) -> NSImage? {
        guard let image = image(engine)?.copy() as? NSImage else { return nil }
        image.size = NSSize(width: 16, height: 16)
        return image
    }
}

/// In setup, the one step that needs an answer.
struct SearchStep: View {
    let model: SetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StepText(
                title: say("Choose your search engine"),
                detail:
                    say("Everything you search for goes there. You can change it in Settings."))
            SearchEngineList(engines: model.engines, search: model.shell.space.search) { model.choose($0) }
        }
    }
}

/// The engines to choose from, none in advance. In setup and in the card over a page.
struct SearchEngineList: View {
    let engines: [SearchEngine]
    let search: SearchSettings
    var limit: CGFloat?
    let choose: (SearchEngine) -> Void

    var body: some View {
        FadingScroll(upTo: limit) {
            SetupChoices {
                ForEach(engines) { engine in
                    SetupChoice(
                        title: engine.name, detail: engine.line, isChosen: search.choice.engine == engine, height: 48
                    ) {
                        choose(engine)
                    } icon: {
                        EngineIcon(engine: engine, size: 22).frame(width: 24)
                    }
                }
            }
            .accessibilityElement(children: .contain).accessibilityLabel(say("Search engines"))
            if search.isChosen {
                SuggestionSwitch(search: search, inset: SetupChoice<EmptyView, EmptyView>.inset)
                    .card()
                    .padding(.top, 14).transition(.opacity)
            }
        }
    }
}

/// A profile has no search engine yet, and setup was long ago. Closing it chooses nothing.
struct SearchEngineCard: View {
    let shell: ShellModel
    let close: () -> Void
    @State private var engines = SearchSettings.order

    var body: some View {
        let search = shell.space.search
        CardOverPage(
            title: say("Choose your search engine"),
            detail: say("Everything you search for goes there. Until you choose, that is \(SearchSettings.usual.name)."),
            width: 440
        ) {
            SearchEngineList(engines: engines, search: search, limit: 420) { engine in
                withAnimation(shell.motion.morph(.setupStep)) { search.chooseInSetup(engine) }
            }
        } buttons: {
            Spacer(minLength: 0)
            Button(search.isChosen ? say("Close") : say("Not Now"), action: close).keyboardShortcut(.cancelAction)
            Button(say("Done"), action: close).buttonStyle(.main).keyboardShortcut(.defaultAction)
                .disabled(!search.isChosen)
        }
    }
}

/// Whether the engine gets the words while they are typed. It says so with its name.
struct SuggestionSwitch: View {
    let search: SearchSettings
    var inset: CGFloat = 0

    var body: some View {
        let engine = search.engine, isAvailable = isPossible(engine), isOn = isAvailable && search.choice.suggests != false
        SwitchRow(
            title: say("Suggestions while typing"), detail: detail(engine, isOn), isOn: isOn, isAvailable: isAvailable,
            inset: inset
        ) { isOn in search.change { $0.suggest(isOn) } }
    }

    private func isPossible(_ engine: SearchEngine) -> Bool { if case .address = engine.offer { true } else { false } }

    private func detail(_ engine: SearchEngine, _ isOn: Bool) -> String {
        switch engine.offer {
        case .address:
            isOn
                ? say("\(engine.name) gets your words while you type")
                : say("\(engine.name) gets your words when you press Return")
        case .notAllowed: say("\(engine.name) does not say that other browsers may use them")
        case .missing: say("Give it an address for suggestions with Edit…")
        }
    }
}

/// In Settings, for the profile in view.
struct SearchEngineSettings: View {
    let shell: ShellModel
    /// One that is being changed, or nil in it for a new one.
    @State private var edited: Edited?

    private struct Edited: Identifiable {
        var engine: SearchEngine?
        var id: String { engine?.id ?? "" }
    }

    var body: some View {
        let search = shell.space.search
        Section {
            SettingPicker(
                say("Search engine"),
                selection: Binding(
                    get: { search.engine.id }, set: { id in search.change { $0.choose(id) } })
            ) {
                ForEach(search.choice.all) { engine in
                    Label {
                        Text(engine.name)
                    } icon: {
                        if let image = EngineIcon.menuImage(engine) { Image(nsImage: image) }
                    }
                    .tag(engine.id)
                }
            }
            SuggestionSwitch(search: search).setting(say("Suggestions while typing"))
            let allowsAI = shell.ai.isOn(.chat)
            SettingPicker(
                say("When I press Return"),
                selection: Binding(
                    get: { !allowsAI && shell.returnRule == .ask ? .automatic : shell.returnRule }, set: { shell.returnRule = $0 }
                )
            ) { ForEach(ReturnRule.offered(allowsAI: allowsAI), id: \.self) { Text($0.title).tag($0) } }
            ForEach(search.choice.own) { engine in
                HStack(spacing: 10) {
                    EngineIcon(engine: engine, size: 16).frame(width: 18, height: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(engine.name).words(13).foregroundStyle(Theme.ink)
                        Text(engine.address).words(12).foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 8)
                    Button(say("Edit…")) { edited = Edited(engine: engine) }.accessibilityLabel(say("Edit \(engine.name)"))
                    RemoveButton(name: engine.name) {
                        let old = search.choice
                        search.change { $0.remove(engine.id) }
                        return { search.change { $0.putBack(from: old) } }
                    }
                    .disabled(search.engine == engine)
                }
                .setting(engine.name)
            }
            SettingRow(say("Any other site with a search")) {
                Button(say("Add…")) { edited = Edited() }.accessibilityLabel(say("Add a search engine"))
            }
        } header: {
            SettingsHeading(
                say("Search"),
                about:
                    say(
                        "For \(shell.space.profile.displayName). Each profile has its own. Suggestions are asked for without cookies, and never with an address, a question for AI, pasted text or a long number, or in a private window."
                    )
            )
        }
        .settings(.search)
        .disabled(shell.space.isPrivate)
        .sheet(item: $edited) { SearchEngineForm(engine: $0.engine, search: search).environment(\.isOnField, false) }
    }
}

struct SearchEngineForm: View {
    let engine: SearchEngine?
    let search: SearchSettings
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var address = ""
    @State private var suggestions = ""
    @State private var problem: SearchEngine.Problem?

    var body: some View {
        SheetForm(title: engine == nil ? say("Add a search engine") : say("Change the search engine"), width: 540) {
            Section {
                SettingField(say("Name"), text: $name, prompt: "Wikipedia", width: 330)
                SettingField(
                    say("Address"), text: $address, prompt: "https://en.wikipedia.org/w/index.php?search=%s", width: 330
                )
                .autocorrectionDisabled()
                SettingField(
                    say("For suggestions"), text: $suggestions, prompt: say("Optional"), width: 330
                )
                .autocorrectionDisabled()
            } footer: {
                Text(problem?.words ?? say("Search for something there, copy the address, and write %s in place of your words."))
                    .modifier(SettingsFooter())
                    .foregroundStyle(problem == nil ? Theme.quiet : Theme.warning)
            }
        } buttons: {
            Spacer()
            Button(say("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(engine == nil ? say("Add") : say("Save"), action: save).buttonStyle(.main).keyboardShortcut(.defaultAction)
                .disabled(name.isEmpty || address.isEmpty)
        }
        .onAppear { (name, address, suggestions) = (engine?.name ?? "", engine?.address ?? "", engine?.ownSuggestions ?? "") }
        .onChange(of: address + suggestions) { problem = nil }
    }

    private func save() {
        do throws(SearchEngine.Problem) {
            let new =
                if let engine { try SearchEngine(id: engine.id, name: name, address: address, suggestions: suggestions) } else {
                    try SearchEngine(name: name, address: address, suggestions: suggestions)
                }
            search.change { $0.keep(new) }
            dismiss()
        } catch { problem = error }
    }
}
