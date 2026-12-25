import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// What is being read never moves by itself, and a message goes into the chat as one thing.
extension AppTests {
    @Suite struct CalmAnswerTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private var stage: StageView { window.stage }
        private var chats: ChatController { shell.chats! }

        init() {
            (shell, window) = testWindow()
            shell.motion.override(.full)
        }

        enum Place: CaseIterable { case full, panel, narrowPanel }

        /// A chat in view that a test writes itself, as if an AI did.
        private func begin(_ place: Place, _ question: String = "Write a surf guide") async throws -> Chat {
            if place != .full {
                shell.store.open(URL(string: "https://surf.example/")!, from: .keyboard)
                if place == .narrowPanel { window.setContentSize(CGSize(width: 780, height: 560)) }
            }
            let chat = Chat(question: question, at: .now)
            chats.put(chat)
            shell.openChat(chat.id, from: .keyboard)
            await window.rest()
            #expect(shell.shownChat?.id == chat.id)
            return chat
        }

        private var reading: Reading { shell.reading(of: shell.shownChat!) }

        /// Where the first line of every block and every other row is in the window.
        private func places() -> [String: CGFloat] {
            var places: [String: CGFloat] = [:]
            for turn in shell.shownChat?.turns ?? [] {
                guard let mark = reading.marks[turn.id]?.view, mark.window != nil else { continue }
                for row in reading.geometry(of: turn.id).now.rows where row.id >= 0 && row.height > 0 {
                    let y = mark.convert(CGPoint(x: 0, y: row.y), to: nil).y
                    places["row \(row.id)"] = y
                    guard let text = reading.texts[row.id]?.view, text.window != nil, let words = text.textStorage?.string else {
                        continue
                    }
                    #expect(abs(text.convert(CGPoint.zero, to: nil).y - y) < 0.01, "the words are where the row is")
                    var start = 0
                    for (index, line) in words.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
                    where !line.isEmpty {
                        places["line \(row.id).\(index)"] =
                            text.convert(CGPoint(x: 0, y: text.top(ofCharacter: start)), to: nil).y
                        start += line.utf16.count + 1
                    }
                }
            }
            return places
        }

        /// Plays an answer and looks at every line all the time.
        /// - Returns: The lines that moved after they were seen.
        private func watch(_ play: () async throws -> Void) async throws -> (looks: Int, lines: Int, moved: [String]) {
            var known = places(), looks = 0, moved: [String] = []
            let watcher = Task {
                while !Task.isCancelled {
                    for (name, y) in places() {
                        if let old = known[name], abs(old - y) > 0.01 { moved.append("\(name): \(old) → \(y)") }
                        known[name] = y
                    }
                    looks += 1
                    try? await Task.sleep(for: .milliseconds(4))
                }
            }
            try await play()
            await window.rest()
            watcher.cancel()
            await watcher.value
            return (looks, known.count, moved)
        }

        private func wait(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }

        /// Text, a heading, a list, a table, code and steps between them, in uneven bursts.
        private func write(_ chat: inout Chat) async {
            func say(_ text: String, _ sizes: [Int]) async {
                var rest = Substring(text), turn = 0
                while !rest.isEmpty {
                    let part = rest.prefix(sizes[turn % sizes.count])
                    rest = rest.dropFirst(part.count)
                    turn += 1
                    chat.apply(.text(String(part)), at: .now)
                    chats.put(chat)
                    await wait(turn.isMultiple(of: 5) ? 40 : 8)
                }
            }
            func work(_ count: Int) async {
                for index in 0..<count {
                    let page = URL(string: "https://site\(index).example/")!
                    chat.apply(.step(.read, "Page \(index)", on: page), at: .now)
                    chats.put(chat)
                    await wait(20)
                    chat.apply(.finished, at: .now)
                    chats.put(chat)
                }
            }
            await work(3)
            await say(
                "Waves form **far away**, and the wind `pushes` them for days 🌊 before they arrive in long lines at the coast.\n\n",
                [3, 41, 7])
            await say("## Where to go\n\nEach place has its own time.\n\n", [5, 9])
            await say("- The long beach in the west\n- The reef, but only with *much* water\n1. The bay\n\n", [2, 30, 11])
            await work(4)
            await say(
                "| Place | Tide | Wind |\n|---|---|---|\n| Reef | High | East |\n| Bay with a long name | Low | West |\n\n",
                [17, 4])
            await say("```\nlet waves = 7\nfor wave in 0..<waves { print(wave) }\n```\n\n", [6, 23])
            for part in 0..<4 {
                await say(
                    "Part \(part): " + String(repeating: "Paddle out along the channel and wait past the break. ", count: 6)
                        + "\n\n",
                    [90, 5, 200, 13])
            }
            chat.finish(at: .now)
            chats.put(chat)
        }

