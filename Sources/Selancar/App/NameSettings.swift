import SelancarEngine
import SwiftUI

/// Who looks up the names of sites, for all profiles.
struct NameChoice: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable { case automatic, cloudflare, quad9, google, own, off }
    var kind = Kind.automatic
    /// For `own`.
    var address = ""

    static let servers: [Kind: String] = [
        .cloudflare: "https://chrome.cloudflare-dns.com/dns-query", .quad9: "https://dns.quad9.net/dns-query",
        .google: "https://dns.google/dns-query{?dns}",
    ]

    var names: SecureNames {
        switch kind {
        case .automatic: .automatic
        case .off: .off
        case .own: .server(address)
        case .cloudflare, .quad9, .google: .server(Self.servers[kind] ?? "")
        }
    }

    /// Only an encrypted address, with a place on it.
    static func isServer(_ text: String) -> Bool {
        guard let parts = URLComponents(string: text.replacing("{?dns}", with: "")) else { return false }
        return parts.scheme == "https" && parts.host?.isEmpty == false && parts.user == nil && parts.path.count > 1
    }
}

/// Part of Privacy.
struct NameSettings: View {
    let engine: any BrowserEngine
    @State private var choice = PageChoices.names
    @State private var address = PageChoices.names.address

    var body: some View {
        if engine.choices != nil {
            Section {
                SettingPicker(say("Secure DNS"), selection: $choice.kind) {
                    Text(say("Automatic")).tag(NameChoice.Kind.automatic)
                    Divider()
                    Text("Cloudflare").tag(NameChoice.Kind.cloudflare)
                    Text("Quad9").tag(NameChoice.Kind.quad9)
                    Text("Google").tag(NameChoice.Kind.google)
                    Text(say("Another one")).tag(NameChoice.Kind.own)
                    Divider()
                    Text(say("Off")).tag(NameChoice.Kind.off)
                }
                .onChange(of: choice.kind) { save() }
                if choice.kind == .own {
                    SettingField(say("Its address"), text: $address, prompt: "https://dns.example/dns-query")
                        .autocorrectionDisabled().onSubmit(save)
                        .onChange(of: address) { if NameChoice.isServer(address) { save() } }
                }
            } footer: {
                Text(words).modifier(SettingsFooter())
            }
        }
    }

    private var words: String {
        switch choice.kind {
        case .automatic: say("Looks up the names of sites encrypted when the DNS of your network can do it.")
        case .off: say("Others in your network can see which sites you open.")
        case .own where !NameChoice.isServer(address): say("Until there is an address that begins with https, nothing changes.")
        case .cloudflare, .quad9, .google, .own:
            say(
                "Names are looked up there, or not at all. A network with a page to sign in, such as in a hotel, may need Automatic for a moment."
            )
        }
    }

    private func save() {
        var new = choice
        new.address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if new.kind == .own, !NameChoice.isServer(new.address) { return }
        choice = new
        PageChoices.names = new
    }
}
