import Foundation
import SelancarCore
import Testing
import SelancarAI

@testable import Selancar

/// Connecting other AI apps: what changes in their settings, and that it can be taken out again.
struct OtherAppsTests {
    /// A made-up home with a made-up "claude" that writes its settings as the real one does.
    private final class Place {
        let folder = FileManager.default.temporaryDirectory.appending(path: "other-apps-\(UUID().uuidString)")
        var connector: AppConnector {
            AppConnector(
                home: folder.appending(path: "home"), copies: folder.appending(path: "before"),
                helper: "/Applications/Selancar.app/Contents/Helpers/selancar-mcp")
        }
        let pass = "/Users/ann/made up/1.json"

        init(_ files: [String: String] = [:]) throws {
            for (name, text) in files {
                let file = folder.appending(path: "home/\(name)")
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(text.utf8).write(to: file)
            }
        }
        deinit { try? FileManager.default.removeItem(at: folder) }

        func text(_ name: String) throws -> String {
            try String(contentsOf: folder.appending(path: "home/\(name)"), encoding: .utf8)
        }
        func program(_ script: String) throws -> String {
            let file = folder.appending(path: "home/bin/claude")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("#!/bin/sh\n\(script)\n".utf8).write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
            return file.path(percentEncoded: false)
        }
    }

    private func app(_ id: String) throws -> KnownApp { try #require(KnownApp.of(id)) }

    @Test(arguments: [
        ("codex", ".codex/config.toml", "# mine\nmodel = \"x\"\n\n[mcp_servers.other]\ncommand = \"y\"\n"),
        ("cursor", ".cursor/mcp.json", "{\n  // mine\n  \"mcpServers\": {\n    \"other\": {\"command\": \"y\"}\n  }\n}\n"),
    ])
    func `what is added can be taken out, and the rest stays as it was`(id: String, file: String, before: String) async throws {
        let place = try Place([file: before]), app = try app(id), connector = place.connector
        let change = try #require(connector.change(for: app, program: nil, pass: place.pass))
        try await connector.add(change, pass: place.pass)
        let after = try place.text(file)
        #expect(after.contains(place.pass) && after.contains("other") && after.contains("mine"))
        #expect(await connector.remove(app, program: nil, pass: place.pass))
        #expect(try place.text(file) == before)
    }

    @Test func `a copy of the settings is kept that nobody else can read`() async throws {
        let place = try Place([".codex/config.toml": "key = \"made up\"\n"]), connector = place.connector
        let change = try #require(connector.change(for: try app("codex"), program: nil, pass: place.pass))
        try await connector.add(change, pass: place.pass)
        let copy = try #require(
            try FileManager.default.contentsOfDirectory(at: connector.copies, includingPropertiesForKeys: nil).first)
        #expect(try String(contentsOf: copy, encoding: .utf8) == "key = \"made up\"\n")
        #expect(try FileManager.default.attributesOfItem(atPath: copy.path)[.posixPermissions] as? Int == 0o600)
    }

    @Test func `settings that nobody understands are left alone`() async throws {
        let place = try Place([".cursor/mcp.json": "{ broken"]), connector = place.connector
        let change = try #require(connector.change(for: try app("cursor"), program: nil, pass: place.pass))
        await #expect(throws: AppSettingsProblem.self) { try await connector.add(change, pass: place.pass) }
        #expect(try place.text(".cursor/mcp.json") == "{ broken")
    }

    @Test func `an app with a command of its own is asked to do it`() async throws {
        let place = try Place(), connector = place.connector
        let program = try place.program(
            #"if [ "$2" = add ]; then printf '{"mcpServers":{"selancar":{"command":"%s","args":["%s"]}}}' "$7" "$8" > "$HOME/.claude.json"; else echo '{}' > "$HOME/.claude.json"; fi"#
        )
        let app = try app("claude-code")
        let change = try #require(connector.change(for: app, program: program, pass: place.pass))
        #expect(change.isCommand && change.words.hasPrefix("claude mcp add --scope user selancar -- /Applications/"))
        try await connector.add(change, pass: place.pass)
        #expect(try place.text(".claude.json").contains(place.pass))
        #expect(await connector.remove(app, program: program, pass: place.pass))
        #expect(try !place.text(".claude.json").contains("selancar"))
    }

    @Test func `the person hears why a command did not work`() async throws {
        let place = try Place(), program = try place.program("echo 'too old for this' >&2; exit 1")
        let change = try #require(place.connector.change(for: try app("claude-code"), program: program, pass: place.pass))
        do {
            try await place.connector.add(change, pass: place.pass)
            Issue.record("it should fail")
        } catch { #expect(error.words.contains("too old for this")) }
    }

    @Test func `an entry that somebody else made is never changed`() async throws {
        let mine = "{\"mcpServers\": {\"selancar\": {\"command\": \"mine\"}}}"
        let place = try Place([".cursor/mcp.json": mine]), app = try app("cursor")
        let change = try #require(place.connector.change(for: app, program: nil, pass: place.pass))
        await #expect(throws: AppSettingsProblem.self) { try await place.connector.add(change, pass: place.pass) }
        #expect(await place.connector.remove(app, program: nil, pass: place.pass))
        #expect(try place.text(".cursor/mcp.json") == mine)
    }

    @Test func `a program that nobody signed, or that runs others, is said so`() {
        func program(_ maker: String?, runs: Bool = false) -> OutsideProgram {
            OutsideProgram(path: "/tmp/x", name: "x", maker: maker, team: maker, identifier: nil, runsOthers: runs)
        }
        #expect(program("Made Up Inc").isKnown && program("Made Up Inc").origin.contains("Made Up Inc"))
        #expect(!program(nil).isKnown && program(nil).origin.contains("/tmp/x"))
        #expect(!program("Made Up Inc", runs: true).isKnown)
    }
}