        // MARK: Nothing moves

        @Test(arguments: Place.allCases) func `no line moves from the first word to the copy button`(place: Place) async throws {
            var chat = try await begin(place)
            let seen = try await watch { await write(&chat) }
            #expect(seen.moved.isEmpty, "\(seen.moved.prefix(5))")
            #expect(seen.looks > 60 && seen.lines > 15)
            #expect(reading.hasMore, "the arrow says that there is more")
            #expect(stage.transcriptOffset == 0, "it did not scroll by itself")
        }

        @Test(arguments: Place.allCases) func `the next question glides near the top once`(place: Place) async throws {
            var chat = try await begin(place)
            await write(&chat)
            await window.rest()
            chat.ask("And in winter?", at: .now)
            chats.put(chat)
            try await until("the glide") { reading.isGliding }
            await window.rest()
            #expect(!reading.isGliding)
            let turn = try #require(shell.shownChat?.turns.last), mark = try #require(reading.marks[turn.id]?.view)
            let transcript = try #require(mark.enclosingScrollView)
            #expect(abs(mark.convert(CGPoint.zero, to: transcript).y) < 1, "the question begins at the top")
            let seen = try await watch { await write(&chat) }
            #expect(seen.moved.isEmpty, "\(seen.moved.prefix(5))")
        }

        @Test func `an open list of steps folds before the first line, and the line stays`() async throws {
            var chat = try await begin(.full)
            chat.apply(.step(.read, "One", on: nil), at: .now)
            chats.put(chat)
            let id = try #require(shell.shownChat?.liveSteps?.id)
            shell.shownChat?.folds.toggle("group \(id)")
            // It opens below the line about the work.
            try await until("the open list in the chat") {
                guard let turn = shell.shownChat?.turns.last else { return false }
                return reading.geometry(of: turn.id).now.rows.contains { $0.id == RowID.work && $0.height > 40 }
            }
            await window.rest()
            let seen = try await watch {
                chat.apply(.text("The first line. "), at: .now)
                chats.put(chat)
                await wait(100)
                chat.apply(.text("And more of it."), at: .now)
                chats.put(chat)
            }
            #expect(shell.shownChat?.folds.isOpen("group \(id)") == false)
            #expect(seen.moved.isEmpty, "\(seen.moved)")
        }

        @Test func `what changes above the view does not move the lines in it`() async throws {
            var chat = try await begin(.full)
            await write(&chat)
            await window.rest()
            let steps = try #require(shell.shownChat?.entries.first { if case .work = $0.content { true } else { false } }?.id)
            reading.goToNewest()
            await window.rest()
            let before = places()
            let line = try #require(before.filter { $0.key.hasPrefix("line") && $0.value > 100 }.min { $0.value < $1.value })
            // Not by the hand of the person: then the line that was clicked would stay.
            shell.shownChat?.folds.open(quietly: "group \(steps)")
            await window.rest()
            #expect(places()["row \(steps)"] != before["row \(steps)"], "it got higher")
            #expect(abs((places()[line.key] ?? 0) - line.value) < 0.01)
        }

        /// Says something only on a Mac that always shows scroll bars, as one with a mouse does.
        @Test func `a scroll bar that always shows does not wrap the lines anew when it is needed`() async throws {
            var chat = try await begin(.panel)
            let before = reading.width
            await write(&chat)
            await window.rest()
            #expect(reading.width == before && before != nil)
        }

        // MARK: The width of the lines

