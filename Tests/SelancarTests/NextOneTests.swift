import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI
import Testing

@testable import Selancar

/// From one thing to the next: what shows for one tab, field, chat or notice never travels to where it shows for another.
/// Judged by pictures, because SwiftUI tells nobody where something is on its way.
extension AppTests {
    @Suite struct NextOneTests: MotionRoom {
        let shell: ShellModel
        let window: BrowserWindow

        init() {
            Preferences.useScratch()
            (shell, window) = testWindow(engine: PaintedEngine(), ai: .temporary(api: PretendAI.shared.api))
            shell.motion.override(.full)
            shell.ai.set(.all)
        }

        /// Neither how it was nor how it ends, in that part of the window.
        private func between(in part: CGRect, _ name: String, _ move: () async throws -> Void) async throws {
            await window.rest()
            let film = try await Film.take(of: window, seconds: 0.45, move)
            #expect(film.pictures.count > 12, "\(name)")
            #expect(film.between(in: part) == [], "\(name)")
            let (first, last) = try (#require(film.pictures.first), #require(film.pictures.last))
            let changed = film.area(in: part) { Film.difference(first.squares[$0], last.squares[$0]) > 0.04 }
            #expect(changed.count > 2, "\(name): something is different")
            await window.rest()
        }

        /// How unevenly one picture became the other. While something only fades, every square is equally far on its way. What
        /// travels or grows is already over some squares and not yet over others.
        private func unevenness(_ film: Film, in part: CGRect? = nil, least: Int = 3) throws -> Float {
            let (first, last) = try (#require(film.pictures.first), #require(film.pictures.last))
            let changed = film.area(in: part) { Film.difference(first.squares[$0], last.squares[$0]) > 0.02 }
            try #require(changed.count >= least, "something is different")
            return film.pictures.reduce(0) { worst, picture in
                let shares = (0..<film.columns * film.rows).compactMap { index -> Float? in
                    let whole = last.squares[index].x - first.squares[index].x
                    let place = CGRect(
                        x: CGFloat(index % film.columns) * 8, y: CGFloat(index / film.columns) * 8, width: 8, height: 8)
                    guard changed.frame.contains(place), abs(whole) > 0.08 else { return nil }
                    return (picture.squares[index].x - first.squares[index].x) / whole
                }.sorted()
                return shares.count > 6 ? max(worst, shares[shares.count * 9 / 10] - shares[shares.count / 10]) : worst
            }
        }

        /// Two tabs that show the same page, so only what lies over it differs.
        private func twins() async -> (TabID, TabID) { (await page("bay"), await page("bay")) }

        @Test func `the question of a site is there with its tab and gone with it`() async throws {
            let (one, two) = await twins()
            let asked = Task { await shell.ask(one, [.camera], "a.example") }
            store.select(one, from: .keyboard)
            try await until("the question") { shell.question != nil }
            await window.rest()
            let card = PageTools.frame(in: layout, shell: shell).insetBy(dx: -8, dy: -8)
            try await between(in: card, "to a tab without") { store.select(two, from: .pointer) }
            try await between(in: card, "back to it") { store.select(one, from: .pointer) }
            shell.question.map { shell.answer($0, false) }
            _ = await asked.value
        }

        @Test func `the pointer of AI stands on the next page at once`() async throws {
            let (one, two) = await twins(), chats = try #require(shell.chats)
            chats.presence(of: one).pointer = CGPoint(x: 120, y: 120)
            chats.presence(of: one).target = CGRect(x: 80, y: 100, width: 90, height: 24)
            chats.presence(of: two).pointer = CGPoint(x: 420, y: 330)
            chats.presence(of: two).target = CGRect(x: 380, y: 300, width: 160, height: 30)
            store.select(one, from: .keyboard)
            for id in [two, one] {
                try await between(in: layout.page.insetBy(dx: 12, dy: 12), "to the next page") {
                    store.select(id, from: .pointer)
                }
            }
        }

        @Test func `what a page of AI says at its bottom changes with the tab at once`() async throws {
            let (one, two) = await twins()
            try await until("the AI core") { shell.chats?.core != nil }
            let chat = chat("Alpha")
            shell.openChat(chat.id, here: true, from: .keyboard)
            if layout.isAssistantOpen { shell.toggleAssistant(from: .keyboard) }
            try #require(shell.chats?.model(of: two)).setNews(true)
            await window.rest()
            try #require(shell.agentBar != nil)
            let bar = NoticeArea.frame(in: layout, shell: shell).insetBy(dx: -8, dy: 0)
            try await between(in: bar, "to a tab without") { store.select(one, from: .pointer) }
        }

        @Test func `what was typed in one new tab leaves the input of the next at once`() async throws {
            _ = await page("bay")
            _ = shell.store.openNewTab(from: .keyboard)
            let one = try #require(store.activeID)
            shell.tab?.input.text = "tides in the bay"
            _ = shell.store.openNewTab(from: .keyboard)
            let two = try #require(store.activeID)
            try #require(one != two)
            for id in [one, two] {
                try await between(in: layout.page, "to the other new tab") { store.select(id, from: .pointer) }
            }
        }

        @Test func `the names below a field stand at the next field at once`() async throws {
            _ = await page("bay")
            let model = try #require(store.activePage)
            func list(_ field: CGRect, _ names: [String]) -> PasswordSuggestions {
                PasswordSuggestions(rows: names.map { .init(name: $0) }, field: field)
            }
            let first = list(CGRect(x: 60, y: 60, width: 240, height: 30), ["mara", "jonas"])
            let next = list(CGRect(x: 60, y: 260, width: 300, height: 30), ["mara"])
            for wait in [nil, 0, 60, 120] {
                shell.take(.suggestions(first), of: model)
                let old = SuggestionList.frame(first, in: layout.page.size),
                    new = SuggestionList.frame(next, in: layout.page.size)
                await window.rest()
                let film = try await Film.take(of: window, seconds: 0.45) {
                    if let wait {
                        shell.take(.suggestions(nil), of: model)
                        try await Task.sleep(for: .milliseconds(wait))
                    }
                    shell.take(.suggestions(next), of: model)
                }
                let places = [old, new].map { $0.offsetBy(dx: layout.page.minX, dy: layout.page.minY).insetBy(dx: -24, dy: -24) }
                #expect(film.between(without: places) == [], "on the way, after \(wait ?? -1) ms")
                #expect(film.between(in: places[1]) == [], "a second fade, after \(wait ?? -1) ms")
            }
        }

        /// Another text of the same kind takes the place of the first one, which was a different width.
        @Test func `the next notice does not grow out of the one before`() async throws {
            _ = await page("bay")
            let short = "Copied", long = "These tabs have little in common, so they stay as they are"
            for (from, to) in [(short, long), (long, short)] {
                for kind in ["tidy", nil] {
                    shell.notify(Notice(text: from, kind: kind))
                    await window.rest()
                    let film = try await Film.take(of: window, seconds: 0.5) { shell.notify(Notice(text: to, kind: kind)) }
                    #expect(try unevenness(film) < 0.35, "\(from) to \(to), \(kind ?? "no kind")")
                    shell.closeNotice()
                    await window.rest()
                }
            }
        }

        @Test func `the list of tabs above a chat does not fold because of another chat`() async throws {
            _ = await page("bay")
            let one = chat("Alpha"), two = chat("Alpha")
            for (name, chat) in [("reef", one), ("cove", two)] {
                let task = try #require(shell.chats?.task(of: chat.id))
                store.open(
                    try #require(URL(string: "https://\(name).example/\(name)")), activate: false, task: task, from: .pointer)
            }
            await open(one)
            shell.chats?.models[one.id]?.folds.toggle("tabs")
            await window.rest()
            let panel = layout.assistantPanel, top = CGRect(x: panel.minX, y: panel.minY, width: panel.width, height: 150)
            for chat in [two, one] {
                try await between(in: top, "to the other chat") { shell.openChat(chat.id, here: true, from: .pointer) }
            }
        }

        @Test func `what the AI button says fades where it is`() async throws {
            _ = await page("bay")
            let chats = try #require(shell.chats)
            if layout.isAssistantOpen { shell.toggleAssistant(from: .keyboard) }
            var running = Chat(question: "Alpha", at: .now)
            await window.rest()
            // Not while one works: its S turns, and that is seen in every picture.
            running.request(ChatRequest(.question, "Which?", options: ["A", "B"]), at: .now)
            for (name, step) in [
                ("a task asks", { chats.put(running) }),
                (
                    "it is done",
                    {
                        running.answerRequest("A")
                        running.finish(at: .now)
                        chats.put(running)
                    }
                ),
            ] {
                let before = layout.assistantButton
                let film = try await Film.take(of: window, seconds: 0.5, step)
                #expect(before.width != layout.assistantButton.width)
                let part = before.union(layout.assistantButton)
                #expect(try unevenness(film, in: part) < 0.35, "\(name)")
                await window.rest()
            }
        }

        /// Whatever waits, the arrow floats in the middle over the text, and nothing makes room for it.
        @Test(arguments: [0, 1, 3], [760, 1280, 2560] as [CGFloat])
        func `the arrow to the newest text is in the middle above the input`(_ waiting: Int, _ width: CGFloat) async throws {
            window.setContentSize(CGSize(width: width, height: 760))
            try await until("the AI core") { shell.chats?.core != nil }
            let chats = try #require(shell.chats)
            var long = chat("Alpha")
            long.ask("And then?", at: .now)
            long.waiting = WaitingList((0..<waiting).map { .init(id: "\($0)", text: "Message \($0)") })
            chats.put(long)
            store.openNewTab(from: .keyboard)
            shell.openChat(long.id, from: .keyboard)
            let model = try #require(chats.models[long.id])
            await window.rest()
            let reading = shell.reading(of: model), surface = try #require(window.stage.chat)
            let input = layout.input(height: shell.inputHeight)
            let free = input.minY - ChatStatus.height(model)
            #expect(shell.bottomHeight == layout.chat().maxY - free, "only messages that wait take room")
            let scroll = try #require(all(NSScrollView.self).first { view in (view.documentView?.frame.height ?? 0) > 800 })
            let end = scroll.contentView.bounds.minY
            for y in [max(0, end - 900), end] {
                scroll.contentView.scroll(to: CGPoint(x: 0, y: y))
                scroll.reflectScrolledClipView(scroll.contentView)
                await window.rest()
                #expect(shell.bottomHeight == layout.chat().maxY - free, "nothing moves for the arrow")
                let place = surface.reachOnStage
                guard reading.hasMore else {
                    #expect(place == .null)
                    continue
                }
                #expect(abs(place.midX - input.midX) <= 1 && abs(place.maxY - (free - 10)) <= 1, "\(place) over \(input)")
                #expect(place.size == CGSize(width: 30, height: 30))
            }
            #expect(!reading.hasMore)
        }

        /// The lists over the input open at the button they belong to, and the panel of a site at its icon.
        @Test func `one small window after another never crosses from place to place`() async throws {
            _ = await page("bay")
            await open(chat("Alpha"))
            func frame() -> CGRect {
                PickerView.frame(in: layout, shell: shell).union(SitePanelView.frame(in: layout, shell: shell))
                    .insetBy(dx: -28, dy: -28)
            }
            let ways: [(String, () -> Void)] = [
                ("add", { shell.togglePicker(.add) }), ("permission", { shell.togglePicker(.permission) }),
                ("tabs", { shell.togglePicker(.tabs) }), ("site", { shell.toggleSitePanel(from: .pointer) }),
                ("providers", { shell.togglePicker(.providers) }),
            ]
            var places: [CGRect] = []
            for (_, open) in ways {
                open()
                await window.rest()
                places.append(frame())
                shell.closePicker()
                shell.closeSitePanel()
                await window.rest()
            }
            for (from, to) in [(0, 1), (1, 2), (4, 3), (3, 0)] {
                for wait in [0, 60] {
                    ways[from].1()
                    await window.rest()
                    let film = try await Film.take(of: window, seconds: 0.45) {
                        shell.closePicker()
                        shell.closeSitePanel(returnsKeyboard: false)
                        try await Task.sleep(for: .milliseconds(wait))
                        ways[to].1()
                    }
                    let name = "\(ways[from].0) to \(ways[to].0) after \(wait) ms"
                    let input = layout.input(height: shell.inputHeight).insetBy(dx: -8, dy: -8)
                    #expect(
                        film.between(without: [places[from], places[to], input, layout.addressBar.insetBy(dx: -8, dy: -8)]) == [],
                        "\(name)")
                    // In its own place it only comes: nothing is there first that is not there at the end.
                    let new = places[to]
                    if !new.intersects(places[from]) {
                        #expect(film.coarse(3).flashes(in: new, tolerance: 0.12) == [], "\(name)")
                    }
                    shell.closePicker()
                    shell.closeSitePanel()
                    await window.rest()
                }
            }
        }

        /// Marks and numbers on tabs, when what they say changes and when the tab beside them does.
        @Test func `what stands on a tab changes where it is`() async throws {
            shell.look.set(.left)
            let ids = [await page("bay"), await page("cove"), await page("dune")]
            let chats = try #require(shell.chats)
            chats.marks[ids[0]] = .working
            await window.rest()
            let rows = window.stage.tabs.frame
            // A mark is as small as two squares of the film.
            for (name, step) in [
                ("asks", { withAnimation(shell.motion.fade) { chats.marks[ids[0]] = .needsAnswer } }),
                ("moves on", { withAnimation(shell.motion.fade) { chats.marks = [ids[1]: .needsAnswer] } }),
                ("is over", { withAnimation(shell.motion.fade) { chats.marks = [:] } }),
            ] {
                let film = try await Film.take(of: window, seconds: 0.4, step)
                #expect(try unevenness(film, in: rows, least: 2) < 0.35, "\(name)")
            }
        }
    }
}
