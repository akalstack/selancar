import AppKit
import SelancarAI
import SelancarCore
import SwiftUI

/// AI apps on this Mac that may work in Selancar: those that do, and those that could.
struct OtherAppsSettings: View {
    let shell: ShellModel
    let apps: OtherApps
    @State private var connecting: Connecting?
    @State private var shown: Shown?

    /// Nil is an app that is not known here.
    private struct Connecting: Identifiable {
        let known: KnownApp?
        var id: String { known?.id ?? "" }
    }
    private struct Shown: Identifiable { let id: String }

    var body: some View {
        Section {
            ForEach(apps.all, id: \.id) { app in
                OutsideRow(app: app, profile: profile(of: app), apps: apps) { shown = Shown(id: app.id) }
            }
            ForEach(apps.offered) { known in
                LabeledContent {
                    Button(say("Connect…")) { connecting = Connecting(known: known) }
                        .accessibilityLabel(say("Connect \(known.name)"))
                } label: {
                    OutsideName(name: known.name, known: known, line: say("On this Mac"))
                }
                .setting(known.name)
            }
            SettingRow(say("Another AI app"), say("For any app that can use MCP servers, such as Ramu")) {
                Button(say("Connect…")) { connecting = Connecting(known: nil) }
                    .accessibilityLabel(say("Connect another AI app"))
            }
            if let problem = apps.problem { Text(problem).foregroundStyle(Theme.warning) }
        } header: {
            Text(say("Other AI apps in Selancar"))
        } footer: {
            Text(
                say(
                    "An app you connect can work here in tabs of its own, with the same cards as Selancar's AI. Only apps on this Mac can connect, and none can before you say yes."
                )
            )
            .modifier(SettingsFooter())
        }
        .settings(.otherApps)
        .task { await apps.look() }
        .sheet(item: $connecting) { item in
            ConnectOutside(apps: apps, known: item.known) { connecting = nil }.asSheet()
        }
        .sheet(item: $shown) { item in
            OutsideDetails(shell: shell, apps: apps, id: item.id) { shown = nil }.asSheet()
        }
    }

    private func profile(of app: OutsideApp) -> String? {
        shell.windows?.profiles.all.first { $0.outsideID == app.profile }?.name
    }
}