        private static let everything = """
            In the browser I can **find something** in your tabs, history, bookmarks or downloads, and put them in order for you.

            - You enter passwords, card numbers and codes yourself. I hand you the tab for logins and captchas.
            - I see the tabs you share with me and the ones that I open.

            | Place | Tide | Wind |
            |---|---|---|
            | Bay with a long name in the far west of the island | Low in the early morning | West |

            ```
            let waves = [7, 5, 3].filter { $0 > 3 }.map { "A wave of \\($0) meters comes in from the west" }
            ```

            Want to start now? Think of an animal, and I will try to guess it with yes-or-no questions. **Does it live on land?**
            """

        /// What is wrong with the lines of an answer in the frame it has.
        private func faults(in text: AnswerTextView) throws -> [String] {
            let manager = try #require(text.layoutManager), container = try #require(text.textContainer)
            manager.ensureLayout(for: container)
            let used = manager.usedRect(for: container).height - manager.extraLineFragmentRect.height
            var faults: [String] = []
            if abs(container.size.width - text.frame.width) >= 1 {
                faults.append("lines for \(container.size.width) in a frame of \(text.frame.width)")
            }
            if abs(used - text.frame.height) > 1.5 { faults.append("\(used) high in a frame of \(text.frame.height)") }
            return faults
        }

        @Test func `asking an answer for its height does not change the lines it shows`() throws {
            let text = AnswerTextView.make()
            text.show(Self.everything, isComplete: true)
            let wide = text.height(for: 700), narrow = text.height(for: 320)
            #expect(narrow > wide)
            text.setFrameSize(CGSize(width: 700, height: wide))
            #expect(try faults(in: text) == [])
            text.setSelectedRange(NSRange(location: 12, length: 30))
            #expect(text.height(for: 320) == narrow && text.height(for: 700) == wide)
            #expect(try faults(in: text) == [], "a question alone changes nothing")
            text.setFrameSize(CGSize(width: 320, height: narrow))
            #expect(try faults(in: text) == [])
            #expect(text.selectedRange() == NSRange(location: 12, length: 30))
            text.show(Self.everything + "\n\nAnd one more line.", isComplete: true)
            #expect(text.height(for: 700) > wide, "new words, new heights")
        }

