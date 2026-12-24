import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI
import UniformTypeIdentifiers

/// Settings > Passwords: who keeps them, what is saved, and bringing them from elsewhere.
struct PasswordSettings: View {
    let shell: ShellModel
    let center: WindowCenter

    var body: some View {
        let passwords = shell.space.passwords
        Group {
            if passwords.isPossible {
                PlaceSection(passwords: passwords, title: title)
                SavedSection(passwords: passwords)
                ImportSection(passwords: passwords)
                if let forms = shell.space.engine as? any FormEngine { FormSettings(engine: forms) }
            } else {
                Section {
                    Text("This version of Selancar has no place for passwords. They need the one with Chromium.")
                        .foregroundStyle(Theme.quiet)
                }
            }
        }
        .task { await passwords.refresh() }
        .task { await passwords.apple.check() }
        .onDisappear { passwords.lockAgain() }
        // Neither a recording nor a shared screen shows them.
        .background(HiddenFromRecording(isHidden: passwords.isUnlocked))
    }

    private var title: String {
        center.hasSeveralProfiles ? "Passwords of \(shell.space.profile.displayName)" : "Keep passwords in"
    }
}

extension PasswordPlace {
    var title: String {
        switch self {
        case .selancar: "Selancar"
        case .apple: "Apple Passwords"
        case .off: "Off"
        }
    }
    var detail: String {
        switch self {
        case .selancar: "Saved on this Mac, locked with your Keychain"
        case .apple: "The ones on your iPhone and Mac"
        case .off: "For an extension such as Bitwarden, or no saved passwords at all"
        }
    }
}

private struct PlaceSection: View {
    let passwords: Passwords
    let title: String

    var body: some View {
        Section {
            ForEach(PasswordPlace.allCases, id: \.self) { place in
                PlaceRow(
                    title: place.title, detail: passwords.detail(of: place), isChosen: passwords.place == place,
                    isPossible: passwords.canChoose(place)
                ) { passwords.choose(place) }
            }
            if passwords.place == .apple { AppleConnection(apple: passwords.apple) }
        } header: {
            Text(title)
        } footer: {
            Text(passwords.note).modifier(SettingsFooter())
        }
    }
}

/// One of the places. A check and a filled ring say which, not only a color.
private struct PlaceRow: View {
    let title: String
    let detail: String
    let isChosen: Bool
    let isPossible: Bool
    let choose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).words(13, .medium).foregroundStyle(Theme.ink)
                Text(detail).words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            }
            .opacity(isPossible ? 1 : 0.55)
            Spacer(minLength: 0)
            // Passwords have the symbols of macOS in every theme, because the page keeps the standard style.
            Sign(isChosen ? "checkmark.circle.fill" : "circle").font(.system(size: 17))
                .foregroundStyle(isChosen ? Theme.accent : Theme.quiet.opacity(0.6)).opacity(isPossible ? 1 : 0.4)
        }
        .pressable(reach: 5) { if isPossible { choose() } }
        .accessibilityRepresentation {
            Button("\(title). \(detail)", action: choose).disabled(!isPossible)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
        }
        .setting("\(title) \(detail)")
    }
}

/// macOS asks for six digits about once for every start.
private struct AppleConnection: View {
    let apple: ApplePasswords

    var body: some View {
        if let pairing = apple.pairing, pairing.window == nil {
            SettingRow(AppleCodeField.text(pairing)) {
                HStack {
                    AppleCodeField(pairing: pairing) { code in Task { _ = await apple.pair(code: code) } }.frame(width: 90)
                    Button("Cancel") { apple.cancelPairing() }
                }
            }
        } else if apple.state == .ready {
            SettingRow("Connected") { Text("Until you quit Selancar").foregroundStyle(Theme.quiet) }
        } else if apple.state == .locked {
            SettingRow("Not connected yet") {
                Button("Connect…") { Task { await apple.connect(in: nil) } }.accessibilityLabel("Connect Apple Passwords")
            }
        }
    }
}

// MARK: - Saved

private struct SavedSection: View {
    let passwords: Passwords
    @State private var search = ""
    @State private var open: SavedLogin.ID?
    @State private var edited: Edited?

    /// More would be slow, and nobody reads them all.
    private static let most = 200

    struct Edited: Identifiable {
        let id = UUID()
        var login: SavedLogin?
    }

