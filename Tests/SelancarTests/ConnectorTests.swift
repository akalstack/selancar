import AppKit
import SelancarAI
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

/// Connectors as a person meets them: added in the Gallery, chosen for one chat, asked about before anything changes.
extension AppTests {
    @Suite struct ConnectorTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        /// What really ran.
        private let log = URL.temporaryDirectory.appending(path: "connector-\(UUID().uuidString).log")

        init() {
            (shell, window) = testWindow(ai: .temporary(api: PretendAI.shared.api))
            shell.ai.set(.all)
        }

        private func add() async throws -> Connector {
            let connectors = try #require(shell.center?.connectors)
            let script = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Tools/demo/connector.py")
            let command = "python3 '\(script.standardized.path)' --log '\(log.path)'"
            let new = try #require(try await connectors.understand(command).first)
            let id = try await connectors.add(new)
            try await until("it is tested by itself") { connectors.work.isEmpty && connectors[id]?.tools.isEmpty == false }
            return try #require(connectors[id])
        }

        @Test func `a new connector is not used by any chat until it is chosen for one`() async throws {
            let connector = try await add()
            #expect(shell.connectorIDs.isEmpty && shell.connectorChoices.map(\.id) == [connector.id])
            try await PretendAI.shared.will(.say("Hello."), .say("Hello again."))
            shell.ask("Hi")
            try await until("answered") {
                shell.chat?.entries.contains { $0.content == .answer("Hello.") } == true && shell.chat?.isRunning == false
            }
            #expect(try await !PretendAI.shared.seen().contains("use_connector"), "the AI does not even hear of it")

            shell.toggle(shell.connectorChoices[0])
            #expect(shell.connectorIDs == [connector.id])
            shell.ask("And now?")
            try await until("answered") {
                shell.chat?.entries.contains { $0.content == .answer("Hello again.") } == true && shell.chat?.isRunning == false
            }
            #expect(try await PretendAI.shared.seen().contains("use_connector"))
            shell.store.openNewTab(from: .keyboard)
            #expect(shell.connectorIDs.isEmpty, "another chat begins without")
        }

        /// Choosing and asking used to race to the core, so now and then a question went with the choice before.
        @Test func `a question right after a choice goes with that choice`() async throws {
            let connector = try await add(), choice = try #require(shell.connectorChoices.first)
            for round in 1...12 {
                try await PretendAI.shared.will(.say("Answer \(round)."))
                if round > 1 { shell.toggle(choice) }
                shell.ask("Question \(round)")
                try await until("answer \(round)") {
                    shell.chat?.entries.contains { $0.content == .answer("Answer \(round).") } == true
                        && shell.chat?.isRunning == false
                }
                let isOn = shell.connectorIDs == [connector.id]
                #expect(isOn == round.isMultiple(of: 2))
                #expect(try await PretendAI.shared.seen().contains("use_connector") == isOn, "question \(round)")
            }
        }

        @Test func `connectors in the Gallery say what they are, and Settings leads there`() async throws {
            let connector = try await add(), connectors = try #require(shell.center?.connectors)
            let settings = await AccessibilityTree.checkWindow(
                "Settings with a connector",
                SettingsView(shell: shell, center: WindowCenter(), model: SettingsModel(.ai)).frame(width: 900, height: 2000)
                    .environment(shell.motion))
            #expect(settings.has("Button", "Open…"), "\(settings.description)")
            shell.openGallery(.connector(connector.id))
            let model = try #require(shell.galleryTab?.model)
            let page = await AccessibilityTree.checkWindow(
                "connector", GalleryView(shell: shell, model: model).frame(width: 900, height: 2000).environment(shell.motion))
            #expect(page.has("Button", "Use \(connector.name)") && page.has("Button", "Back"), "\(page.description)")
            await AccessibilityTree.checkWindow(
                "new connector", AddConnector(connectors: connectors) { _ in }.environment(shell.motion))
        }

        @Test func `one that is on for new chats is there when a chat begins, and can be left out`() async throws {
            let connector = try await add(), connectors = try #require(shell.center?.connectors)
            #expect(!connector.inNewChats && shell.connectorIDs.isEmpty)
            connectors.setInNewChats(connector.id, true)
            try await until("it is on") { connectors[connector.id]?.inNewChats == true }
            shell.store.openNewTab(from: .keyboard)
            #expect(shell.connectorIDs == [connector.id])
            shell.toggle(shell.connectorChoices[0])
            #expect(shell.connectorIDs.isEmpty, "left out of this one")
            shell.store.openNewTab(from: .keyboard)
            #expect(shell.connectorIDs == [connector.id])
        }

        @Test func `another connector called GitHub gets a letter, and signing out keeps it`() async throws {
            let connector = try await add(), connectors = try #require(shell.center?.connectors)
            var named = connector
            named.name = "GitHub"
            #expect(connectors.mark(of: named) == .letter("GitHub"))
            named.place = .web(address: "https://github.evil.example/mcp", hasKey: false)
            #expect(connectors.mark(of: named) == .letter("GitHub"))
            connectors.signOut(connector.id)
            try await until("signed out") {
                connectors.needSignIn.contains(connector.id) && connectors[connector.id]?.lookedAt == nil
            }
        }

        @Test func `what changes something waits for the person`() async throws {
            let connector = try await add()
            shell.toggle(shell.connectorChoices[0])
            let task: [String: Any] = ["connector": connector.name, "tool": "add_task", "arguments": ["title": "Wax"]]
            try await PretendAI.shared.will(.call("use_connector", task), .say("Added."))
            shell.ask("Add a task")
            try await until("it asks") { shell.chat?.needsAnswer == true }
            shell.chats?.answer("Don’t allow", for: try #require(shell.chat).id)
            try await until("answered") { shell.chat?.isRunning == false }
            #expect(!FileManager.default.fileExists(atPath: log.path), "the connector never ran it")
        }

        @Test func `turning connectors off takes them out of every place`() async throws {
            _ = try await add()
            shell.toggle(shell.connectorChoices[0])
            #expect(shell.chosenConnectors.count == 1)
            shell.ai.set(.connectors, false)
            #expect(shell.chosenConnectors.isEmpty)
            shell.togglePicker(.add)
            #expect(shell.picker.isOpen && !shell.picker.additions.contains(.connectors))
        }
    }
}
