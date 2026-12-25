import AppKit
import SelancarAI
import SelancarCore

/// An AI app that Selancar can add itself to, and how: with the app's own command, or with one entry in its settings.
nonisolated struct KnownApp: Identifiable, Sendable {
    enum Way: Sendable {
        /// The app's own command. Taking it out is one as well, or an entry less in the file.
        case command(add: @Sendable (_ program: String, _ pass: String) -> [String], remove: [String]?)
        /// An entry in a JSON file, below these objects.
        case json([String])
        case toml(table: String)
    }

    let id: String
    let name: String
    let provider: AIProvider?
    let bundle: String?
    /// From the home folder. The first that is there, or the first.
    let files: [String]
    let way: Way
    /// Where an entry stands that a command made.
    var path: [[String]] = [["mcpServers"]]

    static let key = "selancar"

    static let all: [KnownApp] = [
        KnownApp(
            id: "claude-code", name: "Claude Code", provider: .claude, bundle: nil, files: [".claude.json"],
            way: .command(
                add: { ["mcp", "add", "--scope", "user", key, "--", $0, $1] },
                remove: ["mcp", "remove", "--scope", "user", key])),
        KnownApp(
            id: "codex", name: "Codex", provider: .codex, bundle: nil, files: [".codex/config.toml"],
            way: .toml(table: "mcp_servers.\(key)")),
        KnownApp(
            id: "opencode", name: "OpenCode", provider: .openCode, bundle: nil,
            files: [".config/opencode/opencode.json", ".config/opencode/opencode.jsonc"],
            way: .command(add: { ["mcp", "add", key, "--global", "--", $0, $1] }, remove: nil),
            path: [["mcp", "servers"], ["mcp"]]),
        KnownApp(
            id: "claude-desktop", name: "Claude", provider: nil, bundle: "com.anthropic.claudefordesktop",
            files: ["Library/Application Support/Claude/claude_desktop_config.json"], way: .json(["mcpServers"])),
        KnownApp(
            id: "cursor", name: "Cursor", provider: nil, bundle: "com.todesktop.230313mzl4w4u92", files: [".cursor/mcp.json"],
            way: .json(["mcpServers"])),
    ]

    static func of(_ id: String?) -> KnownApp? { all.first { $0.id == id } }
}

/// What will change in another app, shown before it happens.
nonisolated struct AppChange: Sendable {
    let app: KnownApp
    /// The app's own program, for a command.
    let program: String?
    let file: URL
    /// The command as a person would type it, or the lines that are added.
    let words: String
    let isCommand: Bool
}

nonisolated enum AppSettingsProblem: Error {
    case notUnderstood, isThereAlready, couldNotWrite, commandFailed(String), couldNotKeepCopy

    var words: String {
        switch self {
        case .notUnderstood: say("Selancar cannot read this settings file, so it left it as it is.")
        case .isThereAlready: say("There is an entry with the name selancar already. Remove it there first.")
        case .couldNotWrite: say("The settings file could not be changed.")
        case .couldNotKeepCopy: say("A copy of the settings file could not be kept, so nothing was changed.")
        case .commandFailed(let said): said.isEmpty ? say("The app did not take it.") : say("The app did not take it: \(said)")
        }
    }
}

