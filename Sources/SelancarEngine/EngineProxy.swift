import Foundation
import Network

/// The way of a whole profile to the network. What cannot go through it stops.
nonisolated public struct EngineProxy: Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case http, https, socks5 }

    public var kind: Kind
    public var host: String
    public var port: Int
    /// Empty for none. A SOCKS5 proxy with one is not possible, because Chromium cannot sign in there.
    public var name: String
    public var password: Secret

    public init(kind: Kind, host: String, port: Int, name: String = "", password: Secret = Secret("")) {
        (self.kind, self.host, self.port) = (kind, host, port)
        (self.name, self.password) = kind == .socks5 ? ("", Secret("")) : (name, password)
    }

    /// Such as "socks5://proxy.example:1080".
    public var server: String { "\(kind.rawValue)://\(host):\(port)" }

    /// For what macOS loads: pages of its own engine, and what Selancar loads for this profile.
    public var configuration: ProxyConfiguration {
        let place = NWEndpoint.hostPort(
            host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: UInt16(clamping: port)) ?? .any)
        var made =
            switch kind {
            case .http: ProxyConfiguration(httpCONNECTProxy: place)
            case .https: ProxyConfiguration(httpCONNECTProxy: place, tlsOptions: NWProtocolTLS.Options())
            case .socks5: ProxyConfiguration(socksv5Proxy: place)
            }
        made.allowFailover = false
        if !name.isEmpty { made.applyCredential(username: name, password: password.value) }
        return made
    }
}

/// Who looks up the names of sites.
nonisolated public enum SecureNames: Equatable, Sendable {
    case off
    /// Encrypted when the one of the network can do it.
    case automatic
    /// Always this one, such as "https://dns.example/dns-query".
    case server(String)
}
