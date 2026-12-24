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
        SheetForm(title: "Proxy for \(profile.displayName)", width: 460) {
            Section {
                SettingPicker("Kind", selection: $choice.kind) {
                    Text("HTTP").tag(EngineProxy.Kind.http)
                    Text("HTTPS").tag(EngineProxy.Kind.https)
                    Text("SOCKS5").tag(EngineProxy.Kind.socks5)
                }
                SettingField("Address", text: $address, prompt: "proxy.example").autocorrectionDisabled().onSubmit(tidy)
                SettingField("Port", text: $port, prompt: "8080", width: 90).autocorrectionDisabled()
                if choice.kind != .socks5 {
                    SettingField("Name", text: $choice.name, prompt: "If it wants one").autocorrectionDisabled()
                    if !choice.name.isEmpty {
                        SettingField(
                            "Password", text: $password, prompt: proxy.hasPassword ? "Unchanged" : "", isSecret: true)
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
            if proxy.isOn { Button("Turn Off", role: .destructive) { keep(nil) }.disabled(isBusy) }
            Button("Test") { test() }.disabled(isBusy || !wanted.isComplete)
                .hoverLabel("Opens example.com through it")
            if isBusy { ProgressView().controlSize(.small).accessibilityLabel("Working") }
            Spacer()
            Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(answer != nil && !works ? "Use Anyway" : "Use") { works || answer != nil ? keep(wanted) : test(andKeep: true) }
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
        case .works: ("It works.", false)
        case .wrongPassword: ("It did not take the name and the password.", true)
        case .silent(let reason):
            (
                "No page came through it. \(reason)"
                    + (choice.kind == .socks5 ? "" : " Some proxies stay silent when the name or the password is wrong."), true
            )
        case nil: nil
        }
    }

    private var about: String {
        var words = [
            "Pages, downloads and extensions of this profile go through it, or not at all. Open pages load again. Sites on this Mac itself are reached directly.",
            "Video calls work only when the proxy lets them through. AI and the updates of Selancar do not use it. An extension that sets a proxy of its own comes first.",
        ]
        if choice.kind == .http, !choice.name.isEmpty {
            words.append("The way to an HTTP proxy is not encrypted. Others in your network could read its password.")
        }
        if choice.kind == .socks5 { words.append("Only a SOCKS5 proxy without a password can be used.") }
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
            } catch { problem = "This could not be kept, so nothing has changed. Is the Keychain open?" }
            isBusy = false
        }
    }
}

extension ShellModel {
    /// Only while the profile has a proxy. A click leads to it.
    var proxyMark: String? {
        guard let choice = space.proxy.choice, view == .page, !(store.activePage?.url?.isOwnPage ?? true) else { return nil }
        return "Goes through \(choice.host)"
    }
}
