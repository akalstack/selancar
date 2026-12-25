import Foundation
import Testing

@testable import SelancarCore

/// The settings files of other apps: one entry goes in and comes out, and nothing else changes.
@Suite struct SettingsTextTests {
    private let entry = #"{"command": "/S/selancar-mcp", "args": ["/F/ab.json"]}"#

    private func roundTrip(_ text: String, _ path: [String]) throws -> String {
        let new = try #require(JSONSettings.adding("selancar", entry, under: path, to: text))
        #expect(JSONSettings.holds("selancar", under: path, in: new))
        return try #require(JSONSettings.removing("selancar", with: "/F/ab.json", under: path, from: new))
    }

    @Test(arguments: [
        "{\n  \"mcpServers\": {\n    \"other\": {\"command\": \"x\"}\n  },\n  \"theme\": \"dark\"\n}\n",
        "{\n\t// mine\n\t\"mcpServers\": {\n\t\t\"other\": {\"a\": [1, true, null, \"}\"]}, /* last */\n\t},\n}",
        #"{"mcpServers":{"other":{"command":"x"}}}"#,
    ])
    func `an entry goes in and out and the rest stays letter for letter`(_ text: String) throws {
        #expect(try roundTrip(text, ["mcpServers"]) == text)
    }

    @Test func `missing objects are made`() throws {
        for text in ["", "{}", "{\n  \"theme\": \"dark\"\n}\n"] {
            let new = try #require(JSONSettings.adding("selancar", entry, under: ["mcp", "servers"], to: text))
            let read = try #require(try JSONSerialization.jsonObject(with: Data(new.utf8)) as? [String: Any])
            let mcp = try #require(read["mcp"] as? [String: Any]), servers = try #require(mcp["servers"] as? [String: Any])
            let ours = try #require(servers["selancar"] as? [String: Any])
            #expect(ours["command"] as? String == "/S/selancar-mcp")
            #expect(read["theme"] as? String == (text.contains("theme") ? "dark" : nil))
        }
    }

    @Test func `the last entry takes its comma along`() throws {
        let text = #"{"mcpServers": {"a": 1, "selancar": {"args": ["\/F\/ab.json"]}}}"#
        let rest = try #require(JSONSettings.removing("selancar", with: "/F/ab.json", under: ["mcpServers"], from: text))
        #expect(rest == #"{"mcpServers": {"a": 1}}"#)
    }

    @Test(arguments: ["[1]", "{", #"{"a" 1}"#, #"{"a": 1 "b": 2}"#, #"{"mcpServers": 7}"#, "{} x", "{/* open"])
    func `a file that is not understood is left alone`(_ text: String) {
        #expect(JSONSettings.adding("selancar", entry, under: ["mcpServers"], to: text) == nil)
    }

    @Test func `an entry of somebody else with the same name stays`() {
        let theirs = #"{"mcpServers": {"selancar": {"command": "mine"}}}"#
        #expect(JSONSettings.adding("selancar", entry, under: ["mcpServers"], to: theirs) == nil)
        #expect(JSONSettings.removing("selancar", with: "/F/ab.json", under: ["mcpServers"], from: theirs) == nil)
    }

    @Test func `a table goes to the end of a TOML file and out again`() throws {
        let lines = ["command = '/S/selancar-mcp'", "args = ['/F/ab.json']"]
        for text in ["", "model = \"x\"\n", "model = \"x\"\n\n[tools]\nweb = true\n"] {
            let new = try #require(TOMLSettings.adding("mcp_servers.selancar", lines, to: text))
            #expect(new.hasPrefix(text) && TOMLSettings.holds("mcp_servers.selancar", in: new))
            #expect(TOMLSettings.adding("mcp_servers.selancar", lines, to: new) == nil)
            #expect(TOMLSettings.removing("mcp_servers.selancar", with: "/F/ab.json", from: new) == text)
            // Codex may write below it later.
            let later = new + "\n[projects.\"/a\"]\ntrust = 1\n"
            let rest = try #require(TOMLSettings.removing("mcp_servers.selancar", with: "/F/ab.json", from: later))
            #expect(rest.contains("[projects.\"/a\"]\ntrust = 1") && !rest.contains("selancar"))
        }
        #expect(TOMLSettings.adding("mcp_servers.selancar", lines, to: "a = \"\"\"\nopen") == nil)
        #expect(TOMLSettings.holds("mcp_servers.selancar", in: "[ mcp_servers.\"selancar\" ] # mine"))
    }
}