    var body: some View {
        Section("Saved passwords") {
            if passwords.isUnlocked {
                HStack {
                    PromptField("Search", text: $search, prompt: "Search").accessibilityLabel("Search passwords").quietField()
                    Button("Add…") { edited = Edited() }
                    Button("Lock") { passwords.lockAgain() }
                }
                let found = found
                if found.isEmpty {
                    Text(search.isEmpty ? "Nothing is saved yet." : "Nothing found.").foregroundStyle(Theme.quiet)
                }
                ForEach(found.prefix(Self.most)) { login in
                    LoginRow(passwords: passwords, login: login, isOpen: open == login.id) {
                        open = open == login.id ? nil : login.id
                    } edit: {
                        edited = Edited(login: login)
                    }
                }
                if found.count > Self.most {
                    Text("\(found.count - Self.most) more. Search to find them.").foregroundStyle(Theme.quiet)
                }
            } else {
                SettingRow("Look up, change and delete them") {
                    Button("Unlock…") { Task { await passwords.unlock() } }.accessibilityLabel("Unlock passwords")
                }
            }
        }
        .sheet(item: $edited) { LoginEditor(passwords: passwords, login: $0.login).asSheet() }
        if passwords.isUnlocked, !passwords.logins.never.isEmpty {
            Section("Never saved") {
                ForEach(passwords.logins.never, id: \.self) { site in
                    SettingRow(URL(string: site)?.siteName ?? site) {
                        Button("Ask Again") { passwords.askAgain(at: site) }.accessibilityLabel("Ask again at \(site)")
                    }
                    .help(site)
                }
            }
        }
    }

    private var found: [SavedLogin] {
        guard !search.isEmpty else { return passwords.logins.saved }
        return passwords.logins.saved.filter {
            $0.site.localizedCaseInsensitiveContains(search) || $0.username.localizedCaseInsensitiveContains(search)
        }
    }
}

private struct LoginRow: View {
    let passwords: Passwords
    let login: SavedLogin
    let isOpen: Bool
    let press: () -> Void
    let edit: () -> Void
    @State private var password: Secret?
    @State private var isAsking = false

    private var site: String { URL(string: login.site)?.siteName ?? login.site }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: press) {
                HStack(spacing: 10) {
                    Sign("key").foregroundStyle(Theme.symbol).frame(width: 20).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(site).foregroundStyle(Theme.ink)
                        Text(login.username.isEmpty ? "No username" : login.username).words(12)
                            .foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 0)
                    Sign("chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.symbol)
                        .rotationEffect(.degrees(isOpen ? 180 : 0)).accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(login.site)
            .accessibilityLabel("\(site), \(login.username)")
            if isOpen {
                HStack(spacing: 8) {
                    Text(password?.value ?? "••••••••••").font(.system(size: 12, design: .monospaced)).lineLimit(1)
                        .truncationMode(.middle).textSelection(.disabled)
                        .accessibilityLabel(password == nil ? "Hidden password" : "Password")
                        .accessibilityValue(password?.value ?? "")
                    Spacer(minLength: 0)
                    Button(password == nil ? "Show" : "Hide") {
                        if password != nil { return password = nil }
                        Task { password = await passwords.password(of: login) }
                    }
                    Copying(copy: { await passwords.copy(login) }) { isCopied, press in
                        Button(action: press) { CopyWords(title: "Copy", isCopied: isCopied) }
                    }
                    Button("Edit…", action: edit)
                    Button("Delete…") { isAsking = true }
                }
                .padding(.leading, 30)
                .onDisappear { password = nil }
            }
        }
        .confirmationDialog("Delete the password for \(site)?", isPresented: $isAsking) {
            Button("Delete", role: .destructive) { passwords.delete(login) }
        } message: {
            Text("This cannot be undone.")
        }
    }
}

private struct LoginEditor: View {
    let passwords: Passwords
    let login: SavedLogin?
    @State private var url: String
    @State private var username: String
    @State private var password = ""
    @State private var problem: String?
    @State private var isBusy = false
    @Environment(\.dismiss) private var dismiss

    init(passwords: Passwords, login: SavedLogin?) {
        (self.passwords, self.login) = (passwords, login)
        _url = State(initialValue: login?.site ?? "")
        _username = State(initialValue: login?.username ?? "")
    }

    var body: some View {
        SheetForm(title: login == nil ? "Add a password" : "Change the password", width: 440) {
            Section {
                // Another site would be another password.
                SettingField("Website", text: $url, prompt: "example.com").disabled(login != nil).autocorrectionDisabled()
                SettingField("Username", text: $username).autocorrectionDisabled()
                SettingField("Password", text: $password, isSecret: true).autocorrectionDisabled()
            } footer: {
                if let problem { Text(problem).modifier(SettingsFooter()).foregroundStyle(Theme.warning) }
            }
        } buttons: {
            Spacer()
            Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Save") { save() }.buttonStyle(.main).keyboardShortcut(.defaultAction)
                .disabled(url.isEmpty || password.isEmpty || isBusy)
        }
        .background(HiddenFromRecording(isHidden: true))
        .task { if let login { password = await passwords.password(of: login)?.value ?? "" } }
        .onChange(of: passwords.isUnlocked) { if !passwords.isUnlocked { dismiss() } }
    }

