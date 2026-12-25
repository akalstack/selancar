import CryptoKit
import Foundation
import SelancarCore
import SelancarEngine

/// Apple Passwords, through the helper program of macOS. There is one for all profiles, because macOS shows its six
/// digits about once for every start of Selancar. Nothing that comes from there is kept.
@Observable
final class ApplePasswords {
    enum State: Equatable {
        case unknown
        /// Apple has not added Selancar to the browsers that may use it, or this macOS has none.
        case notAvailable
        /// The six digits are missing.
        case locked
        case ready
    }
    private(set) var state = State.unknown

    /// The person is asked for the six digits that macOS shows.
    struct Pairing: Equatable {
        /// The window it is asked in. Nil in Settings.
        var window: ObjectIdentifier?
        var isWaiting = true
        var problem: String?
    }
    private(set) var pairing: Pairing?

    @ObservationIgnored private let helper: AppleHelper
    @ObservationIgnored private var checking: Task<Void, Never>?
    /// What was filled in from there needs no question whether to save it. Only a trace of it, with a key of this run.
    @ObservationIgnored private var known: Set<Data> = []
    @ObservationIgnored private let traceKey = SymmetricKey(size: .bits256)

    static let shared = ApplePasswords(helper: LaunchOptions.appleHelper)

    init(helper: AppleHelper) { self.helper = helper }

    /// Whether it can be used, asked once for every start: what macOS allows changes only with an update of macOS.
    func check() async {
        if let checking { return await checking.value }
        let task = Task {
            do {
                try await helper.check()
                if state == .unknown { state = .locked }
            } catch { state = .notAvailable }
        }
        checking = task
        await task.value
    }

    // MARK: The six digits

    func connect(in window: ObjectIdentifier?) async {
        guard pairing?.isWaiting != true else { return }
        pairing = Pairing(window: window)
        do {
            try await helper.showCode()
            // Closed meanwhile.
            pairing?.isWaiting = false
        } catch {
            pairing?.isWaiting = false
            pairing?.problem = say("macOS showed no code. Try again.")
        }
    }

    /// - Returns: Whether they were right.
    func pair(code: String) async -> Bool {
        let digits = code.filter(\.isASCII).filter(\.isNumber)
        guard digits.count == 6, let window = pairing?.window ?? .some(nil), pairing?.isWaiting == false else { return false }
        pairing?.isWaiting = true
        do {
            try await helper.pair(code: digits)
            (state, pairing) = (.ready, nil)
            return true
        } catch {
            guard pairing != nil else { return false }
            // Each code can be tried once, so macOS shows another one.
            pairing = nil
            await connect(in: window)
            if pairing?.problem == nil { pairing?.problem = say("That was not the code. macOS shows a new one.") }
            return false
        }
    }

    func cancelPairing() {
        pairing = nil
        Task { await helper.forgetPairing() }
    }

    // MARK: What it knows

    func logins(for host: String) async -> [AppleLogin] { await use { try await $0.logins(for: host) } ?? [] }

    func password(of login: AppleLogin, for host: String) async -> Secret? {
        guard let password = await use({ try await $0.password(of: login, for: host) }) ?? nil else { return nil }
        known.insert(trace(host, login.username, password))
        return Secret(password)
    }

    func code(for host: String) async -> AppleCode? { await use { try await $0.code(for: host) } ?? nil }

    /// Hands it over. Apple Passwords asks the person itself, so nobody else does.
    /// - Returns: False when it could not.
    func save(_ sent: SentPassword, for host: String) async -> Bool {
        let trace = trace(host, sent.username, sent.password.value)
        guard !known.contains(trace) else { return true }
        let isDone = await use { try await $0.save(sent.username, sent.password.value, for: host) } != nil
        if isDone { known.insert(trace) }
        return isDone
    }

    private func use<Value: Sendable>(_ body: (AppleHelper) async throws -> Value) async -> Value? {
        guard state == .ready else { return nil }
        do { return try await body(helper) } catch {
            // It may have ended, or wants new digits.
            if await !helper.isPaired { state = .locked }
            return nil
        }
    }

    private func trace(_ host: String, _ name: String, _ password: String) -> Data {
        let text = [host, name, password].map { "\($0.utf8.count):\($0)" }.joined()
        return Data(HMAC<SHA256>.authenticationCode(for: Data(text.utf8), using: traceKey))
    }
}

extension LaunchOptions {
    /// The one of macOS, or in a check the pretend one. Tests and measurements never start the real one.
    static var appleHelper: AppleHelper {
        guard AppFolders.usesScratch || AppFolders.isTestBuild || dataFolder != nil else {
            return AppleHelper(program: AppleHelper.ofMacOS)
        }
        let program = value(after: "--apple-helper").map { URL(filePath: $0) }
        return AppleHelper(program: program, arguments: [value(after: "--apple-state")].compactMap { $0 })
    }
}
