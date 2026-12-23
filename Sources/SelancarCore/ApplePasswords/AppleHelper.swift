import Foundation

/// Talks to the helper program that macOS has for browsers and Apple Passwords. macOS ends it at once when it does not
/// know the browser that started it, and Selancar never works around that: it then says that it is not available.
///
/// What was agreed on is only kept here, in memory. Nothing in here writes to a log, and errors carry no contents.
public actor AppleHelper {
    public enum Problem: Error, Equatable {
        /// macOS does not let Selancar use it, or there is none.
        case notAvailable
        /// The person has to type the six digits first.
        case needsCode
        case wrongCode
        case failed
    }

    /// Where macOS has it. Not taken from the file that tells Chrome, because other programs can change that one.
    public static let ofMacOS = URL(
        filePath: "/System/Cryptexes/App/System/Library/CoreServices/PasswordManagerBrowserExtensionHelper.app/Contents/MacOS/"
            + "PasswordManagerBrowserExtensionHelper")

    private let program: URL?
    private let arguments: [String]
    private let patience: Duration

    /// Ends with whoever holds it.
    private final class Running {
        let process: Process
        let input: FileHandle
        init(_ process: Process, _ input: FileHandle) { (self.process, self.input) = (process, input) }
        deinit { process.terminate() }
    }
    private struct Connection {
        let id: Int
        let program: Running
        var frames = AppleFrames()
    }
    private var connection: Connection?
    private var count = 0

    private struct Question {
        let id: Int
        let message: Data
        let answer: CheckedContinuation<AppleReply, any Error>
    }
    private var question: Question?
    private var line: [CheckedContinuation<Void, Never>] = []
    private var isBusy = false

    private var pairing: ApplePairing?
    private var hello: AppleReply?
    private var session: AppleSession?

    /// - Parameters:
    ///   - program: Nil when it must not be started, as in tests.
    ///   - patience: How long an answer may take that needs no person.
    public init(program: URL?, arguments: [String] = [], patience: Duration = .seconds(8)) {
        (self.program, self.arguments, self.patience) = (program, arguments, patience)
    }

    /// Starts it when it does not run, and asks what it can do.
    public func check() async throws(Problem) {
        guard connection == nil else { return }
        _ = try await connect()
    }

    public var isPaired: Bool { session != nil && connection != nil }

    /// macOS shows six digits in a window of its own.
    public func showCode() async throws(Problem) {
        let usesBase64 = try await connect()
        session = nil
        let new = await Self.makePairing(usesBase64)
        let reply = try await ask(AppleMessages.hello(new, browser: "Selancar"))
        (pairing, hello) = (new, reply)
    }

    public func pair(code: String) async throws(Problem) {
        guard let pairing, let hello else { throw .needsCode }
        // One try for every code, as the helper wants it.
        (self.pairing, self.hello) = (nil, nil)
        do {
            let agreement = try await Self.agree(hello, pairing, code)
            session = try await ask(AppleMessages.proof(agreement)).session(agreement)
        } catch { throw plain(error) }
    }

    public func forgetPairing() { (pairing, hello) = (nil, nil) }

    /// Only the ones that were saved for exactly this site.
    public func logins(for host: String) async throws(Problem) -> [AppleLogin] {
        try await use { session in
            try await self.ask(AppleMessages.names(for: host, session)).logins(session).filter { $0.belongs(to: host) }
        }
    }

    /// macOS may ask the person who they are. Nil when they say no.
    public func password(of login: AppleLogin, for host: String) async throws(Problem) -> String? {
        guard login.belongs(to: host) else { return nil }
        return try await use { session in
            let message = try AppleMessages.password(of: login, for: host, session)
            return try await self.ask(message, for: .seconds(120)).password(of: login, session)
        }
    }

    /// Apple Passwords asks the person in a window of its own.
    public func save(_ username: String, _ password: String, for host: String) async throws(Problem) {
        try await use { session in
            _ = try await self.ask(AppleMessages.save(username, password, for: host, session), for: .seconds(120))
        }
    }

    /// The one-time code for a site, or nil when it has none.
    public func code(for host: String) async throws(Problem) -> AppleCode? {
        try await use { session in
            try await self.ask(AppleMessages.code(for: "https://\(host)", session), for: .seconds(120)).codes(session).first {
                $0.code != nil && AppleLogin(username: $0.username, sites: [$0.site]).belongs(to: host)
            }
        }
    }

    // MARK: -

    /// The numbers take a moment, and the interface goes on meanwhile.
    @concurrent private static func makePairing(_ usesBase64: Bool) async -> ApplePairing { ApplePairing(usesBase64: usesBase64) }
    @concurrent private static func agree(
        _ hello: AppleReply, _ pairing: ApplePairing, _ code: String
    ) async throws -> ApplePairing.Agreement { try hello.agree(pairing, code: code) }

    private func use<Value: Sendable>(_ body: (AppleSession) async throws -> Value) async throws(Problem) -> Value {
        guard let session, connection != nil else { throw .needsCode }
        do { return try await body(session) } catch { throw plain(error) }
    }

    private func plain(_ error: any Error) -> Problem {
        switch error {
        case let error as Problem: return error
        case AppleMessages.Problem.wrongCode: return .wrongCode
        case AppleMessages.Problem.sessionEnded:
            session = nil
            return .needsCode
        default: return .failed
        }
    }

    /// - Returns: How it writes its texts.
    private func connect() async throws(Problem) -> Bool {
        if connection == nil { try start() }
        do {
            guard let usesBase64 = try await ask(AppleMessages.capabilities).usesBase64 else { throw Problem.notAvailable }
            return usesBase64
        } catch {
            close()
            throw .notAvailable
        }
    }

    private func start() throws(Problem) {
        guard let program else { throw .notAvailable }
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = program
        process.arguments = arguments
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // Writing to a program that has ended must not end this one.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let (pieces, add) = AsyncStream.makeStream(of: Data.self)
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard data.isEmpty else { return _ = add.yield(data) }
            handle.readabilityHandler = nil
            add.finish()
        }
        do { try process.run() } catch {
            output.fileHandleForReading.readabilityHandler = nil
            throw .notAvailable
        }
        count += 1
        let id = count
        connection = Connection(id: id, program: Running(process, input.fileHandleForWriting))
        Task { [weak self] in
            for await piece in pieces { await self?.take(piece, from: id) }
            await self?.ended(id)
        }
    }

    private func take(_ piece: Data, from id: Int) {
        guard connection?.id == id else { return }
        guard let messages = connection?.frames.add(piece) else { return close() }
        for reply in messages.compactMap(AppleReply.init) {
            if reply.endsSession {
                session = nil
                finish(.failure(Problem.needsCode))
            } else if let question, reply.answers(question.message) {
                finish(.success(reply))
            }
        }
    }

    private func ended(_ id: Int) { if connection?.id == id { close() } }

    private func close() {
        connection = nil
        (session, pairing, hello) = (nil, nil, nil)
        finish(.failure(Problem.failed))
    }

    private func finish(_ result: Result<AppleReply, any Error>) {
        let asked = question
        question = nil
        asked?.answer.resume(with: result)
    }

    /// One question after the other: the answers have no number.
    private func ask(_ message: Data, for time: Duration? = nil) async throws(Problem) -> AppleReply {
        if isBusy { await withCheckedContinuation { line.append($0) } }
        isBusy = true
        defer {
            if line.isEmpty { isBusy = false } else { line.removeFirst().resume() }
        }
        guard let connection else { throw .failed }
        count += 1
        let id = count
        let clock = Task {
            try await Task.sleep(for: time ?? patience)
            if question?.id == id { finish(.failure(Problem.failed)) }
        }
        defer { clock.cancel() }
        do {
            return try await withCheckedThrowingContinuation { answer in
                question = Question(id: id, message: message, answer: answer)
                do { try connection.program.input.write(contentsOf: AppleMessages.frame(message)) } catch {
                    finish(.failure(Problem.failed))
                }
            }
        } catch { throw error as? Problem ?? .failed }
    }
}