/// Adds Selancar to the settings of other apps and takes it out again.
nonisolated struct AppConnector: Sendable {
    /// The person's own folder, or another one in a test.
    var home: URL
    /// Where copies of the files are kept.
    var copies: URL
    /// The small program that the other app starts.
    var helper: String

    func file(of app: KnownApp) -> URL {
        let all = app.files.map { home.appending(path: $0) }
        return all.first { FileManager.default.fileExists(atPath: $0.path) } ?? all[0]
    }

    func change(for app: KnownApp, program: String?, pass: String) -> AppChange? {
        let file = file(of: app)
        switch app.way {
        case .command(let add, _):
            guard let program else { return nil }
            let name = URL(filePath: program).lastPathComponent
            let words = ([name] + add(helper, pass).map(Self.shell)).joined(separator: " ")
            return AppChange(app: app, program: program, file: file, words: words, isCommand: true)
        case .json(let path):
            let words =
                "\(JSONSettings.quoted(path.last ?? "")): {\n  \(JSONSettings.quoted(KnownApp.key)): \(Self.entry(helper, pass))\n}"
            return AppChange(app: app, program: nil, file: file, words: words, isCommand: false)
        case .toml(let table):
            let words = (["[\(table)]"] + Self.table(helper, pass)).joined(separator: "\n")
            return AppChange(app: app, program: nil, file: file, words: words, isCommand: false)
        }
    }

    static func shell(_ word: String) -> String {
        word.allSatisfy { $0.isLetter || $0.isNumber || "-_./=".contains($0) }
            ? word : "'\(word.replacing("'", with: "'\\''"))'"
    }

    static func entry(_ helper: String, _ pass: String) -> String {
        "{\"command\": \(JSONSettings.quoted(helper)), \"args\": [\(JSONSettings.quoted(pass))]}"
    }

    /// A card may wait for the person longer than the minute that Codex gives a tool.
    private static func table(_ helper: String, _ pass: String) -> [String] {
        ["command = \(TOMLSettings.quoted(helper))", "args = [\(TOMLSettings.quoted(pass))]", "tool_timeout_sec = 3600"]
    }

    /// For every app that has no button here.
    func words(pass: String) -> String {
        "{\n  \"mcpServers\": {\n    \"\(KnownApp.key)\": \(Self.entry(helper, pass))\n  }\n}"
    }

    @concurrent func add(_ change: AppChange, pass: String) async throws(AppSettingsProblem) {
        let old = try read(change.file)
        if old.contains(helper) || holds(change.app, in: old) { throw .isThereAlready }
        try keepCopy(of: change.file, for: change.app)
        switch change.app.way {
        case .command(let add, _):
            try await run(change.program ?? "", add(helper, pass))
            guard try read(self.file(of: change.app)).replacing("\\/", with: "/").contains(pass) else { throw .commandFailed("") }
        case .json(let path):
            guard let new = JSONSettings.adding(KnownApp.key, Self.entry(helper, pass), under: path, to: old) else {
                throw .notUnderstood
            }
            try write(new, to: change.file)
        case .toml(let table):
            guard let new = TOMLSettings.adding(table, Self.table(helper, pass), to: old) else { throw .notUnderstood }
            try write(new, to: change.file)
        }
    }

    /// Only the entry of this pass. One that the person changed by hand or removed is not ours any more.
    /// - Returns: False when it is still there.
    @concurrent func remove(_ app: KnownApp, program: String?, pass: String) async -> Bool {
        let file = file(of: app)
        guard let old = try? read(file) else { return false }
        guard old.replacing("\\/", with: "/").contains(pass) else { return true }
        guard (try? keepCopy(of: file, for: app)) != nil else { return false }
        if case .command(_, let remove?) = app.way, let program { try? await run(program, remove) }
        guard let now = try? read(file) else { return false }
        guard now.replacing("\\/", with: "/").contains(pass) else { return true }
        let paths: [[String]]
        switch app.way {
        case .toml(let table):
            guard let new = TOMLSettings.removing(table, with: pass, from: now) else { return false }
            return (try? write(new, to: file)) != nil
        case .json(let path): paths = [path]
        case .command: paths = app.path
        }
        for path in paths {
            if let new = JSONSettings.removing(KnownApp.key, with: pass, under: path, from: now) {
                return (try? write(new, to: file)) != nil
            }
        }
        return false
    }

    private func holds(_ app: KnownApp, in text: String) -> Bool {
        switch app.way {
        case .toml(let table): TOMLSettings.holds(table, in: text)
        case .json(let path): JSONSettings.holds(KnownApp.key, under: path, in: text)
        case .command: app.path.contains { JSONSettings.holds(KnownApp.key, under: $0, in: text) }
        }
    }

    private func read(_ file: URL) throws(AppSettingsProblem) -> String {
        guard FileManager.default.fileExists(atPath: file.path) else { return "" }
        guard let data = try? Data(contentsOf: file), let text = String(data: data, encoding: .utf8) else { throw .notUnderstood }
        return text
    }

    /// Whole or not at all, with the rights it had. A link stays a link.
    private func write(_ text: String, to file: URL) throws(AppSettingsProblem) {
        let files = FileManager.default, file = file.resolvingSymlinksInPath()
        do {
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let rights = (try? files.attributesOfItem(atPath: file.path))?[.posixPermissions]
            try Data(text.utf8).write(to: file, options: .atomic)
            try files.setAttributes([.posixPermissions: rights ?? 0o600], ofItemAtPath: file.path)
        } catch { throw .couldNotWrite }
    }

    /// The last five of each app. They may hold keys of the person, so nobody else reads them.
    private func keepCopy(of file: URL, for app: KnownApp) throws(AppSettingsProblem) {
        let files = FileManager.default
        guard files.fileExists(atPath: file.path) else { return }
        do {
            try files.createDirectory(at: copies, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let name = "\(app.id)-\(Int(Date.now.timeIntervalSince1970 * 1000)).\(file.pathExtension)"
            let copy = copies.appending(path: name)
            try Data(contentsOf: file).write(to: copy, options: .withoutOverwriting)
            try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copy.path)
            let all = try files.contentsOfDirectory(atPath: copies.path).filter { $0.hasPrefix(app.id + "-") }.sorted()
            for old in all.dropLast(5) { try? files.removeItem(at: copies.appending(path: old)) }
        } catch { throw .couldNotKeepCopy }
    }

    /// The app's own command, without the keyboard, and not for longer than it can need.
    private func run(_ program: String, _ words: [String]) async throws(AppSettingsProblem) {
        let process = Process(), output = Pipe()
        process.executableURL = URL(filePath: program)
        process.arguments = words
        var environment = ProcessInfo.processInfo.environment
        // They would lead the app to other settings than those the person was shown.
        for name in ["CLAUDE_CONFIG_DIR", "CODEX_HOME", "XDG_CONFIG_HOME", "OPENCODE_CONFIG", "OPENCODE_CONFIG_DIR"] {
            environment[name] = nil
        }
        environment["HOME"] = home.path(percentEncoded: false)
        // Some of them are scripts, and look for their Node beside them.
        let folder = URL(filePath: program).deletingLastPathComponent().path(percentEncoded: false)
        environment["PATH"] = [folder, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"].joined(separator: ":")
        process.environment = environment
        process.currentDirectoryURL = home
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = output
        do { try process.run() } catch { throw .commandFailed("") }
        let limit = Task {
            try await Task.sleep(for: .seconds(30))
            process.terminate()
        }
        let said = (try? output.fileHandleForReading.readToEnd()).flatMap { $0 }
        process.waitUntilExit()
        limit.cancel()
        guard process.terminationStatus == 0 else {
            let line = String(decoding: said ?? Data(), as: UTF8.self).split(separator: "\n").last.map(String.init) ?? ""
            throw .commandFailed(String(line.prefix(200)))
        }
    }
}
