import SelancarCore
import SwiftUI

/// The part **Macros** of the Gallery. Discover has those that come with Selancar, Added the person's own. They work without AI.
struct GalleryMacros: View {
    let shell: ShellModel
    let model: GalleryModel
    let layout: GalleryLayout
    /// The person's own.
    let isAdded: Bool

    /// What a macro may never do. Once on a page, above the list.
    static var rule: String {
        say(
            "A macro repeats clicks on a site, without AI. One that starts by itself can never buy, send, post, delete or sign in, and in any other such a step asks you first."
        )
    }

    var body: some View {
        let mine = shell.macrosInGallery
        if isAdded, mine.isEmpty {
            EmptyState(symbol: "play.square", title: say("No macros yet"), text: Self.rule) {
                Button(say("Discover")) { model.open(.part(.macros)) }
                if shell.canMakeMacros { Button(say("New Macro…")) { shell.newMacro() }.buttonStyle(.main) }
            }
            .padding(.top, 40)
        } else {
            VStack(alignment: .leading, spacing: 18) {
                GalleryTitle(title: say("Macros"), note: Self.rule)
                if isAdded {
                    OwnMacros(shell: shell, model: model, macros: mine)
                } else {
                    ReadyMacros(shell: shell, model: model, layout: layout)
                }
            }
        }
    }
}

extension ShellModel {
    /// Without AI only those that need none.
    var macrosInGallery: [Macro] { ai.isOn(.chat) ? macros.all : macros.all.filter { !macros.needsAI($0) } }

    /// The person's own that came from this one.
    func added(_ ready: ReadyMacro) -> Macro? { macros.all.first { $0.origin == .ready(ready.rawValue) } }

    /// One that works everywhere asks first where it should.
    func add(_ ready: ReadyMacro) {
        if ready.sites.isEmpty { editMacro(ready.macro()) } else { macros.save(ready.macro(), isOn: true) }
    }
}

/// The ready ones.
struct ReadyMacros: View {
    let shell: ShellModel
    let model: GalleryModel
    let layout: GalleryLayout

    var body: some View {
        let column = GridItem(.flexible(), spacing: 16, alignment: .top)
        LazyVGrid(columns: Array(repeating: column, count: layout.hasOneColumn ? 1 : 2), alignment: .leading, spacing: 2) {
            ForEach(ReadyMacro.allCases) { ready in
                let mine = shell.added(ready), row = "ready " + ready.rawValue
                HStack(alignment: .top, spacing: 12) {
                    SymbolTile(symbol: "play.square")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ready.title).words(13, .medium).foregroundStyle(Theme.ink)
                        Text(ready.about).words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    if let mine {
                        Button(say("Added")) { model.open(.macro(mine.id.uuidString), from: row) }
                            .accessibilityLabel(say("\(ready.title) is added. Opens its page"))
                    } else {
                        Button(say("Add")) { shell.add(ready) }.accessibilityLabel(say("Add \(ready.title)"))
                            .disabled(!shell.canMakeMacros)
                    }
                }
                .padding(.vertical, 8).padding(.horizontal, 10).accessibilityElement(children: .contain).id(row)
            }
        }
        .padding(.horizontal, -10)
    }
}

/// The person's own, each with a switch for this profile.
struct OwnMacros: View {
    let shell: ShellModel
    let model: GalleryModel
    let macros: [Macro]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(macros) { macro in
                let row = "macro " + macro.id.uuidString
                HStack(spacing: 10) {
                    Button {
                        model.open(.macro(macro.id.uuidString), from: row)
                    } label: {
                        HStack(spacing: 12) {
                            SiteIcon(site: macro.sites.first ?? "", size: 20, store: shell.store).frame(width: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(macro.name).words(13, .medium).foregroundStyle(Theme.ink).lineLimit(1)
                                Text(macro.whenAndWhere).words(12).foregroundStyle(Theme.quiet).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle(scale: 0.99, radius: 10)).help(macro.whenAndWhere)
                    .accessibilityLabel("\(macro.name). \(macro.whenAndWhere)").accessibilityHint(say("Opens its page"))
                    MacroMenu(shell: shell, macro: macro)
                    MacroSwitch(shell: shell, macro: macro)
                }
                .padding(.vertical, 8).padding(.horizontal, 10).accessibilityElement(children: .contain).id(row)
            }
        }
        .padding(4).card().disabled(shell.space.isPrivate)
    }
}

extension Macro {
    var whenAndWhere: String { say("\(trigger.words), on \(say(all: sites))") }
}

private struct MacroSwitch: View {
    let shell: ShellModel
    let macro: Macro

    var body: some View {
        SwitchButton(title: say("\(macro.name) in this profile"), isOn: shell.macros.choices.isOn(macro.id)) { isOn in
            shell.macros.change { $0.turn(macro.id, on: isOn) }
        }
    }
}

private struct MacroMenu: View {
    let shell: ShellModel
    let macro: Macro

    var body: some View {
        Menu {
            Button(say("Edit…")) { shell.macros.draft = .init(macro: macro, isNew: false) }
            if shell.profile.canHaveRoutines { Button(say("Make a Routine…")) { shell.makeRoutine(of: macro) } }
            Button(say("Save as a File…")) { shell.export(macro) }
            Divider()
            Button(say("Remove")) { shell.remove(macro) }
        } label: {
            Label(say("More"), sign: "ellipsis").labelStyle(.iconOnly).words(13, .semibold).foregroundStyle(Theme.symbol)
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(say("More for \(macro.name)"))
    }
}

/// Everything about one macro of the person.
struct GalleryMacroPage: View {
    let shell: ShellModel
    let macro: Macro

    var body: some View {
        let macros = shell.macros
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(macro.name).words(20, .semibold).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    Text(macro.whenAndWhere).words(13).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                MacroMenu(shell: shell, macro: macro)
                Button(say("Edit…")) { macros.draft = .init(macro: macro, isNew: false) }
                    .accessibilityLabel(say("Edit \(macro.name)"))
                MacroSwitch(shell: shell, macro: macro)
            }
            GallerySection(title: say("Steps")) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(macro.steps.enumerated()), id: \.element.id) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(index + 1)").words(12).monospacedDigit().foregroundStyle(Theme.quiet)
                                .frame(width: 20, alignment: .trailing)
                            Text(step.words(names: macros.name)).words(13).foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(14).card()
            }
            let paused = macros.choices.paused.filter { macro.covers(URL(string: "https://\($0)")) }.sorted()
            if !paused.isEmpty {
                GallerySection(title: say("Paused"), note: say("No macro runs by itself on these sites in this profile.")) {
                    VStack(spacing: 0) {
                        ForEach(paused, id: \.self) { site in
                            HStack(spacing: 10) {
                                SiteIcon(site: site, size: 16, store: shell.store)
                                Text(site).words(13).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 8)
                                Button(say("Go On")) {
                                    if let url = URL(string: "https://\(site)") { macros.change { $0.pause(url, false) } }
                                }
                                .accessibilityLabel(say("Go on with macros on \(site)"))
                            }
                            .padding(.vertical, 8).padding(.horizontal, 10)
                        }
                    }
                    .padding(4).card()
                }
            }
            Text(GalleryMacros.rule).words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
        }
        .disabled(shell.space.isPrivate)
    }
}
