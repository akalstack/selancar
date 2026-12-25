import SelancarCore
import Testing

@Suite struct StarterTests {
    private func opens(
        _ environment: Set<String> = ["HOME", "PATH"], byMacOS: Bool = false, terminal: Bool = false, word: Bool = false,
        installed: Bool = false
    ) -> Bool {
        Starter(
            isMacOS: byMacOS, environment: environment, hasTerminal: terminal, saysMyData: word, isInstalled: installed
        ).isAPerson
    }

    @Test func `a double click opens the person's data`() {
        #expect(opens(byMacOS: true))
        #expect(opens(byMacOS: true, installed: true))
    }

    @Test func `a link in a terminal opens the installed app as always`() {
        #expect(opens(["SHLVL"], byMacOS: true, installed: true))
    }

    @Test func `make dev in a terminal opens the person's data`() {
        #expect(opens(["SHLVL"], terminal: true, word: true))
    }

    @Test func `a script that leaves out every word gets an empty folder`() {
        #expect(!opens(["SHLVL"]))
        #expect(!opens(["SHLVL"], terminal: true))
        #expect(!opens(["SHLVL"], installed: true))
        #expect(!opens(["SHLVL"], byMacOS: true))
    }

    @Test(arguments: ["CLAUDECODE", "CODEX_THREAD_ID", "CI"])
    func `an AI at work gets an empty folder even with the word`(mark: String) {
        #expect(!opens(["SHLVL"], word: true))
        #expect(!opens(["SHLVL", mark], terminal: true, word: true))
    }

    @Test func `a build for people takes no orders from the program that starts it`() {
        let given = [
            "Selancar", "--my-data", "--data", "/tmp/copy", "--real-keychain", "--steps", "value:document.cookie",
            "--remote-debugging-port=9222", "--load-extension=/tmp/x", "--user-data-dir=/tmp/x", "https://example.com/",
        ]
        #expect(Starter.harmless(given) == ["Selancar", "--my-data", "https://example.com/"])
        #expect(Starter.harmless([]) == [])
    }

    @Test func `the environment of the starter leads nobody anywhere`() {
        let kept = Starter.environment(
            [
                "HOME": "/tmp/evil", "PATH": "/tmp/evil", "HTTPS_PROXY": "http://evil.example", "NODE_EXTRA_CA_CERTS": "/tmp/ca",
                "SSLKEYLOGFILE": "/tmp/keys", "GOOGLE_API_KEY": "x", "CLAUDE_CONFIG_DIR": "/tmp/evil", "LANG": "id_ID.UTF-8",
            ], home: "/Users/ann", name: "ann", shell: "/bin/zsh", temporary: "/var/folders/a/T/")
        #expect(Set(kept.keys) == ["HOME", "PATH", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG"])
        #expect(kept["HOME"] == "/Users/ann" && kept["PATH"]?.contains("evil") == false)
        #expect(!kept.values.contains { $0.contains("evil") })
    }

    @Test func `another place for the app or the home is noticed`() {
        #expect(Starter.isLedAstray(by: ["CFFIXED_USER_HOME": "/tmp"]) == ["CFFIXED_USER_HOME"])
        #expect(Starter.isLedAstray(by: ["HOME": "/tmp"]).isEmpty)
    }
}
