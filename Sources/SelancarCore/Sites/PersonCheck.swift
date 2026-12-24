import Foundation

/// The tests with which sites want to know that a person is there. AI never presses, types or reads in one: the person
/// does it. Known by the addresses of their makers.
public enum PersonCheck: String, CaseIterable, Codable, Sendable {
    case reCAPTCHA
    case hCaptcha
    /// The box in a page, and the page that comes before a whole site.
    case cloudflare
    case awsWAF
    case arkose

    /// The name that people know it by.
    public var title: String {
        switch self {
        case .reCAPTCHA: "reCAPTCHA"
        case .hCaptcha: "hCaptcha"
        case .cloudflare: "Cloudflare"
        case .awsWAF: "AWS"
        case .arkose: "Arkose"
        }
    }

    /// The maker whose frame has this address.
    public init?(frame url: URL) {
        guard url.scheme == "https" || url.scheme == "http", let host = url.host()?.lowercased() else { return nil }
        func isOn(_ sites: String...) -> Bool { sites.contains { host == $0 || host.hasSuffix("." + $0) } }
        if isOn("google.com", "recaptcha.net"), url.path().hasPrefix("/recaptcha/") {
            self = .reCAPTCHA
        } else if isOn("hcaptcha.com") {
            self = .hCaptcha
        } else if host == "challenges.cloudflare.com" {
            self = .cloudflare
        } else if isOn("awswaf.com") {
            self = .awsWAF
        } else if isOn("arkoselabs.com", "funcaptcha.com") {
            self = .arkose
        } else {
            return nil
        }
    }

    public static func isPart(_ url: URL) -> Bool { PersonCheck(frame: url) != nil }
}
