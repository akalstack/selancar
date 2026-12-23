import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

private final class PretendExtensions: ExtensionEngine {
    var extensionEvent: (ExtensionEvent) -> Void = { _ in }
    var answers: [ExtensionQuestion.ID: [Bool]] = [:]
    var installed: [InstalledExtension] = []
    var buttons: [ExtensionButton] = []

    func reply(to question: ExtensionQuestion.ID, _ isAllowed: Bool) { answers[question, default: []].append(isAllowed) }
    func installedExtensions() async throws(PageControlError) -> [InstalledExtension] { installed }
    func setExtension(_ id: String, isOn: Bool) {}
    func setExtension(_ id: String, isPrivateAllowed: Bool) {}
    func setExtension(_ id: String, keys: String, for command: String) {}
    func removeExtension(_ id: String) { installed.removeAll { $0.id == id } }
    func pressKeys(_ event: NSEvent, in window: NSWindow) -> Bool { false }
    func closeSidePanel(in window: NSWindow) {}
    func setExtensionDelegate(_ delegate: any ExtensionEngineDelegate, in window: NSWindow) {}
    func extensionButtons(in window: NSWindow) -> [ExtensionButton] { buttons }
    func pressExtension(_ id: String, in window: NSWindow) {}
    func loadExtension(at folder: URL) async -> String? { nil }
    func closeExtensionPopup(in window: NSWindow) {}
}

extension AppTests {
    /// What the person is asked about extensions. The rest is in the engine check, part `panel`.
    @Suite struct ExtensionQuestionTests {
        private let engine = PretendExtensions()
        private let all: Extensions

        init() {
            Preferences.useScratch()
            _ = NSApplication.shared
            all = Extensions(engine: engine, file: nil)
        }

        private func question(_ id: UInt64) -> ExtensionQuestion {
            ExtensionQuestion(id: id, kind: .install, name: "Tides", permissions: [ExtensionPermission(text: "Read pages")])
        }

        @Test func `the card has room for a line that wraps, and never grows without end`() {
            func height(_ texts: [String]) -> CGFloat {
                let permissions = texts.map { ExtensionPermission(text: $0) }
                return ExtensionCard.height(ExtensionQuestion(id: 1, kind: .install, name: "Tides", permissions: permissions))
            }
            let short = height(["Read pages"])
            #expect(height(["Read and change your browsing history on all your signed-in devices"]) >= short + 14)
            #expect(height(Array(repeating: "Read pages", count: 40)) < 300)
        }

        @Test func `each question gets one answer, also when a button is pressed twice`() throws {
            engine.extensionEvent(.asks(question(1)))
            engine.extensionEvent(.asks(question(2)))
            let first = try #require(all.questions.first)
            all.answer(first, true)
            all.answer(first, false)
            #expect(engine.answers == [1: [true]] && all.questions.map(\.id) == [2])
        }

        @Test func `a question whose page is gone cannot be answered any more`() throws {
            engine.extensionEvent(.asks(question(1)))
            let asked = try #require(all.questions.first)
            engine.extensionEvent(.questionEnded(1))
            all.answer(asked, true)
            #expect(engine.answers.isEmpty && all.questions.isEmpty)
        }

        @Test func `more extensions than fit are all within reach`() {
            engine.buttons = (0..<9).map {
                ExtensionButton(id: "\($0)", name: "Number \($0)", tooltip: "", isEnabled: true, icon: nil)
            }
            let model = ExtensionsModel(engine: engine, all: all), window = NSWindow()
            window.isReleasedWhenClosed = false
            model.attach(to: window)
            all.set("0", isInToolbar: false)
            let row = model.row(places: model.places)
            #expect(row.shown.map(\.id) == ["1", "2", "3", "4", "5", "6"] && row.rest.map(\.id) == ["0", "7", "8"])
        }

        @Test func `AI can neither read nor change extensions in Settings`() throws {
            let motion = MotionSettings()
            let shell = ShellModel(store: BrowserStore(engine: BlankEngine(), motion: motion), motion: motion)
            let item = try #require(SettingsCatalog(shell: shell)["extensions"])
            #expect(item.isProtected && item.values.isEmpty && item.get() == "only the person")
        }
    }
}
