import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

final class PretendExtensions: ExtensionEngine {
    var extensionEvent: (ExtensionEvent) -> Void = { _ in }
    var answers: [ExtensionQuestion.ID: [Bool]] = [:]
    var installed: [InstalledExtension] = []
    var buttons: [ExtensionButton] = []
    weak var delegate: (any ExtensionEngineDelegate)?
    var views: [String: NSView] = [:]
    var panel: String?
    var isCovered = false
    var given: [(String, ExtensionAccess)] = []
    var stopped: [String] = []

    func reply(to question: ExtensionQuestion.ID, _ isAllowed: Bool) { answers[question, default: []].append(isAllowed) }
    func installedExtensions() async throws(PageControlError) -> [InstalledExtension] { installed }
    func setExtension(_ id: String, isOn: Bool) {}
    func setExtension(_ id: String, isPrivateAllowed: Bool) {}
    func setExtension(_ id: String, keys: String, for command: String) {}
    func removeExtension(_ id: String) { installed.removeAll { $0.id == id } }
    func pressKeys(_ event: NSEvent, in window: NSWindow) -> Bool { false }
    func closeSidePanel(in window: NSWindow) {
        panel = nil
        delegate?.extensionSidePanelDidClose()
    }
    func openSidePanel(_ id: String, in window: NSWindow) {
        isCovered = false
        panel = id
        delegate?.extensionDidOpenSidePanel(id, name: id, view: views[id, default: NSView()], isByTab: false)
    }
    func coverSidePanel(_ covered: Bool, in window: NSWindow) { isCovered = covered }
    func setAccess(_ access: ExtensionAccess, of id: String, in window: NSWindow) { given.append((id, access)) }
    func stopDriving(_ id: String, on page: any PageEngine) { stopped.append(id) }
    func allowDriving(_ id: String, on page: any PageEngine) {}
    func setExtensionDelegate(_ delegate: any ExtensionEngineDelegate, in window: NSWindow) { self.delegate = delegate }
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

        private func button(_ id: String) -> ExtensionButton {
            ExtensionButton(id: id, name: "Number \(id)", tooltip: "", isEnabled: true, icon: nil)
        }

        @Test func `a new extension goes into the button, and the person keeps it outside`() {
            let model = ExtensionsModel(engine: engine, all: all), window = NSWindow()
            window.isReleasedWhenClosed = false
            model.attach(to: window)
            #expect(model.places == 0)
            engine.extensionEvent(.asks(question(1)))
            engine.buttons = [button("a"), button("b")]
            engine.delegate?.extensionButtonsDidChange()
            #expect(model.places == 1 && model.row(places: 1).shown.isEmpty)
            all.set("b", isKept: true)
            #expect(model.places == 2 && model.row(places: 2).shown.map(\.id) == ["b"])
        }

        @Test func `a card says that an extension which controls pages has rules of its own`() {
            func height(_ drives: Bool) -> CGFloat {
                ExtensionCard.height(
                    ExtensionQuestion(
                        id: 1, kind: .install, name: "Tides", permissions: [ExtensionPermission(text: "Read pages")],
                        drives: drives))
            }
            #expect(height(true) > height(false) + 30)
        }

        @Test func `the list finds an extension by a part of its name`() {
            let all = ["Notes", "Übersetzer", "Tide tables"].map {
                ExtensionButton(id: $0, name: $0, tooltip: "", isEnabled: true, icon: nil)
            }
            #expect(ExtensionList.found("tide", in: all).map(\.name) == ["Tide tables"])
            #expect(ExtensionList.found("uber", in: all).map(\.name) == ["Übersetzer"])
            #expect(ExtensionList.found("  ", in: all).count == 3)
        }

        @Test func `AI can neither read nor change extensions in Settings`() throws {
            let motion = MotionSettings()
            let shell = ShellModel(store: BrowserStore(engine: BlankEngine(), motion: motion), motion: motion)
            let item = try #require(SettingsCatalog(shell: shell)["extensions"])
            #expect(item.isProtected && item.values.isEmpty && item.get() == "only the person")
        }
    }
}