private struct OutsideName: View {
    let name: String
    let known: KnownApp?
    let line: String
    var isWarning = false

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let provider = known?.provider ?? (known?.id == "claude-desktop" ? .claude : nil) {
                    ProviderIcon(provider: provider, size: 16)
                } else {
                    Sign("app.connected.to.app.below.fill").words(13).foregroundStyle(Theme.symbol)
                }
            }
            .frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                Text(line).words(12).foregroundStyle(isWarning ? Theme.warning : Theme.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// One connected app. The switch pauses it, and everything else is behind its button.
private struct OutsideRow: View {
    let app: OutsideApp
    let profile: String?
    let apps: OtherApps
    let open: () -> Void

    var body: some View {
        LabeledContent {
            HStack(spacing: 10) {
                Button(say("Details…"), action: open).accessibilityLabel(say("Details of \(app.name)"))
                SwitchButton(title: app.name, isOn: !app.paused) { isOn in apps.change(app.id) { $0.paused = !isOn } }
            }
        } label: {
            OutsideName(name: app.name, known: .of(app.known), line: line, isWarning: app.stranger != nil && !app.paused)
        }
        .setting(app.name)
    }

    private var line: String {
        if app.paused { return say("Paused") }
        if app.stranger != nil { return say("Another program used its access and was kept out") }
        guard app.program != nil else { return say("Selancar asks you when it comes for the first time") }
        let mode = Permission(app.mode).title
        guard let profile, apps.hasProfiles else { return mode }
        return "\(mode) · \(profile)"
    }
}

/// What it may do, what it did, and the way out.
private struct OutsideDetails: View {
    let shell: ShellModel
    let apps: OtherApps
    let id: String
    let close: () -> Void
    @State private var isRemoving = false
    @State private var isLeftBehind = false

    var body: some View {
        if let app = apps.app(id) { form(app) } else { Color.clear.frame(width: 1, height: 1).onAppear(perform: close) }
    }

    private func form(_ app: OutsideApp) -> some View {
        let chats = shell.windows?.chats(ofOutside: app)
        return SheetForm(title: app.name, width: 460, height: 480) {
            if let stranger = app.stranger {
                Section {
                    LabeledContent {
                        Button(say("Allow")) { apps.allowStranger(id) }.accessibilityLabel(say("Allow \(stranger.name) instead"))
                    } label: {
                        Text(stranger.name)
                        Text(stranger.origin).words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                    }
                    .help(stranger.path)
                } header: {
                    Text(say("Another program came with its access"))
                } footer: {
                    Text(say("It was kept out. Allow it only if you know why, for example after you installed the app anew."))
                        .modifier(SettingsFooter()).fixedSize(horizontal: false, vertical: true)
                }
            }
            Section {
                if app.program != nil {
                    OutsideChoices(
                        profiles: shell.windows?.profiles.all ?? [],
                        profile: Binding(get: { app.profile ?? "" }, set: { new in apps.change(id) { $0.profile = new } }),
                        permission: Binding(
                            get: { Permission(app.mode) },
                            set: { new in if let mode = new.mode { apps.change(id) { $0.mode = mode } } })
                    )
                }
                SwitchRow(
                    title: say("It may open Selancar"), detail: say("Otherwise it only hears that Selancar is closed."),
                    isOn: app.mayOpen
                ) { isOn in apps.change(id) { $0.mayOpen = isOn } }
                if let program = app.program {
                    LabeledContent(say("Program")) {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(program.name)
                            Text(program.maker.map { say("Signed by \($0)") } ?? program.path).words(12).foregroundStyle(
                                Theme.quiet
                            )
                            .lineLimit(1).truncationMode(.middle)
                        }
                    }
                    .help(program.path)
                }
            }
            Section {
                if let chats, !chats.chats.isEmpty {
                    ForEach(chats.chats.prefix(20)) { chat in
                        LabeledContent {
                            Button(say("Show")) {
                                close()
                                chats.ai.window()?.openChat(chat.id, from: .pointer)
                            }
                            .accessibilityLabel(say("Show \(chat.title)"))
                        } label: {
                            Text(chat.title).lineLimit(1)
                            Text(
                                chat.updatedAt.formatted(.dateTime.day().month().hour().minute().locale(Language.current.locale))
                            ).words(12)
                                .foregroundStyle(Theme.quiet)
                        }
                    }
                } else {
                    Text(say("Nothing yet")).foregroundStyle(Theme.quiet)
                }
            } header: {
                Text(say("What it did"))
            }
        } buttons: {
            Button(say("Remove…"), role: .destructive) { isRemoving = true }
            Spacer()
            Button(say("Done"), action: close).buttonStyle(.main).keyboardShortcut(.defaultAction)
        }
        .confirmationDialog(say("Remove \(app.name)?"), isPresented: $isRemoving) {
            Button(say("Remove"), role: .destructive) {
                Task {
                    let isOut = await apps.remove(app)
                    if !isOut {
                        shell.notify(
                            Notice(
                                text: say(
                                    "\(app.name) still lists Selancar in its settings. It leads nowhere now, and you can delete it there."
                                )))
                    }
                    close()
                }
            }
        } message: {
            Text(say("It can no longer work in Selancar. What it did stays in your chats."))
        }
    }
}

/// Shows exactly what changes in the other app before anything does. An app that is not known gets a text to copy.
private struct ConnectOutside: View {
    let apps: OtherApps
    let known: KnownApp?
    let close: () -> Void
    @State private var name = ""
    @State private var app: OutsideApp?
    @State private var change: AppChange?
    @State private var words: String?
    @State private var problem: String?
    @State private var isBusy = false
    @State private var isDone = false