    private func save() {
        isBusy = true
        let address = url.contains("://") ? url : "https://" + url
        let new = NewLogin(url: address, username: username, password: Secret(password))
        Task {
            problem = await passwords.save(new, replacing: login)
            isBusy = false
            if problem == nil { dismiss() }
        }
    }
}

/// Leaves the window out of recordings, pictures and shared screens while it shows something secret.
struct HiddenFromRecording: NSViewRepresentable {
    let isHidden: Bool

    final class Marker: NSView {
        var isSecret = false { didSet { apply() } }
        override func viewDidMoveToWindow() { apply() }
        override func viewWillMove(toWindow new: NSWindow?) { if new == nil { window?.sharingType = .readOnly } }
        private func apply() { window?.sharingType = isSecret ? .none : .readOnly }
    }

    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) { view.isSecret = isHidden }
}

// MARK: - Import

private struct ImportSection: View {
    let passwords: Passwords
    @State private var sources: [OtherBrowser.Profile] = []
    @State private var source: String?
    @State private var isExplaining = false

    var body: some View {
        Section {
            if !sources.isEmpty {
                if sources.count > 1 {
                    SettingPicker("Chrome profile", selection: $source) {
                        ForEach(sources) { Text($0.name).tag(String?.some($0.id)) }
                    }
                }
                SettingRow(last.map(Self.text) ?? "From Chrome on this Mac") {
                    // Who did it before knows the question of macOS.
                    Button(last == nil ? "Import…" : "Import Again") { if last == nil { isExplaining = true } else { bring() } }
                        .accessibilityLabel(last == nil ? "Import passwords from Chrome" : "Import passwords from Chrome again")
                }
            }
            SettingRow("From a file of Chrome, Google or another app") {
                Button("Choose File…") { chooseFile() }.accessibilityLabel("Choose a file with passwords")
            }
            ImportState(passwords: passwords)
        } header: {
            Text("Import passwords")
        } footer: {
            Text(
                "Passwords are copied into Selancar, also while another place is chosen. Import Again brings what is new or "
                    + "changed, and asks when both sides changed. It only runs when you click, and nothing goes back to Chrome "
                    + "or Google."
            )
            .modifier(SettingsFooter())
        }
        .disabled(passwords.importing == .working)
        .alert("macOS will ask you about Chrome", isPresented: $isExplaining) {
            Button("Continue") { bring() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Chrome locks its passwords with a key in your Keychain, called “Chrome Safe Storage”. macOS asks for the "
                    + "password of your Mac before Selancar may use that key. Selancar does not see what you type there, and "
                    + "changes nothing in Chrome.")
        }
        .task {
            sources = await Importer.profiles(of: .chrome)
            source = sources.first { $0.id == passwords.choices.chromeProfile }?.id ?? sources.first?.id
        }
    }

    /// Each profile of Chrome counts for itself.
    private var last: Date? { source.flatMap { passwords.choices.imports?[$0]?.last } }

    private static func text(_ last: Date) -> String {
        "From Chrome, last on \(last.formatted(date: .abbreviated, time: .shortened))"
    }

    private func bring() {
        guard let profile = sources.first(where: { $0.id == source }) else { return }
        Task { await passwords.importChrome(profile) }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.message = "Choose the file with your passwords."
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let file = panel.url else { return }
        Task { await passwords.importFile(file) }
    }
}

/// How it went, what differs, and the file that is left. Setup shows it too.
struct ImportState: View {
    let passwords: Passwords

    var body: some View {
        switch passwords.importing {
        case .idle: EmptyView()
        case .working: SettingRow("Importing…") { ProgressView().controlSize(.small) }
        case .done(let text): Text(text).foregroundStyle(Theme.quiet)
        case .problem(let text): Text(text).foregroundStyle(Theme.warning)
        }
        if passwords.leftover != nil {
            LabeledContent {
                Button("Keep") { passwords.keepFile() }.accessibilityLabel("Keep the file")
                Button("Move File to Trash") { passwords.throwAway() }
            } label: {
                Text("Anyone who opens the file can read your passwords.")
            }
        }
        ForEach(passwords.conflicts) { conflict in
            LabeledContent {
                Button("Keep Mine") { Task { await passwords.settle(conflict, takesNew: false) } }
                Button("Use Imported") { Task { await passwords.settle(conflict, takesNew: true) } }
            } label: {
                Text(conflict.site)
                Text("\(conflict.username.isEmpty ? "No username" : conflict.username) has another password here")
            }
        }
        if passwords.conflicts.count > 1 {
            SettingRow("All \(passwords.conflicts.count)") {
                Button("Keep Mine") { Task { await passwords.settleAll(takesNew: false) } }
                    .accessibilityLabel("Keep all of mine")
                Button("Use Imported") { Task { await passwords.settleAll(takesNew: true) } }
                    .accessibilityLabel("Use all imported")
            }
        }
    }
}
