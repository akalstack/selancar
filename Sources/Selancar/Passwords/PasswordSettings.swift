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
                MovingSection(passwords: passwords)
                if shell.ai.isOn(.browsing) { SignInForAISection(passwords: passwords) }
                ImportSection(shell: shell, passwords: passwords)
                if let forms = shell.space.engine.forms { FormSettings(engine: forms) }
            } else {
                Section {
                    Text(say("This version of Selancar has no place for passwords. They need the one with Chromium."))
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
        center.hasSeveralProfiles ? say("Passwords of \(shell.space.profile.displayName)") : say("Keep passwords in")
    }
}

extension PasswordPlace {
    var title: String {
        switch self {
        case .selancar: "Selancar"
        case .apple: say("Apple Passwords")
        case .off: say("Off")
        }
    }
    var detail: String {
        switch self {
        case .selancar: say("Saved on this Mac, locked with your Keychain")
        case .apple: say("The ones on your iPhone and Mac")
        case .off: say("For an extension such as Bitwarden, or no saved passwords at all")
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
struct PlaceRow: View {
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
                    Button(say("Cancel")) { apple.cancelPairing() }
                }
            }
        } else if apple.state == .ready {
            SettingRow(say("Connected")) { Text(say("Until you quit Selancar")).foregroundStyle(Theme.quiet) }
        } else if apple.state == .locked {
            SettingRow(say("Not connected yet")) {
                Button(say("Connect…")) { Task { await apple.connect(in: nil) } }.accessibilityLabel(
                    say("Connect Apple Passwords"))
            }
        }
    }
}

// MARK: - For AI

/// Where Selancar may sign in for AI without asking, and each time it did.
private struct SignInForAISection: View {
    let passwords: Passwords
    @State private var showsUses = false

    var body: some View {
        Section {
            ForEach(passwords.forAI.always) { permission in
                SettingRow(URL(string: permission.site)?.siteName ?? permission.site) {
                    HStack(spacing: 10) {
                        if !permission.username.isEmpty {
                            Text(permission.username).foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.middle)
                        }
                        Button(say("Remove")) { passwords.forAI.remove(permission) }
                            .accessibilityLabel(say("Ask again on \(URL(string: permission.site)?.siteName ?? permission.site)"))
                    }
                }
            }
            if passwords.forAI.always.isEmpty {
                SettingRow(say("Always allowed")) {
                    Text(passwords.forAI.canKeep ? say("Nowhere") : say("Not in this build")).foregroundStyle(Theme.quiet)
                }
            }
            let uses = passwords.choices.uses ?? []
            if !uses.isEmpty {
                SettingRow(say(uses.count, "Used once", "Used \(uses.count) times")) {
                    HStack(spacing: 10) {
                        Button(showsUses ? say("Hide") : say("Show")) { showsUses.toggle() }
                        Button(say("Clear")) { passwords.forgetUses() }.accessibilityLabel(say("Clear this list"))
                    }
                }
                if showsUses {
                    ForEach(uses) { use in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(URL(string: use.site)?.siteName ?? use.site).words(13, .medium).foregroundStyle(Theme.ink)
                                Spacer(minLength: 8)
                                Text(use.at.formatted(date: .abbreviated, time: .shortened)).words(12).foregroundStyle(
                                    Theme.quiet)
                            }
                            Text(detail(use)).words(12).foregroundStyle(use.worked ? Theme.quiet : Theme.warning).lineLimit(1)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        } header: {
            Text(say("Sign in for AI"))
        } footer: {
            Text(
                passwords.forAI.canKeep
                    ? say(
                        "AI can sign in for you without ever seeing your password. You confirm it with Touch ID. For banks, payment, email and accounts that open others you confirm every time. Selancar knows many of them but not all, so look at this list now and then. Codes and passkeys stay with you."
                    )
                    : say(
                        "AI can sign in for you without ever seeing your password. You confirm it with Touch ID. “Always Here” needs a place in the Keychain that only Selancar can write into, and macOS gives it only to a build with our signature. Codes and passkeys stay with you."
                    )
            ).modifier(SettingsFooter())
        }
        .task { passwords.forAI.read() }
    }

    private func detail(_ use: SignInUse) -> String {
        let result = use.worked ? say("Signed in") : say("The site did not take it")
        return use.chat.isEmpty ? result : "\(result) · \(use.chat)"
    }
}

// MARK: - Saved

private struct SavedSection: View {
    let passwords: Passwords
    @State private var search = ""
    @State private var open: SavedEntry.ID?
    @State private var edited: Edited?

