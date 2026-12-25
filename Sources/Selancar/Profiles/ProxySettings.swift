import SelancarCore
import SelancarEngine
import SwiftUI

/// The proxy of one profile. It is kept only after it worked once, or when the person says so anyway.
struct ProxyEditor: View {
    let profile: Profile
    let proxy: ProfileProxy
    /// The pages of the profile load again.
    let changed: () -> Void
    @State private var choice = ProxyChoice()
    @State private var address = ""
    @State private var port = ""
    @State private var password = ""
    @State private var answer: ProfileProxy.Answer?
    @State private var tested: EngineProxy?
    @State private var isBusy = false
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    private var wanted: ProxyChoice {
        var choice = choice
        choice.read(address)
        if let port = Int(port) { choice.port = port }
        if choice.kind == .socks5 { choice.name = "" }
        return choice
    }
    private var engineProxy: EngineProxy { proxy.proxy(wanted, password: password.isEmpty ? nil : password) }
    private var works: Bool { answer == .works && tested == engineProxy }

    var body: some View {
        SheetForm(title: say("Proxy for \(profile.displayName)"), width: 460) {
            Section {
                SettingPicker(say("Kind"), selection: $choice.kind) {
                    Text("HTTP").tag(EngineProxy.Kind.http)
                    Text("HTTPS").tag(EngineProxy.Kind.https)
                    Text("SOCKS5").tag(EngineProxy.Kind.socks5)
                }
                SettingField(say("Address"), text: $address, prompt: "proxy.example").autocorrectionDisabled().onSubmit(tidy)
                SettingField(say("Port"), text: $port, prompt: "8080", width: 90).autocorrectionDisabled()
                if choice.kind != .socks5 {
                    SettingField(say("Name"), text: $choice.name, prompt: say("If it wants one")).autocorrectionDisabled()
                    if !choice.name.isEmpty {
                        SettingField(
                            say("Password"), text: $password, prompt: proxy.hasPassword ? say("Unchanged") : "", isSecret: true)
                    }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if let status { Text(status.words).foregroundStyle(status.isBad ? Theme.warning : Theme.ink) }
                    Text(about)
                }
                .modifier(SettingsFooter())
            }
        } buttons: {
            if proxy.isOn { Button(say("Turn Off"), role: .destructive) { keep(nil) }.disabled(isBusy) }
            Button(say("Test")) { test() }.disabled(isBusy || !wanted.isComplete)
                .hoverLabel(say("Opens example.com through it"))
            if isBusy { ProgressView().controlSize(.small).accessibilityLabel(say("Working")) }
            Spacer()
            Button(say("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(answer != nil && !works ? say("Use Anyway") : say("Use")) {
                works || answer != nil ? keep(wanted) : test(andKeep: true)
            }
            .buttonStyle(.main).keyboardShortcut(.defaultAction).disabled(isBusy || !wanted.isComplete)
        }
        .onAppear {
            guard let kept = proxy.choice else { return }
            (choice, address, port) = (kept, kept.host, String(kept.port))
        }
        .onChange(of: engineProxy) { if tested != engineProxy { answer = nil } }
    }

    private var status: (words: String, isBad: Bool)? {
        if let problem { return (problem, true) }
        return switch answer {
        case .works: (say("It works."), false)
        case .wrongPassword: (say("It did not take the name and the password."), true)
        case .silent(let reason):
            (
                choice.kind == .socks5
                    ? say("No page came through it. \(reason)")
                    : say("No page came through it. \(reason) Some proxies stay silent when the name or the password is wrong."),
                true
            )
        case nil: nil
        }
    }

    private var about: String {
        var words = [
            say(
                "Pages, downloads and extensions of this profile go through it, or not at all. Open pages load again. Sites on this Mac itself are reached directly."
            ),
            say(
                "Video calls work only when the proxy lets them through. AI and the updates of Selancar do not use it. An extension that sets a proxy of its own comes first."
            ),
        ]
        if choice.kind == .http, !choice.name.isEmpty {
            words.append(say("The way to an HTTP proxy is not encrypted. Others in your network could read its password."))
        }
        if choice.kind == .socks5 { words.append(say("Only a SOCKS5 proxy without a password can be used.")) }
        return words.joined(separator: "\n")
    }

    /// Somebody pasted the whole address.
    private func tidy() {
        let new = wanted
        guard address.contains(":") else { return }
        (choice.kind, address, port) = (new.kind, new.host, String(new.port))
    }

    private func test(andKeep keeps: Bool = false) {
        tidy()
        let asked = engineProxy
        (isBusy, problem) = (true, nil)
        Task {
            let said = await ProfileProxy.test(asked)
            (answer, tested, isBusy) = (said, asked, false)
            if keeps, said == .works, asked == engineProxy { keep(wanted) }
        }
    }

    private func keep(_ new: ProxyChoice?) {
        isBusy = true
        Task {
            do throws(ProfileProxy.Problem) {
                try await proxy.change(to: new, password: password.isEmpty ? nil : password)
                changed()
                dismiss()
            } catch { problem = say("This could not be kept, so nothing has changed. Is the Keychain open?") }
            isBusy = false
        }
    }
}

extension ShellModel {
    /// Only while the profile has a proxy. A click leads to it.
    var proxyMark: String? {
        guard let choice = space.proxy.choice, view == .page, !(store.activePage?.url?.isOwnPage ?? true) else { return nil }
        return say("Goes through \(choice.host)")
    }
}