    var body: some View {
        SheetForm(title: known.map { say("Connect \($0.name)") } ?? say("Connect another AI app"), width: 480) {
            if isDone, let known {
                Section {
                    Text(
                        say(
                            "Selancar is in the settings of \(known.name) now. Start \(known.name) again. When it comes here for the first time, Selancar asks you once."
                        )
                    )
                    .fixedSize(horizontal: false, vertical: true)
                }
            } else if let change {
                Section {
                    AddedLines(text: change.words)
                } header: {
                    Text(change.isCommand ? say("Selancar runs this command") : say("Selancar adds these lines"))
                } footer: {
                    Text(
                        say(
                            "This changes \(place(of: change.file)). Selancar keeps a copy of the file as it is now, and can take this out again."
                        )
                    )
                    .modifier(SettingsFooter())
                }
                mayOpen
            } else if let words {
                Section {
                    AddedLines(text: words)
                } header: {
                    Text(say("Put this into the MCP settings of the app"))
                } footer: {
                    Text(say("Then start the app again. When it comes here for the first time, Selancar asks you once."))
                        .modifier(SettingsFooter()).fixedSize(horizontal: false, vertical: true)
                }
                mayOpen
            } else if known == nil {
                Section { SettingField(say("Name"), text: $name, prompt: say("My AI app")) }
            }
            if let problem { Section { Label(problem, sign: "exclamationmark.triangle").foregroundStyle(Theme.warning) } }
        } buttons: {
            Spacer()
            if isDone {
                Button(say("Done"), action: close).buttonStyle(.main).keyboardShortcut(.defaultAction)
            } else {
                Button(say("Cancel"), role: .cancel, action: cancel).keyboardShortcut(.cancelAction).disabled(isBusy)
                if change != nil {
                    Button(say("Connect"), action: connect).buttonStyle(.main).keyboardShortcut(.defaultAction).disabled(isBusy)
                } else if let words {
                    Button(say("Copy")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(words, forType: .string)
                        close()
                    }
                    .buttonStyle(.main).keyboardShortcut(.defaultAction)
                } else if known == nil {
                    Button(say("Next")) { prepare(name.trimmed) }.buttonStyle(.main).keyboardShortcut(.defaultAction)
                        .disabled(name.trimmed.isEmpty || isBusy)
                }
            }
        }
        .task { if let known { prepare(known.name) } }
        .interactiveDismissDisabled()
    }

    @ViewBuilder private var mayOpen: some View {
        if let app {
            Section {
                SwitchRow(
                    title: say("It may open Selancar"), detail: say("Otherwise it only hears that Selancar is closed."),
                    isOn: apps.app(app.id)?.mayOpen ?? app.mayOpen
                ) { isOn in apps.change(app.id) { $0.mayOpen = isOn } }
            }
        }
    }

    private func place(of file: URL) -> String { (file.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath }

    private func prepare(_ name: String) {
        guard app == nil, !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            guard let ready = await apps.prepare(name, known) else {
                (problem, apps.problem) = (apps.problem, nil)
                return
            }
            (app, change, words) = (ready.app, ready.change, ready.words)
        }
    }

    private func connect() {
        guard let app, let change else { return }
        isBusy = true
        problem = nil
        Task {
            defer { isBusy = false }
            problem = await apps.connect(app, change)
            isDone = problem == nil
        }
    }

    /// Nothing was changed in the other app, so its place here goes too.
    private func cancel() {
        if let app { Task { await apps.drop(app) } }
        close()
    }
}

/// A command or lines of a file, as they are.
private struct AddedLines: View {
    let text: String

    var body: some View {
        Text(text).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Theme.ink)
            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10).background(Rounded(8).fill(Theme.field))
    }
}