    /// More would be slow, and nobody reads them all.
    private static let most = 200

    struct Edited: Identifiable {
        let id = UUID()
        var login: SavedLogin?
    }

    var body: some View {
        Section(say("Passwords and passkeys")) {
            if passwords.isUnlocked {
                HStack {
                    PromptField(say("Search"), text: $search, prompt: say("Search")).accessibilityLabel(say("Search passwords"))
                        .quietField()
                    Button(say("Add…")) { edited = Edited() }
                    Button(say("Lock")) { passwords.lockAgain() }
                }
                let found = found
                if found.isEmpty {
                    Text(search.isEmpty ? say("Nothing is saved yet.") : say("Nothing found.")).foregroundStyle(Theme.quiet)
                }
                ForEach(found.prefix(Self.most)) { entry in
                    let isOpen = open == entry.id
                    switch entry {
                    case .login(let login):
                        LoginRow(passwords: passwords, login: login, isOpen: isOpen) {
                            open = isOpen ? nil : entry.id
                        } edit: {
                            edited = Edited(login: login)
                        }
                    case .passkey(let passkey):
                        PasskeyRow(vault: passwords.passkeys, passkey: passkey, isOpen: isOpen) { open = isOpen ? nil : entry.id }
                    }
                }
                if found.count > Self.most {
                    Text(say("\(found.count - Self.most) more. Search to find them.")).foregroundStyle(Theme.quiet)
                }
            } else {
                SettingRow(say("Look up, change and delete them")) {
                    Button(say("Unlock…")) { Task { await passwords.unlock() } }.accessibilityLabel(say("Unlock passwords"))
                }
            }
        }
        .sheet(item: $edited) { LoginEditor(passwords: passwords, login: $0.login).asSheet() }
        if passwords.isUnlocked, !passwords.logins.never.isEmpty {
            Section(say("Never saved")) {
                ForEach(passwords.logins.never, id: \.self) { site in
                    SettingRow(URL(string: site)?.siteName ?? site) {
                        Button(say("Ask Again")) { passwords.askAgain(at: site) }.accessibilityLabel(say("Ask again at \(site)"))
                    }
                    .help(site)
                }
            }
        }
    }

    private var found: [SavedEntry] {
        SavedEntry.list(passwords.logins.saved, passwords.passkeys.passkeys).filter {
            search.isEmpty || $0.words.contains { $0.localizedCaseInsensitiveContains(search) }
        }
    }
}

/// A password or a passkey, together by site.
enum SavedEntry: Identifiable, Equatable {
    case login(SavedLogin)
    case passkey(Passkey)

    var id: String {
        switch self {
        case .login(let login): "password " + login.id
        case .passkey(let passkey): "passkey " + passkey.id.base64EncodedString()
        }
    }
    var site: String {
        switch self {
        case .login(let login): URL(string: login.site)?.siteName ?? login.site
        case .passkey(let passkey): passkey.site
        }
    }
    /// What a search looks through.
    var words: [String] {
        switch self {
        case .login(let login): [login.site, login.username]
        case .passkey(let passkey): [passkey.site, passkey.label, passkey.name, say("Passkey")]
        }
    }

    static func list(_ logins: [SavedLogin], _ passkeys: [Passkey]) -> [SavedEntry] {
        // In the order they came in where the site is the same: names of passwords, then the newest passkey.
        let all = logins.map(SavedEntry.login) + passkeys.map(SavedEntry.passkey)
        return all.enumerated().map { (place: $0.offset, site: $0.element.site, entry: $0.element) }.sorted {
            let order = $0.site.localizedStandardCompare($1.site)
            return order == .orderedSame ? $0.place < $1.place : order == .orderedAscending
        }
        .map(\.entry)
    }
}

/// Selancar keeps nobody: what is here can go to another app.
private struct MovingSection: View {
    let passwords: Passwords
    @State private var moving: PasswordMoving?

