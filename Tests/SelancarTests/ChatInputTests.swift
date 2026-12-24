import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// What a question comes with: what is dragged into the chat, cards, favorite models, and what a restart brings back.
extension AppTests {
    @Suite struct ChatInputTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private var store: BrowserStore { shell.store }
        private var stage: StageView { window.stage }
        private var input: InputModel { shell.tab!.input }

        init() {
            (shell, window) = testWindow(ai: .temporary(api: nil))
            shell.ai.set(.all)
        }

        private func open(_ count: Int) -> [TabID] {
            (0..<count).map { store.open(URL(string: "https://site\($0).example/")!, from: .keyboard) }
        }
        private func inWindow(_ point: CGPoint) -> CGPoint { stage.convert(point, to: nil) }
        private var chatPlace: CGPoint { inWindow(stage.chatArea!.center) }

        // MARK: Dragging

        @Test func `tabs held over the chat go with the question, and Escape cancels`() {
            let ids = open(3)
            store.select(ids[1], from: .keyboard)
            shell.toggleAssistant(from: .keyboard)
            store.select(ids[2], from: .keyboard)
            #expect(!shell.isAssistantOpen)

            // Below the held tab is the page the person came from, with its chat.
            #expect(stage.hold(.tabs([ids[2], ids[0]]), at: inWindow(CGPoint(x: 700, y: 400))) == false)
            #expect(store.tabs.activeID == ids[1] && shell.isAssistantOpen)
            let before = stage.input.frame, place = chatPlace
            #expect(stage.hold(.tabs([ids[2], ids[0]]), at: place))
            #expect(stage.input.aimedAt == "Let AI read 2 tabs" && stage.input.frame == before, "nothing jumps")
            shell.cancelHold?()
            #expect(stage.input.aimedAt == nil && input.sharedTabs.isEmpty && store.tabs.activeID == ids[2])
            stage.letGo(drops: true)
            #expect(input.sharedTabs.isEmpty)

            stage.hold(.tabs([ids[2], ids[0]]), at: place)
            stage.hold(.tabs([ids[2], ids[0]]), at: place)
            #expect(stage.letGo(drops: true))
            #expect(store.tabs.activeID == ids[1], "the chat stays in view")
            #expect(input.sharedTabs == [ids[2], ids[0]] && stage.input.aimedAt == nil && !shell.isInSplit)
            // The same tab again is no second card.
            stage.hold(.tabs([ids[0]]), at: chatPlace)
            stage.letGo(drops: true)
            #expect(input.sharedTabs == [ids[2], ids[0]])
        }

        @Test func `a tab held over the AI button opens the side panel`() async throws {
            let ids = open(2)
            stage.hold(.tabs([ids[1]]), at: inWindow(stage.layout.assistantButton.center))
            try await until("the panel") { shell.isAssistantOpen }
            #expect(store.tabs.activeID == ids[0])
            stage.hold(.tabs([ids[1]]), at: chatPlace)
            stage.letGo(drops: true)
            #expect(input.sharedTabs == [ids[1]])
        }

        @Test func `links and texts from elsewhere become words, long texts and files become cards`() async throws {
            _ = open(1)
            shell.toggleAssistant(from: .keyboard)
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            func drop(_ fill: () -> Void) -> Bool {
                board.clearContents()
                fill()
                let drag = PretendDrag(board, at: chatPlace, in: window)
                guard stage.draggingEntered(drag) == .copy else { return false }
                return stage.performDragOperation(drag)
            }
            #expect(drop { board.setString("Waves  are nice", forType: .string) })
            #expect(input.text == "Waves  are nice")
            #expect(drop { board.writeObjects([NSURL(string: "https://waves.example/a?b=1")!]) })
            #expect(input.text == "Waves  are nice https://waves.example/a?b=1")
            #expect(drop { board.setString(String(repeating: "A long line\n", count: 60), forType: .string) })
            #expect(input.drafts.count == 1 && input.text.hasSuffix("b=1"))
            let file = FileManager.default.temporaryDirectory.appending(path: "selancar-drop.txt")
            try Data("Hello".utf8).write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            #expect(drop { board.writeObjects([file as NSURL]) })
            try await until("the card of the file") { input.drafts.count == 2 }
            #expect(input.drafts.last?.name == "selancar-drop.txt")

            // Beside the chat it is not ours.
            let away = PretendDrag(board, at: inWindow(CGPoint(x: 500, y: 400)), in: window)
            #expect(stage.draggingEntered(away) == [] && stage.input.aimedAt == nil)
            #expect(!stage.performDragOperation(away))
            await shell.profile.end()
        }

        @Test func `without AI only words can be dropped, into the input of a new tab`() {
            _ = open(1)
            shell.ai.set(.none)
            store.openNewTab(from: .keyboard)
            #expect(shell.accepts(.tabs(store.tabs.tabs.map(\.id))) == nil && shell.accepts(.files(count: 1)) == nil)
            #expect(shell.accepts(.text("a")) != nil)
            shell.add(.link(URL(string: "https://waves.example/")!))
            #expect(input.text == "https://waves.example/")
        }

        // MARK: Models

