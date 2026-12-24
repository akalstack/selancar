import AppKit
import SelancarCore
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
            } ?? URL(filePath: #filePath).appending(path: "../../../../Resources/Search").standardized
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
                title: "Choose your search engine",
                detail:
                    "Everything you search for goes there, and nothing before you press Return. You can change it in Settings.")
            FadingScroll {
                VStack(spacing: 6) {
                    ForEach(model.engines) { engine in
                        SetupChoice(
                            title: engine.name, detail: engine.line, isChosen: model.engine == engine, height: 48
                        ) {
                            model.choose(engine)
                        } icon: {
                            EngineIcon(engine: engine, size: 22).frame(width: 24)
                        }
                    }
                }
                .accessibilityElement(children: .contain).accessibilityLabel("Search engines")
            }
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
                "Search engine",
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
            ForEach(search.choice.own) { engine in
                HStack(spacing: 10) {
                    EngineIcon(engine: engine, size: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(engine.name).words(13).foregroundStyle(Theme.ink)
                        Text(engine.address).words(12).foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 8)
                    Button("Edit…") { edited = Edited(engine: engine) }.accessibilityLabel("Edit \(engine.name)")
                    Button("Remove") { search.change { $0.remove(engine.id) } }.disabled(search.engine == engine)
                        .accessibilityLabel("Remove \(engine.name)")
                }
                .setting(engine.name)
            }
            SettingRow("Any other site with a search") {
                Button("Add…") { edited = Edited() }.accessibilityLabel("Add a search engine")
            }
        } header: {
            Text("Search")
        } footer: {
            Text(
                "For \(shell.space.profile.displayName). Each profile has its own. It gets your words when you press Return, never while you type."
            )
            .modifier(SettingsFooter())
        }
        .settings(.search)
        .disabled(shell.space.isPrivate)
        .sheet(item: $edited) { SearchEngineForm(engine: $0.engine, search: search).environment(\.isOnCard, false) }
    }
}

private struct SearchEngineForm: View {
    let engine: SearchEngine?
    let search: SearchSettings
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var address = ""
    @State private var problem: SearchEngine.Problem?

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    PromptField("Name", text: $name, prompt: "Wikipedia")
                    PromptField("Address", text: $address, prompt: "https://en.wikipedia.org/w/index.php?search=%s")
                        .autocorrectionDisabled()
                } footer: {
                    Text(problem?.words ?? "Search for something there, copy the address, and write %s in place of your words.")
                        .modifier(SettingsFooter())
                        .foregroundStyle(problem == nil ? Theme.quiet : Theme.warning)
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(engine == nil ? "Add" : "Save", action: save).buttonStyle(.main).keyboardShortcut(.defaultAction)
                    .disabled(name.isEmpty || address.isEmpty)
            }
            .padding(.horizontal, Theme.formEdge).padding(.vertical, 16)
        }
        .frame(width: 460, height: 240)
        .background(Theme.surface)
        .buttonStyle(.quiet)
        .onAppear { (name, address) = (engine?.name ?? "", engine?.address ?? "") }
        .onChange(of: address) { problem = nil }
    }

    private func save() {
        do throws(SearchEngine.Problem) {
            let new =
                if let engine { try SearchEngine(id: engine.id, name: name, address: address) } else {
                    try SearchEngine(name: name, address: address)
                }
            search.change { $0.keep(new) }
            dismiss()
        } catch { problem = error }
    }
}
