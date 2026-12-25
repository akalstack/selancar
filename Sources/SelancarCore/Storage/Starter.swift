import Foundation

/// Who started the app, and so whether it may open what the person has: tabs, chats, passwords.
///
/// A script, a test or an AI at work must never get there by leaving a word out. So the person's data needs a sign that a
/// person did it, and everything else gets an empty folder.
public struct Starter: Equatable, Sendable {
    /// Said by scripts/dev.sh, which people type into a terminal.
    public static let word = "--my-data"

    /// macOS itself, as for a double click, the Dock or a link. Otherwise another program ran the file in the app.
    let isMacOS: Bool
    let environment: Set<String>
    let hasTerminal: Bool
    let saysMyData: Bool
    /// In the folder for apps, and not where it was built.
    let isInstalled: Bool

    public init(isMacOS: Bool, environment: Set<String>, hasTerminal: Bool, saysMyData: Bool, isInstalled: Bool) {
        self.isMacOS = isMacOS
        self.environment = environment
        self.hasTerminal = hasTerminal
        self.saysMyData = saysMyData
        self.isInstalled = isInstalled
    }

    /// What stays of the arguments in a build that people use. Every program of the person can start the app and give it some, and
    /// with those for trying it, it would open pages, run scripts in them and tell what they say, all with the sign-ins of the
    /// person. Chromium has more of that kind.
    public static func harmless(_ arguments: [String]) -> [String] {
        let known: Set = [word, "--scratch", "--background", "--webkit"]
        return arguments.prefix(1)
            + arguments.dropFirst().filter {
                known.contains($0) || $0.hasPrefix("https://") || $0.hasPrefix("http://")
            }
    }

    /// What such a build keeps of the environment: where the person's things are, as macOS says it and not whoever starts the app,
    /// and the languages.
    public static func environment(
        _ given: [String: String], home: String?, name: String?, shell: String?, temporary: String?
    ) -> [String: String] {
        var kept = given.filter { ["LANG", "LC_ALL", "LC_CTYPE", "__CF_USER_TEXT_ENCODING"].contains($0.key) }
        kept["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        for (key, value) in ["HOME": home, "USER": name, "LOGNAME": name, "SHELL": shell, "TMPDIR": temporary] {
            kept[key] = value
        }
        return kept
    }

    /// The names of what makes macOS take another folder for the app or for the person's home.
    public static func isLedAstray(by given: [String: String]) -> [String] {
        ["CFProcessPath", "CFFIXED_USER_HOME"].filter { given[$0] != nil }
    }

    public var isAPerson: Bool {
        // `open` in a shell hands on what the shell had around it. An installed app may be opened by a link in a terminal.
        if isMacOS { return isInstalled || !environment.contains("SHLVL") }
        return saysMyData && hasTerminal && environment.isDisjoint(with: Self.marks)
    }

    /// What an AI that writes code, or a service that builds, has around it.
    private static let marks: Set = [
        "AI_AGENT", "AGENT", "CI", "CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT", "CODEX_SANDBOX", "CODEX_THREAD_ID", "CURSOR_AGENT",
        "GEMINI_CLI", "OPENCODE",
    ]
}
