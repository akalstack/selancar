import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// What Apple Passwords offers for the field the person is in.
struct AppleOffer {
    enum Row: Equatable {
        case connect
        case login(AppleLogin)
        case code(AppleCode)
    }
    let field: PasswordField
    let host: String
    var rows: [Row] = []
    /// They left the field before the answer came.
    var isLeft = false
}

extension ShellModel {
    var applePasswords: ApplePasswords { space.passwords.apple }

    /// Asked for in this window.
    var applePairing: ApplePasswords.Pairing? {
        guard let pairing = applePasswords.pairing, pairing.window == ObjectIdentifier(self) else { return nil }
        return pairing
    }

    /// The site, when it is one that passwords are filled in on: https at its usual place, or this Mac.
    static func appleHost(_ site: String) -> String? {
        guard let url = URL(string: site), let host = url.host()?.lowercased() else { return nil }
        let isHere = host == "localhost" || host.hasSuffix(".localhost") || host == "127.0.0.1"
        guard isHere || url.scheme == "https" && (url.port ?? 443) == 443 else { return nil }
        return host
    }

    func offerApple(_ field: PasswordField, on page: PageModel) async {
        guard space.passwords.place == .apple, let host = Self.appleHost(field.site) else { return }
        page.appleOffer = AppleOffer(field: field, host: host)
        let apple = applePasswords
        await apple.check()
        var rows: [AppleOffer.Row] = []
        switch apple.state {
        case .unknown, .notAvailable: break
        case .locked: rows = [.connect]
        case .ready:
            if field.isCode {
                rows = await apple.code(for: host).map { [.code($0)] } ?? []
            } else {
                rows = await apple.logins(for: host).map { .login($0) }
            }
            // It can have ended just now.
            if apple.state == .locked { rows = [.connect] }
        }
        // The person went on to another field meanwhile.
        guard page.appleOffer?.field == field, page.appleOffer?.isLeft == false, !rows.isEmpty else { return }
        page.appleOffer?.rows = rows
        var list = PasswordSuggestions(rows: rows.map(Self.row), field: field.place)
        list.isFromApple = true
        page.suggestions = list
    }

    private static func row(_ row: AppleOffer.Row) -> PasswordSuggestions.Row {
        switch row {
        case .connect: PasswordSuggestions.Row(name: "Connect Apple Passwords…", kind: .connect)
        case .login(let login): PasswordSuggestions.Row(name: login.username)
        case .code(let code): PasswordSuggestions.Row(name: code.username, kind: .code)
        }
    }

    func selectSuggestion(_ index: Int?, of page: PageModel) {
        if page.suggestions?.isFromApple == true {
            page.suggestions?.selected = index
        } else {
            (page.engine as? any PasswordPage)?.selectSuggestion(index)
        }
    }

    func acceptSuggestion(_ index: Int, of page: PageModel) {
        guard page.suggestions?.isFromApple == true else {
            (page.engine as? any PasswordPage)?.acceptSuggestion(index)
            return
        }
        guard let offer = page.appleOffer, offer.rows.indices.contains(index) else { return }
        closeAppleList(of: page)
        let apple = applePasswords
        Task {
            switch offer.rows[index] {
            case .connect: await apple.connect(in: ObjectIdentifier(self))
            case .login(let login):
                guard let password = await apple.password(of: login, for: offer.host) else { return }
                // The engine looks again whether the same site is still there.
                (page.engine as? any PasswordPage)?.fill(offer.field.request, username: login.username, password: password)
            case .code(let code):
                (page.engine as? any PasswordPage)?.fill(offer.field.request, username: "", password: Secret(code.code ?? ""))
            }
        }
    }

    private func closeAppleList(of page: PageModel) { withAnimation(motion.fade) { page.suggestions = nil } }

    /// The list of the engine has its keys from Chromium. This one has them from here, and everything else goes to the page.
    func pressInAppleList(_ event: NSEvent) -> Bool {
        guard view == .page, let page = store.activePage, let list = page.suggestions, list.isFromApple,
            event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift])
        else { return false }
        switch event.keyCode {
        case 125: page.suggestions?.selected = min((list.selected ?? -1) + 1, list.rows.count - 1)
        case 126: page.suggestions?.selected = max((list.selected ?? list.rows.count) - 1, 0)
        case 53: closeAppleList(of: page)
        case 36, 76:
            guard let selected = list.selected else { return false }
            acceptSuggestion(selected, of: page)
        default: return false
        }
        return true
    }

    func pairApple(code: String) async {
        guard await applePasswords.pair(code: code) else { return }
        stage?.focusPage()
        // Where the person was before macOS asked.
        if let page = store.activePage, let field = page.appleOffer?.field { await offerApple(field, on: page) }
    }

    func saveInApple(_ sent: SentPassword) async {
        // The engine sends nothing from a private window. This is for the day it does.
        guard space.passwords.place == .apple, !space.isPrivate, let host = Self.appleHost(sent.site) else { return }
        let apple = applePasswords
        await apple.check()
        guard apple.state != .notAvailable, await !apple.save(sent, for: host) else { return }
        guard apple.state == .locked else { return notify(Notice(text: "Apple Passwords did not take the password.")) }
        notify(
            Notice(
                text: "Nothing was saved. Apple Passwords is not connected.",
                action: ("Connect…", { [unowned self] in Task { await apple.connect(in: ObjectIdentifier(self)) } })))
    }
}

/// The six digits that macOS shows in a window of its own.
struct AppleCodeCard: View {
    let shell: ShellModel
    let pairing: ApplePasswords.Pairing
    static let height: CGFloat = 142

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "key.fill").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.accent)
                    .frame(width: 22).accessibilityHidden(true)
                Text(AppleCodeField.text(pairing)).font(.system(size: 13)).foregroundStyle(Theme.ink).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            AppleCodeField(pairing: pairing, isLarge: true) { code in Task { await shell.pairApple(code: code) } }
            Spacer(minLength: 8)
            HStack {
                Spacer(minLength: 0)
                NoticeButton(title: "Cancel", isMain: false) {
                    withAnimation(shell.motion.morph(.entry)) { shell.applePasswords.cancelPairing() }
                }
            }
        }
        .padding(14)
        .frame(maxHeight: .infinity)
        .background(FloatingPanel(shape: RoundedRectangle(cornerRadius: 12, style: .continuous)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Connect Apple Passwords")
    }
}

/// Goes on by itself after the sixth digit.
struct AppleCodeField: View {
    let pairing: ApplePasswords.Pairing
    var isLarge = false
    let done: (String) -> Void
    @State private var code = ""
    @FocusState private var isFocused: Bool

    static func text(_ pairing: ApplePasswords.Pairing) -> String {
        pairing.problem ?? "Type the six digits that macOS shows to connect Apple Passwords."
    }

    var body: some View {
        PromptField("Six digits", text: $code, prompt: "000000").labelsHidden().accessibilityLabel("Six digits")
            .textFieldStyle(.plain).font(.system(size: isLarge ? 15 : 13).monospacedDigit()).foregroundStyle(Theme.ink)
            .autocorrectionDisabled().focused($isFocused).disabled(pairing.isWaiting)
            .padding(.horizontal, 10).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.field))
            .onChange(of: code) {
                let digits = String(code.filter { $0.isASCII && $0.isNumber }.prefix(6))
                if digits != code { code = digits }
                if digits.count == 6, !pairing.isWaiting { done(digits) }
            }
            .onChange(of: pairing.isWaiting, initial: true) {
                guard !pairing.isWaiting else { return }
                code = ""
                isFocused = true
            }
    }
}