    var body: some View {
        Section {
            SettingRow(say("Move to another app")) {
                Button(say("Move…")) {
                    Task {
                        await passwords.unlock()
                        if passwords.isUnlocked { moving = PasswordMoving(passwords) }
                    }
                }
                .accessibilityLabel(say("Move passwords and passkeys to another app"))
            }
        } footer: {
            Text(
                say(
                    "Passkeys that Selancar makes are kept on this Mac only. A file is the way to have them on another device too, or after you lose this Mac. Because they can move, they are as well protected as in a password app, but not as well as a passkey that is locked into the chip of a Mac."
                )
            )
            .modifier(SettingsFooter())
        }
        .sheet(item: $moving) { MovingSheet(moving: $0) }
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
                        Text(login.username.isEmpty ? say("No username") : login.username).words(12)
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
                        .accessibilityLabel(password == nil ? say("Hidden password") : say("Password"))
                        .accessibilityValue(password?.value ?? "")
                    Spacer(minLength: 0)
                    Button(password == nil ? say("Show") : say("Hide")) {
                        if password != nil { return password = nil }
                        Task { password = await passwords.password(of: login) }
                    }
                    Copying(copy: { await passwords.copy(login) }) { isCopied, press in
                        Button(action: press) { CopyWords(title: say("Copy"), isCopied: isCopied) }
                    }
                    Button(say("Edit…"), action: edit)
                    Button(say("Delete…")) { isAsking = true }
                }
                .padding(.leading, 30)
                .onDisappear { password = nil }
            }
        }
        .confirmationDialog(say("Delete the password for \(site)?"), isPresented: $isAsking) {
            Button(say("Delete"), role: .destructive) { passwords.delete(login) }
        } message: {
            Text(say("This cannot be undone."))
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
        SheetForm(title: login == nil ? say("Add a password") : say("Change the password"), width: 440) {
            Section {
                // Another site would be another password.
                SettingField(say("Website"), text: $url, prompt: "example.com").disabled(login != nil).autocorrectionDisabled()
                SettingField(say("Username"), text: $username).autocorrectionDisabled()
                SettingField(say("Password"), text: $password, isSecret: true).autocorrectionDisabled()
            } footer: {
                if let problem { Text(problem).modifier(SettingsFooter()).foregroundStyle(Theme.warning) }
            }
        } buttons: {
            Spacer()
            Button(say("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(say("Save")) { save() }.buttonStyle(.main).keyboardShortcut(.defaultAction)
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
    let shell: ShellModel
    let passwords: Passwords

    var body: some View {
        Section {
            SettingRow(last.map(Self.text) ?? say("From another browser on this Mac")) {
                Button(last == nil ? say("Import…") : say("Import Again")) { shell.openImport() }
                    .accessibilityLabel(say("Import passwords from another browser"))
            }
            SettingRow(say("From a file of Chrome, Google or another app")) {
                Button(say("Choose File…")) { chooseFile() }.accessibilityLabel(say("Choose a file with passwords"))
            }
            ImportState(passwords: passwords)
        } header: {
            Text(say("Import passwords"))
        } footer: {
            Text(
                say(
                    "Passwords are copied into Selancar. Import Again brings what is new or changed, and asks when both sides changed. It only runs when you click, and nothing goes back to the other browser."
                )
            )
            .modifier(SettingsFooter())
        }
        .disabled(passwords.importing == .working)
    }

    private var last: Date? { passwords.choices.imports?.values.compactMap(\.last).max() }

    private static func text(_ last: Date) -> String {
        say("From another browser, last on \(last.formatted(date: .abbreviated, time: .shortened))")
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.message = say("Choose the file with your passwords.")
        panel.prompt = say("Import")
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
        case .working: SettingRow(say("Importing…")) { ProgressView().controlSize(.small) }
        case .done(let text): Text(text).foregroundStyle(Theme.quiet)
        case .problem(let text): Text(text).foregroundStyle(Theme.warning)
        }
        if passwords.leftover != nil {
            LabeledContent {
                Button(say("Keep")) { passwords.keepFile() }.accessibilityLabel(say("Keep the file"))
                Button(say("Move File to Trash")) { passwords.throwAway() }
            } label: {
                Text(say("Anyone who opens the file can read your passwords."))
            }
        }
        ForEach(passwords.conflicts) { conflict in
            LabeledContent {
                Button(say("Keep Mine")) { Task { await passwords.settle(conflict, takesNew: false) } }
                Button(say("Use Imported")) { Task { await passwords.settle(conflict, takesNew: true) } }
            } label: {
                Text(conflict.site)
                Text(say("\(conflict.username.isEmpty ? say("No username") : conflict.username) has another password here"))
            }
        }
        if passwords.conflicts.count > 1 {
            SettingRow(say("All \(passwords.conflicts.count)")) {
                Button(say("Keep Mine")) { Task { await passwords.settleAll(takesNew: false) } }
                    .accessibilityLabel(say("Keep all of mine"))
                Button(say("Use Imported")) { Task { await passwords.settleAll(takesNew: true) } }
                    .accessibilityLabel(say("Use all imported"))
            }
        }
    }
}