        @Test func `the line that is read is at the same height in the panel and in the full chat`() async throws {
            shell.store.open(URL(string: "https://surf.example/")!, from: .keyboard)
            var chat = Chat(question: "Write a surf guide", at: .now)
            for question in ["And in winter?", "And at night?", "What else?", nil] {
                chat.apply(.text(Self.everything), at: .now)
                chat.finish(at: .now)
                if let question { chat.ask(question, at: .now) }
            }
            chats.put(chat)
            shell.openChat(chat.id, here: true, from: .keyboard)
            shell.tab?.isPanelOpen = true
            stage.arrange(nil)
            await window.rest()
            // Somewhere in the middle, with room above and below.
            let any = try #require(reading.texts.values.compactMap(\.view).first { $0.window != nil })
            let scroll = try #require(any.enclosingScrollView), document = try #require(scroll.documentView)
            scroll.contentView.scroll(to: CGPoint(x: 0, y: document.frame.height / 2))
            await window.rest()
            /// The answer at the top of the view, and its line there.
            func line() throws -> (row: Int, character: Int, height: CGFloat) {
                let top = scroll.contentView.convert(CGPoint(x: 0, y: scroll.contentView.bounds.minY + 60), to: nil).y
                for (row, weak) in reading.texts {
                    guard let text = weak.view, text.window != nil else { continue }
                    let y = text.convert(CGPoint(x: 0, y: top), from: nil).y
                    guard text.bounds.contains(CGPoint(x: 1, y: y)), let character = text.character(at: y) else { continue }
                    return (row, character, try height(of: character, in: row))
                }
                throw CancellationError()
            }
            func height(of character: Int, in row: Int) throws -> CGFloat {
                let text = try #require(reading.texts[row]?.view)
                return text.convert(CGPoint(x: 0, y: text.top(ofCharacter: character)), to: nil).y
            }
            let read = try line()
            for isFull in [true, false, true, false] {
                if isFull { shell.showFullChat(from: .pointer) } else { shell.showPage(from: .pointer) }
                await window.rest()
                let now = try height(of: read.character, in: read.row)
                #expect(
                    abs(now - read.height) < 30, "at most one line, where a line of the text begins elsewhere: \(read) \(now)")
            }
        }

        /// Every answer in view uses the width it has, and no row lies over the next.
        private func faultsInView() throws -> [String] {
            var faults: [String] = [], seen = 0
            for turn in try #require(shell.shownChat).turns {
                guard let mark = reading.marks[turn.id]?.view, mark.window != nil else { continue }
                let state = reading.geometry(of: turn.id).now, rows = state.rows.filter { $0.id >= 0 && $0.height > 0 }
                for (row, next) in zip(rows, rows.dropFirst()) where row.y + row.height > next.y {
                    faults.append("row \(row.id) ends below the start of row \(next.id)")
                }
                for row in rows {
                    guard let text = reading.texts[row.id]?.view, text.window != nil else { continue }
                    seen += 1
                    faults += try self.faults(in: text).map { "answer \(row.id): \($0)" }
                    if abs(text.frame.width - state.size.width) >= 1 {
                        faults.append("answer \(row.id) is \(text.frame.width) wide in \(state.size.width)")
                    }
                    if abs(text.frame.height - row.height) >= 1 {
                        faults.append("answer \(row.id) is \(text.frame.height) high in a row of \(row.height)")
                    }
                }
            }
            #expect(seen > 0)
            return faults
        }

        @Test func `answers use the width they have, however the chat changes its size`() async throws {
            shell.store.open(URL(string: "https://surf.example/")!, from: .keyboard)
            var chat = Chat(question: "Write a surf guide", at: .now)
            chats.put(chat)
            // Beside the page of this tab, so both change places in it.
            shell.openChat(chat.id, here: true, from: .keyboard)
            shell.tab?.isPanelOpen = true
            for question in ["And in winter?", "And at night?", "What else?", nil] {
                chat.apply(.text(Self.everything), at: .now)
                chat.finish(at: .now)
                if let question { chat.ask(question, at: .now) }
            }
            chats.put(chat)
            stage.arrange(nil)
            await window.rest()
            #expect(try faultsInView() == [])

            for round in 0..<10 {
                shell.showFullChat(from: .pointer)
                // Also in the middle of the movement, at another moment each time.
                if round.isMultiple(of: 2) { await window.rest() } else { await wait(round * 25) }
                #expect(shell.view == .chat)
                #expect(try faultsInView() == [], "full chat, round \(round)")
                shell.showPage(from: .pointer)
                if round.isMultiple(of: 3) { await window.rest() } else { await wait(round * 20) }
                #expect(shell.view == .page)
                #expect(try faultsInView() == [], "panel, round \(round)")
            }
            await window.rest()
            #expect(try faultsInView() == [])

            for width in stride(from: 340, through: 520, by: 22.5) {
                shell.resizePanel(to: width)
                await wait(12)
                #expect(try faultsInView() == [], "dragged to \(width)")
            }
            shell.finishPanel(at: 348)
            await window.rest()
            #expect(try faultsInView() == [])

            shell.showFullChat(from: .pointer)
            for width in [700, 900, 640, 1200] {
                window.setContentSize(CGSize(width: width, height: 800))
                await wait(15)
                #expect(try faultsInView() == [], "a window of \(width)")
            }

            chat.ask("Once more", at: .now)
            chats.put(chat)
            var isFull = true, rest = Substring(Self.everything), count = 0
            while !rest.isEmpty {
                chat.apply(.text(String(rest.prefix(19))), at: .now)
                chats.put(chat)
                rest = rest.dropFirst(19)
                count += 1
                if count.isMultiple(of: 4) {
                    if isFull { shell.showPage(from: .pointer) } else { shell.showFullChat(from: .pointer) }
                    isFull.toggle()
                }
                await wait(15)
                #expect(try faultsInView() == [], "while it is written, part \(count)")
            }
            chat.finish(at: .now)
            chats.put(chat)
            await window.rest()
            #expect(try faultsInView() == [])
        }

        // MARK: What AI does right now

        /// The line about the work and the words above it, in the newest turn. Nil when the line is not there.
        private func workLine() -> (top: CGFloat, wordsEnd: CGFloat)? {
            guard let chat = shell.shownChat, chat.showsWork, let turn = chat.turns.last else { return nil }
            let rows = reading.geometry(of: turn.id).now.rows
            guard let line = rows.first(where: { $0.id == RowID.work }) else { return nil }
            return (line.y, rows.filter { $0.id >= 0 }.map { $0.y + $0.height }.max() ?? 0)
        }

        @Test(arguments: Place.allCases) func `the line about the work stands in the chat below its last words`(place: Place)
            async throws
        {
            var chat = try await begin(place)
            try await until("the line") { workLine() != nil }
            await window.rest()
            var line = try #require(workLine())
            #expect(line.top == line.wordsEnd + TurnLayout.spacing)
            let begins = line.top
            chat.apply(.text("The wind makes them.\n\n"), at: .now)
            chats.put(chat)
            #expect(shell.shownChat?.showsWork == false, "it is gone with the first word")
            await window.rest()
            let turn = try #require(shell.shownChat?.turns.last), answer = try #require(turn.entries.last)
            #expect(reading.geometry(of: turn.id).row(answer.id)?.y == begins, "the answer begins where the line stood")
            chat.apply(.step(.read, "Tides", on: URL(string: "https://tide.example/")!), at: .now)
            chats.put(chat)
            #expect(shell.shownChat?.showsWork == false, "work this short shows no sign")
            try await until("the line again") { workLine() != nil }
            await window.rest()
            line = try #require(workLine())
            #expect(line.top == line.wordsEnd + TurnLayout.spacing)
        }

        @Test func `the line stays while many short steps change its words`() async throws {
            var chat = try await begin(.panel)
            try await until("the line") { shell.shownChat?.showsWork == true }
            var words: Set<String> = []
            for index in 0..<30 {
                chat.apply(.step(.read, "Page \(index)", on: URL(string: "https://site\(index).example/")!), at: .now)
                chats.put(chat)
                await wait(25)
                #expect(shell.shownChat?.showsWork == true)
                words.insert(shell.shownChat?.work.words ?? "")
                chat.apply(.finished, at: .now)
                chats.put(chat)
                #expect(shell.shownChat?.showsWork == true)
            }
            #expect(words.count > 1)
        }

        @Test func `text that is behind the input counts as more to read`() async throws {
            var chat = try await begin(.full)
            for _ in 0..<60 where !reading.hasMore {
                chat.apply(.text("Paddle out along the channel.\n\n"), at: .now)
                chats.put(chat)
                await window.rest()
            }
            func end() throws -> CGFloat {
                let turn = try #require(shell.shownChat?.turns.last), mark = try #require(reading.marks[turn.id]?.view)
                return mark.convert(CGPoint(x: 0, y: reading.geometry(of: turn.id).now.end), to: stage).y
            }
            let free = stage.layout.input(height: shell.inputHeight).minY
            #expect(reading.hasMore)
            #expect(try end() < free + 60, "the arrow comes as soon as words go below the input")
            reading.goToNewest()
            await window.rest()
            #expect(try end() <= free - ChatEdge.fade, "the newest words are above the input")
        }

        @Test(arguments: Place.allCases, [NSAppearance.Name.aqua, .darkAqua])
        func `nothing of the chat shows behind the input or below it, and the text goes on beside the arrow`(
            _ place: Place, _ look: NSAppearance.Name
        ) async throws {
            var chat = try await begin(place)
            window.appearance = NSAppearance(named: look)
            chat.apply(.text(String(repeating: "Paddle out along the channel and wait past the break. ", count: 400)), at: .now)
            chat.finish(at: .now)
            chats.put(chat)
            await window.rest()
            let lists = reading.texts.values.compactMap { $0.view?.enclosingScrollView }
            let scroll = try #require(lists.first)
            func picture(_ y: CGFloat) async throws -> Film {
                scroll.contentView.scroll(to: CGPoint(x: 0, y: y))
                scroll.reflectScrolledClipView(scroll.contentView)
                await window.rest()
                #expect(reading.hasMore)
                return try #require(Film.now(of: window))
            }
            let one = try await picture(300), other = try await picture(309)
            let input = stage.layout.input(height: shell.inputHeight)
            func changed(_ part: CGRect) -> CGRect {
                one.area(in: part) { Film.difference(one.pictures[0].squares[$0], other.pictures[0].squares[$0]) > 0.02 }.frame
            }
            let below = CGRect(
                x: input.minX, y: input.minY, width: input.width, height: stage.bounds.maxY - input.minY)
            #expect(changed(below) == .null)
            // No strip: words up to the last few points, but not where the arrow is.
            let beside = CGRect(x: input.minX, y: input.minY - 40, width: input.width / 2 - 40, height: 30)
            #expect(changed(beside) != .null, "the text goes down to the input")
            let arrow = CGRect(x: input.midX - 10, y: input.minY - 35, width: 20, height: 20)
            #expect(changed(arrow) == .null, "nothing shines through the arrow")
            #expect(
                changed(CGRect(x: input.minX, y: input.minY - 200, width: input.width, height: 120)) != .null, "it does scroll")
        }

        // MARK: Keeping up

        @Test func `after the arrow it keeps up by half a page, until the person scrolls`() async throws {
            var chat = try await begin(.full)
            func say(_ count: Int) async {
                for _ in 0..<count {
                    chat.apply(.text("Paddle out along the channel and wait past the break.\n\n"), at: .now)
                    chats.put(chat)
                    await wait(6)
                }
            }
            await say(30)
            await window.rest()
            #expect(reading.hasMore && stage.transcriptOffset == 0)
            reading.goToNewest()
            await window.rest()
            #expect(!reading.hasMore && reading.follows)
            var offsets = [stage.transcriptOffset]
            for _ in 0..<40 {
                await say(1)
                if offsets.last != stage.transcriptOffset { offsets.append(stage.transcriptOffset) }
            }
            await window.rest()
            #expect(!reading.hasMore)
            let steps = zip(offsets.dropFirst(), offsets).map(-)
            #expect(!steps.isEmpty && steps.count < 8 && steps.allSatisfy { $0 > 150 }, "\(steps)")
            let scroll = try #require(reading.marks.values.compactMap(\.view).first?.enclosingScrollView)
            NotificationCenter.default.post(name: NSScrollView.willStartLiveScrollNotification, object: scroll)
            scroll.contentView.scroll(to: .zero)
            NotificationCenter.default.post(name: NSScrollView.didEndLiveScrollNotification, object: scroll)
            #expect(!reading.follows && reading.isScrolledBack)
            await say(5)
            await window.rest()
            #expect(stage.transcriptOffset == 0, "it stays where someone reads")
        }

        @Test func `a question of AI comes into view for who is at the newest text, and waits for all others`() async throws {
            var chat = try await begin(.full)
            for _ in 0..<13 { chat.apply(.text("Paddle out along the channel.\n\n"), at: .now) }
            chats.put(chat)
            await window.rest()
            #expect(!reading.hasMore)
            chat.request(ChatRequest(.question, "Which beach?", options: ["West", "South"]), at: .now)
            chats.put(chat)
            await window.rest()
            #expect(!reading.hasMore, "it is in view")

            var other = try await begin(.full)
            for _ in 0..<40 { other.apply(.text("Paddle out along the channel.\n\n"), at: .now) }
            chats.put(other)
            await window.rest()
            let before = stage.transcriptOffset
            other.request(ChatRequest(.question, "Which beach?", options: ["West", "South"]), at: .now)
            chats.put(other)
            await window.rest()
            #expect(reading.hasMore && stage.transcriptOffset == before && shell.shownChat?.status == "Needs you")
            reading.goToRequest()
            await window.rest()
            #expect(!reading.hasMore)
        }

        // MARK: Messages on their way

        /// The bubble with these words in the chat, on the stage.
        private func bubble(_ entry: Int) throws -> CGRect {
            let view = try #require(shell.flights.place(FlightKey(chat: shell.shownChat!.id, entry: entry)))
            return view.convert(view.bounds, to: stage)
        }

        @Test(arguments: [
            "Hi", "Which beach is calm in the afternoon, when the wind turns to the south and the tide is still low?",
        ]) func `a typed message leaves the input as one thing and lands where its bubble is`(text: String) async throws {
            for place in [Place.panel, .full] {
                var chat = try await begin(place)
                chat.finish(at: .now)
                chats.put(chat)
                await window.rest()
                shell.input?.text = text
                await window.rest()
                shell.submitInput()
                #expect(shell.input?.text == "", "the input is ready at once")
                #expect(shell.shownChat?.isRunning == true, "it was sent before anything moved")
                #expect(shell.flights.list.map(\.text) == [text])
                try await until("its place") { stage.deck.goals.first?.goal != nil }
                let flight = try #require(stage.deck.goals.first), entry = try #require(shell.shownChat?.lead)
                #expect(try flight.goal == bubble(entry))
                #expect(flight.goal?.size == flight.made, "it was laid out once: \(flight)")
                await window.rest()
                #expect(shell.flights.list.isEmpty && stage.deck.isEmpty)
            }
        }

        @Test func `a second message can go while the first is on its way`() async throws {
            var chat = try await begin(.full)
            chat.finish(at: .now)
            chats.put(chat)
            await window.rest()
            for text in ["The first", "And the second"] {
                shell.input?.text = text
                await window.settleInput()
                shell.submitInput()
            }
            #expect(shell.flights.list.map(\.text) == ["The first", "And the second"])
            // The second question goes to the top, so the first one leaves the view with its bubble.
            try await until("the second on its way") { stage.deck.goals.last?.goal != nil }
            #expect(shell.flights.list.map(\.text) == ["And the second"])
            let entry = try #require(shell.shownChat?.lead)
            #expect(try stage.deck.goals.last?.goal == bubble(entry))
            await window.rest()
            #expect(stage.deck.isEmpty && shell.flights.list.isEmpty)
            #expect(shell.shownChat?.turns.count == 3)
        }

        @Test func `a chosen answer leaves its card, and the question stays`() async throws {
            var chat = try await begin(.panel)
            chat.request(ChatRequest(.question, "Which beach?", options: ["West", "South"]), at: .now)
            chats.put(chat)
            await window.rest()
            let entry = try #require(chat.entries.last?.id)
            stage.sendChosen("South", from: CGRect(x: 30, y: 200, width: 60, height: 28), entry: entry)
            chat.answerRequest("South")
            chats.put(chat)
            try await until("its place") { stage.deck.goals.first?.goal != nil }
            #expect(try stage.deck.goals.first?.goal == bubble(entry))
            await window.rest()
            #expect(stage.deck.isEmpty)
            #expect(shell.shownChat?.lead == entry && shell.shownChat?.entries.last?.isAnswered == true)
        }

        @Test func `a long text and Reduce Motion only fade`() async throws {
            var chat = try await begin(.full)
            chat.finish(at: .now)
            chats.put(chat)
            shell.input?.text = String(repeating: "A long text that goes on. ", count: 24)
            await window.settleInput()
            shell.submitInput()
            #expect(shell.flights.list.isEmpty)
            shell.motion.override(.reduced)
            shell.input?.text = "Short"
            await window.settleInput()
            shell.submitInput()
            #expect(shell.flights.list.isEmpty && shell.shownChat?.isRunning == true)
        }

        // MARK: Switching

        @Test func `two tabs with the same chat keep the same view, and a chat comes back where it was left`() async throws {
            var chat = try await begin(.panel)
            let first = try #require(shell.store.activeID)
            await write(&chat)
            reading.goToNewest()
            await window.rest()
            let view = try #require(reading.marks.values.compactMap(\.view).first?.enclosingScrollView)
            let second = shell.store.open(URL(string: "https://reef.example/")!, activate: false, from: .keyboard)
            chats.attach(first, to: chat.id)
            chats.attach(second, to: chat.id)
            shell.store.models[second]?.isPanelOpen = true
            await window.rest()
            let before = places(), offset = stage.transcriptOffset
            shell.store.select(second, from: .keyboard)
            await window.rest()
            #expect(shell.shownChat?.id == chat.id)
            #expect(places() == before && stage.transcriptOffset == offset)
            #expect(reading.marks.values.compactMap(\.view).first?.enclosingScrollView === view, "it was not built again")

            let other = Chat(question: "Something else", at: .now)
            chats.put(other)
            shell.openChat(other.id, from: .keyboard)
            await window.rest()
            #expect(shell.shownChat?.id == other.id)
            shell.openChat(chat.id, from: .keyboard)
            await window.rest()
            #expect(shell.shownChat?.id == chat.id)
            let after = places()
            for (name, y) in before where name.hasPrefix("line") {
                if let now = after[name] { #expect(abs(now - y) < 0.01, "\(name)") }
            }
        }
    }
}

extension BrowserWindow {
    /// The input follows its model a moment later.
    fileprivate func settleInput() async { try? await Task.sleep(for: .milliseconds(30)) }
}
