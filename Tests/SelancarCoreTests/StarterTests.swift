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
}