        @Test func `the real default stands first, and older models wait behind More models`() throws {
            var claude = AISource(provider: .claude, name: "Claude", isReady: true)
            claude.models = [
                AISource.Model(id: "opus", name: "Opus 5.6", isDefault: true), AISource.Model(id: "haiku", name: "Haiku 5.5"),
                AISource.Model(id: "claude-opus-5-5", name: "Opus 5.5", isOlder: true),
            ]
            func shown(_ older: Set<String> = [], _ query: String = "", _ favorites: [String] = []) -> [String] {
                AIList.rows([claude], isLooking: [], favorites: favorites, older: older, query: query).compactMap {
                    switch $0.kind {
                    case .model(let model): model?.name ?? "without a name"
                    case .more: "more"
                    default: nil
                    }
                }
            }
            #expect(shown() == ["Opus 5.6", "Haiku 5.5", "more"])
            #expect(shown([claude.id]) == ["Opus 5.6", "Haiku 5.5", "Opus 5.5"])
            #expect(shown([], "5.5") == ["Haiku 5.5", "Opus 5.5"], "searching finds the older ones too")
            #expect(
                shown([], "", [claude.id]).prefix(2) == ["Opus 5.6", "Opus 5.6"], "the old favorite Default is the real model")
            claude.models = []
            #expect(shown() == ["without a name"], "it can still be chosen before its list is known")
        }

        @Test func `a model is named by itself, and never Default`() throws {
            func choice(_ model: String?) -> AiChoice {
                AiChoice(kind: .claudeCode, connection: nil, model: model, effort: nil, fast: false)
            }
            #expect(AIModels.name(of: choice(nil)) == "Claude" && AIModels.name(of: choice("default")) == "Claude")
            #expect(AIModels.name(of: choice("opus")) == "Claude · Opus")
            #expect(AIModels.name(of: choice("claude-haiku-4-5-20251001")) == "Claude · Haiku 4.5")
            // What an older Selancar remembered is still read.
            let old = Data(
                #"{"id": "opus", "name": "Opus", "efforts": [], "fast": false, "readsPictures": true, "canAct": true}"#.utf8)
            #expect(try !JSONDecoder().decode(AISource.Model.self, from: old).isDefault)
        }

        @Test func `favorite models stand first, and searching finds each model once`() {
            func model(_ id: String) -> AISource.Model {
                AISource.Model(id: id, name: id.capitalized, efforts: [], readsPictures: true)
            }
            var a = AISource(provider: .claude, name: "Claude Code")
            a.isReady = true
            a.models = [model("opus"), model("haiku")]
            var b = AISource(provider: .codex, name: "Codex")
            b.isReady = true
            b.models = [model("gpt")]
            let favorites = [AIList.key(b, b.models[0]), "gone x", AIList.key(a, a.models[1])]
            let rows = AIList.rows([a, b], isLooking: [], favorites: favorites, query: "")
            #expect(
                rows.prefix(2).map { "\($0.source!.name) \($0.isFavorite) \($0.isFirst)" } == [
                    "Codex true true", "Claude Code true false",
                ])
            #expect(Set(rows.map(\.id)).count == rows.count)
            #expect(AIList.rows([a, b], isLooking: [], favorites: favorites, query: "gpt").count { $0.source != nil } == 1)
            b.isReady = false
            #expect(AIList.rows([a, b], isLooking: [], favorites: favorites, query: "").count { $0.isFavorite } == 1)
        }

        // MARK: A restart

        @Test func `a message that was not sent comes back with its cards`() async throws {
            let ids = open(2)
            shell.toggleAssistant(from: .keyboard)
            input.text = "What about"
            input.sharedTabs = [ids[0]]
            input.drafts = [
                Attachments.draft(ofText: "Half a thought"), Attachments.draft(ofPicture: Data([1, 2, 3]), name: "Sea.png"),
            ]
            let model = store.models[ids[1]]!, profile = shell.space.profile.id
            let saved = try #require(Unsent.saved(model, chat: "abc"))
            Unsent.keep(input.drafts, of: profile)
            await Unsent.flush()
            let window = SavedWindow(
                profile: shell.space.profile.id, tabs: store.tabs.saved(drafts: [:]), drafts: [ids[1]: input.text],
                inputs: [ids[1]: saved])
            let read = try JSONDecoder().decode(SavedWindow.self, from: JSONEncoder().encode(window))
            let next = BrowserStore(engine: BlankEngine(), motion: shell.motion)
            next.restore(read, states: [:])
            let back = try #require(next.models[ids[1]])
            #expect(back.input.text == "What about" && back.input.sharedTabs == [ids[0]] && back.isPanelOpen)
            #expect(back.input.returnsTo == "abc")
            #expect(await Unsent.drafts(of: read.inputs![ids[1]]!, in: profile) == input.drafts)
            // Sent or taken away, the copies go too.
            Unsent.keep([], of: profile)
            await Unsent.flush()
            #expect(await Unsent.drafts(of: saved, in: profile).isEmpty)
        }

        // MARK: Tidy

        @Test func `with tabs on top the tidy button comes after the last tab`() {
            _ = open(8)
            shell.look.set(TabLayout.horizontal)
            defer { shell.look.set(TabLayout.vertical) }
            let with = TabArea.arrangement(for: shell).frames(store.outline)
            #expect(shell.canTidy && with.size.width >= with.newTabButton.maxX + TidyButton.width)
            shell.ai.set(.none)
            let without = TabArea.arrangement(for: shell).frames(store.outline)
            #expect(without.size.width == without.newTabButton.maxX)
        }
    }
}

/// A drag from another app.
final class PretendDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard
    let draggingLocation: NSPoint
    let draggingDestinationWindow: NSWindow?
    init(_ board: NSPasteboard, at point: CGPoint, in window: NSWindow) {
        (draggingPasteboard, draggingLocation, draggingDestinationWindow) = (board, point, window)
    }
    var draggingSourceOperationMask: NSDragOperation { [.copy, .link] }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any],
        using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
}
