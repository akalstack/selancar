import SelancarCore
import SelancarEngine
import SwiftUI

/// Settings > Passwords > Move to Another App.
struct MovingSheet: View {
    @Bindable var moving: PasswordMoving
    @State private var chooses = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SheetForm(title: say("Move to another app"), width: 480) {
            if case .done(let done) = moving.state {
                Section {
                    Text(Self.text(done)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    if !done.missing.isEmpty {
                        Text(say("These could not be read and are not in the file: \(say(all: Passwords.short(done.missing)))"))
                            .foregroundStyle(Theme.warning)
                    }
                } footer: {
                    footer(
                        say("Everything also stays in Selancar. Delete it here only when it works in the other app."))
                }
            } else {
                // What macOS asked about is what moves.
                Group {
                    goals
                    what
                    if moving.goal == .bitwarden { lock } else { warning }
                }
                .disabled(moving.state == .working)
            }
        } buttons: {
            if case .done(let done) = moving.state {
                if !done.isDeleted {
                    if moving.goal == .table { Button(say("Delete the File")) { moving.deleteFile() } }
                    Button(say("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([done.file]) }
                }
                Spacer()
                Button(say("Done")) { dismiss() }.buttonStyle(.main).keyboardShortcut(.defaultAction)
            } else {
                if moving.state == .working { ProgressView().controlSize(.small).accessibilityLabel(say("Working")) }
                Spacer()
                Button(say("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(say("Continue…")) { Task { await moving.move() } }.buttonStyle(.main).keyboardShortcut(.defaultAction)
                    .disabled(!moving.canMove)
            }
        }
        .onChange(of: moving.passwords.isUnlocked) {
            if !moving.passwords.isUnlocked, moving.state == .choosing { dismiss() }
        }
        .interactiveDismissDisabled(moving.state == .working)
    }

    private var goals: some View {
        Section {
            ForEach(PasswordMoving.Goal.allCases, id: \.self) { goal in
                PlaceRow(title: Self.title(goal), detail: Self.detail(goal), isChosen: moving.goal == goal, isPossible: true) {
                    moving.goal = goal
                }
            }
        }
    }

    private static func title(_ goal: PasswordMoving.Goal) -> String {
        switch goal {
        case .bitwarden: say("A file for Bitwarden")
        case .table: say("A file for other apps")
        }
    }
    private static func detail(_ goal: PasswordMoving.Goal) -> String {
        switch goal {
        case .bitwarden: say("Passwords and passkeys, locked with a password")
        case .table: say("CSV. Only passwords, and not locked")
        }
    }

    private var what: some View {
        Section {
            SettingRow(say("What moves")) {
                HStack(spacing: 10) {
                    Text(count).foregroundStyle(Theme.quiet)
                    Button(chooses ? say("Hide") : say("Choose…")) { chooses.toggle() }
                }
            }
            if chooses {
                FadingScroll {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(moving.passwords.logins.saved) { login in
                            tick(
                                URL(string: login.site)?.siteName ?? login.site, login.username,
                                isOn: member($moving.logins, login.id))
                        }
                        if moving.goal == .bitwarden {
                            ForEach(moving.passwords.passkeys.passkeys) { passkey in
                                tick(
                                    passkey.site, say("Passkey, \(passkey.label)"), isOn: member($moving.passkeys, passkey.id))
                            }
                        }
                    }
                }
                .frame(height: 200)
            }
        } footer: {
            if let problem = moving.problem { Text(problem).modifier(SettingsFooter()).foregroundStyle(Theme.warning) }
        }
    }

    private var count: String {
        let logins = say(moving.logins.count, "1 password", "\(moving.logins.count) passwords")
        guard moving.goal == .bitwarden, !moving.passwords.passkeys.passkeys.isEmpty else { return logins }
        return say(all: [logins, say(moving.passkeys.count, "1 passkey", "\(moving.passkeys.count) passkeys")])
    }

    private func tick(_ title: String, _ detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(detail.isEmpty ? title : "\(title)  ·  \(detail)", isOn: isOn).toggleStyle(.tick)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
    }

    private func member<ID: Hashable>(_ all: Binding<Set<ID>>, _ id: ID) -> Binding<Bool> {
        Binding(
            get: { all.wrappedValue.contains(id) },
            set: { if $0 { all.wrappedValue.insert(id) } else { all.wrappedValue.remove(id) } })
    }

    private var lock: some View {
        Section {
            SettingField(say("Password for the file"), text: $moving.password, isSecret: true)
            SettingField(say("Once more"), text: $moving.again, isSecret: true)
        } footer: {
            footer(
                !moving.again.isEmpty && moving.again != moving.password
                    ? say("The two are not the same.")
                    : say(
                        "At least \(BitwardenFile.shortestPassword) characters. Bitwarden asks for it when you import, and nobody can open the file without it, also not Selancar."
                    ))
        }
    }

    private var warning: some View {
        Section {
            Text(
                say(
                    "Everyone who opens this file can read your passwords, also programs and backups that see the folder. Delete it as soon as the other app has them."
                )
            )
            .foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
            if !moving.staying.isEmpty {
                Text(
                    say(
                        "Passkeys do not fit into this file and stay here: \(say(all: Passwords.short(moving.staying.map(\.site))))"
                    )
                )
                .foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func footer(_ text: String) -> some View {
        Text(moving.state == .choosing ? text : moving.problem ?? text).modifier(SettingsFooter())
    }

    private static func text(_ done: PasswordMoving.Done) -> String {
        if done.isDeleted { return say("The file is deleted.") }
        var parts: [String] = []
        if done.logins > 0 { parts.append(say(done.logins, "1 password", "\(done.logins) passwords")) }
        if done.passkeys > 0 { parts.append(say(done.passkeys, "1 passkey", "\(done.passkeys) passkeys")) }
        return say("“\(done.file.lastPathComponent)” has \(say(all: parts)).")
    }
}

/// One passkey in the list of what is saved.
struct PasskeyRow: View {
    let vault: PasskeyVault
    let passkey: Passkey
    let isOpen: Bool
    let press: () -> Void
    @State private var name = ""
    @State private var isAsking = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: press) {
                HStack(spacing: 10) {
                    Sign("person.badge.key").foregroundStyle(Theme.symbol).frame(width: 20).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(passkey.site).foregroundStyle(Theme.ink)
                        Text(passkey.label.isEmpty ? say("Passkey") : say("Passkey, \(passkey.label)")).words(12)
                            .foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 0)
                    Sign("chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.symbol)
                        .rotationEffect(.degrees(isOpen ? 180 : 0)).accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(passkey.site), \(say("Passkey")), \(passkey.label)")
            if isOpen {
                Text(Self.dates(passkey)).words(12).foregroundStyle(Theme.quiet).padding(.leading, 30)
                HStack(spacing: 8) {
                    PromptField(say("Name"), text: $name, prompt: passkey.name).quietField().onSubmit(rename)
                    if name != (passkey.title ?? "") { Button(say("Rename"), action: rename) }
                    Button(say("Delete…")) { isAsking = true }
                }
                .padding(.leading, 30)
                .onAppear { name = passkey.title ?? "" }
                if let problem { Text(problem).words(12).foregroundStyle(Theme.warning).padding(.leading, 30) }
            }
        }
        .confirmationDialog(say("Delete the passkey for \(passkey.site)?"), isPresented: $isAsking) {
            Button(say("Delete"), role: .destructive) {
                Task { problem = await vault.delete(passkey) ? nil : say("It was not deleted.") }
            }
        } message: {
            Text(
                say(
                    "\(passkey.site) still knows this passkey, and it cannot be brought back. Make sure that you can sign in there in another way."
                ))
        }
    }

    private func rename() {
        Task { problem = await vault.rename(passkey, to: name) ? nil : say("It could not be saved.") }
    }

    static func dates(_ passkey: Passkey) -> String {
        let used =
            passkey.used.map { say("last used \($0.formatted(date: .abbreviated, time: .omitted))") } ?? say("not used yet")
        return "\(PasskeyVault.day(of: passkey)), \(used)"
    }
}
