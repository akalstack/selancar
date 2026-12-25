import Foundation
import Security
import SelancarAI

/// What macOS says about the programs that come to the way in, and what the core tells about them.
nonisolated final class OutsideDoor: OutsideWatcher {
    /// Programs that run what others wrote.
    private static let runners: Set<String> = ["node", "bun", "deno", "ruby", "perl", "java", "osascript"]
    private let heard: @Sendable (OutsideNews) -> Void

    enum OutsideNews: Sendable {
        case asks(OutsideAsk), asksNoMore(String), wakes(String), changed
    }

    init(_ heard: @escaping @Sendable (OutsideNews) -> Void) { self.heard = heard }

    func asks(ask: OutsideAsk) { heard(.asks(ask)) }
    func asksNoMore(app: String) { heard(.asksNoMore(app)) }
    func wakes(profile: String) { heard(.wakes(profile)) }
    func changed() { heard(.changed) }

    /// With the token macOS looks at one run of one program. If the process has become another program since, there is no
    /// answer.
    func program(pid: UInt32, token: Data) -> OutsideProgram? {
        let who: [CFString: Any] = token.isEmpty ? [kSecGuestAttributePid: Int(pid)] : [kSecGuestAttributeAudit: token]
        var code: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, who as CFDictionary, [], &code) == errSecSuccess, let code else { return nil }
        return Self.describe(code)
    }

    private static func describe(_ code: SecCode) -> OutsideProgram? {
        var fixed: SecStaticCode?, place: CFURL?
        guard SecCodeCopyStaticCode(code, [], &fixed) == errSecSuccess, let fixed,
            SecCodeCopyPath(fixed, [], &place) == errSecSuccess, let url = place as URL?
        else { return nil }
        var info: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        let isValid = SecCodeCheckValidity(code, [], nil) == errSecSuccess
        let facts =
            SecCodeCopySigningInformation(fixed, flags, &info) == errSecSuccess ? info as? [CFString: Any] ?? [:] : [:]
        // An app is its bundle there, and the program in it is what runs.
        let path = (facts[kSecCodeInfoMainExecutable] as? URL ?? url).path(percentEncoded: false)
        let file = URL(filePath: path).lastPathComponent
        // Anybody can write any name into a signature that no certificate stands behind.
        let isSigned = isValid && isFromApple(code)
        let team = isSigned ? facts[kSecCodeInfoTeamIdentifier] as? String : nil
        let certificates = facts[kSecCodeInfoCertificates] as? [SecCertificate] ?? []
        return OutsideProgram(
            path: path, name: name(of: url, file), maker: team == nil ? nil : certificates.first.flatMap(maker), team: team,
            identifier: team == nil ? nil : facts[kSecCodeInfoIdentifier] as? String,
            runsOthers: runners.contains(file) || file.lowercased().hasPrefix("python"))
    }

    /// Signed with a certificate that Apple gave a developer.
    private static func isFromApple(_ code: SecCode) -> Bool {
        var wanted: SecRequirement?
        guard SecRequirementCreateWithString("anchor apple generic" as CFString, [], &wanted) == errSecSuccess else {
            return false
        }
        return SecCodeCheckValidity(code, [], wanted) == errSecSuccess
    }

    /// "Anthropic PBC", from "Developer ID Application: Anthropic PBC (Q6L2SF6YDW)".
    private static func maker(_ certificate: SecCertificate) -> String? {
        guard let summary = SecCertificateCopySubjectSummary(certificate) as String? else { return nil }
        // Programs that came with macOS or Xcode.
        if summary == "Software Signing" { return "Apple" }
        let name = summary.split(separator: ": ", maxSplits: 1).last.map(String.init) ?? summary
        return name.replacing(/\s\([A-Z0-9]{10}\)$/, with: "")
    }

    private static func name(of url: URL, _ file: String) -> String {
        if url.pathExtension == "app" { return url.deletingPathExtension().lastPathComponent }
        // Claude Code keeps its program in a file with the name of the version.
        guard file.first?.isNumber == true else { return file }
        let parents = url.pathComponents.dropLast().reversed()
        return parents.first { !["versions", "bin", "MacOS"].contains($0) } ?? file
    }

    /// Who signed the Selancar that runs, and so must have signed its small program.
    static var ownTeam: String? {
        var me: SecCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me else { return nil }
        return describe(me)?.team
    }
}
