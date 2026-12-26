import AppKit
import PictureMaths
import SelancarCore
import SelancarEngine
import SelancarWebKit
import Testing

@testable import Selancar

/// Every movement of the window, judged by pictures of it. They are taken as quickly as the Mac can, so nothing else runs
/// beside these.
extension AppTests {
    @Suite struct MotionFilmTests: MotionRoom {
        let shell: ShellModel
        let window: BrowserWindow

        init() {
            (shell, window) = Self.room()
            shell.motion.slowness = Film.slowness
        }

        // MARK: Nothing flashes

        /// Nothing gets darker or lighter than it was before and will be after. And since the window server can draw a moment just
        /// before an animation begins, about once in twenty times, each one shows its beginning then and not its end.
        @Test(arguments: TabLayout.allCases) func `no movement flashes`(
            _ tabs: TabLayout
        ) async throws {
            shell.look.set(tabs)
            let others = [await page("bay"), await page("cove")]
            await pageAndChat()
            var moving = 0
            func look(_ name: String, _ move: () -> Void) async throws {
                let film = try await Film.take(of: window, seconds: 0.45) {
                    move()
                    for (owner, animation) in animations() {
                        moving += 1
                        #expect(animation.fillMode == .backwards || animation.fillMode == .both, "\(name): \(owner)")
                    }
                }
                #expect(film.pictures.count > 12, "\(name)")
                expectNoFlash(film, tabGlides: tabs == .horizontal && name == "\(Move.newTab), back", name)
                await window.rest()
            }
            for move in Move.allCases {
                try await look("\(move)") { move.there(shell, others) }
                try await look("\(move), back") { move.back(shell) }
            }
            shell.openSideBySide(others, from: .keyboard)
            await window.rest()
            try await look("a page of two closes") { shell.closeTabs([others[1]], from: .pointer) }
            #expect(moving > 40)
        }

        /// When the open tab on top closes, the one that is open then glides to its place, light over a dark row. It passes
        /// where it was dark before and will be dark again, and that is no flash. What has to be true there: at each moment
        /// one tab is open.
        private func expectNoFlash(
            _ film: Film, tabGlides: Bool, _ name: String, at place: SourceLocation = #_sourceLocation
        ) {
            let row = CGRect(x: 0, y: 0, width: window.frame.width, height: ShellLayout.tabRow)
            let flashes = film.coarse(5).flashes(without: tabGlides ? [row] : [], tolerance: 0.25)
            #expect(flashes == [], "\(name)", sourceLocation: place)
            if tabGlides { #expect(film.withoutOpenTab == [], "\(name)", sourceLocation: place) }
        }

        /// What moves inside a surface: the rows of the list, notices and cards on the page.
        @Test(arguments: TabLayout.allCases) func `rows, notices and cards come and go without a flash`(
            _ tabs: TabLayout
        ) async throws {
            shell.look.set(tabs)
            var ids: [TabID] = []
            for name in ["bay", "cove", "dune", "mole", "pier"] { ids.append(await page(name)) }
            let group = [ids[1], ids[2]]
            let steps: [(String, () -> Void)] = [
                ("a tab opens", { _ = store.open(URL(string: "https://a.example/new")!, from: .pointer) }),
                ("it closes", { store.close(store.activeID!, from: .pointer) }),
                ("a tab is pinned", { store.setPinned(true, [ids[0]], from: .pointer) }),
                ("it goes back", { store.setPinned(false, [ids[0]], from: .pointer) }),
                ("tabs become a group", { store.arrange { $0.group(group, name: "Sea") } }),
                ("the group folds", { shell.perform(.foldGroup, from: .pointer) }),
                ("the group opens", { shell.perform(.foldGroup, from: .pointer) }),
                ("the group goes", { shell.perform(.ungroupTabs, from: .pointer) }),
                (
                    "tabs go to Earlier",
                    { store.arrange { $0.sweep(olderThan: 60, now: .now + 3600, keeping: Set(ids.prefix(3))) } }
                ),
                ("Earlier opens", { store.toggleEarlier(from: .pointer) }),
                ("Earlier closes", { store.toggleEarlier(from: .pointer) }),
                ("a notice", { shell.notify(Notice(text: "Copied")) }),
                ("another notice", { shell.notify(Notice(text: "Saved to Downloads")) }),
                ("a site asks", { Task { _ = await shell.ask(store.activeID!, [.camera], "a.example") } }),
                ("it is answered", { shell.question.map { shell.answer($0, false) } }),
            ]
            for (name, step) in steps {
                if name.contains("group") { store.select(group[0], from: .keyboard) }
                await window.rest()
                let fine = try await Film.take(of: window, seconds: 0.5, step)
                #expect(fine.pictures.count > 12, "\(name)")
                let (before, after) = try (#require(fine.pictures.first), #require(fine.pictures.last))
                let changed = fine.area { Film.difference(before.squares[$0], after.squares[$0]) > 0.02 }
                #expect(changed.count > 2, "\(name): something happened")
                expectNoFlash(fine, tabGlides: tabs == .horizontal && name == "it closes", name)
                #expect(tabs == .vertical || fine.withoutOpenTab == [], "\(name)")
            }
        }

        /// Pages as they are out there, in the system's engine. A page that changes its size shows only what it showed before
        /// or shows afterwards.
        @Test(arguments: ["fixed", "centered", "wide", "dark", "typing"])
        func `a real page changes its size without a flash`(_ kind: String) async throws {
            let (shell, window) = testWindow(engine: WebKitEngine())
            defer { window.close() }
            shell.motion.override(.full)
            shell.ai.set(.all)
            let id = shell.store.open(PretendAI.shared.pages.appending(path: "tall"), from: .keyboard)
            try await until("the page") { shell.store.models[id]?.page?.engine.state.isLoading == false }
            let page = try #require(shell.store.models[id]?.page?.engine as? any PageActions)
            let style =
                switch kind {
                case "fixed": "header { position: fixed; top: 0; left: 0; right: 0; height: 56px; background: #246 }"
                case "centered": "main { width: 480px; margin: 0 auto; background: #dde }"
                case "wide": "main { width: 1700px; background: linear-gradient(90deg, #cde, #89a) }"
                case "dark": "body { background: #111; color: #ddd }"
                default: "textarea { width: 60%; height: 300px }"
                }
            _ = try await page.run(
                """
                document.head.innerHTML = `<style>body { margin: 0; font: 16px sans-serif } ${style}</style>`;
                const words = i => `Wave ${i} breaks on the reef. `.repeat(14);
                document.body.innerHTML = `<header></header><main><textarea>Tide</textarea>`
                    + Array.from({ length: 90 }, (_, i) => `<p>${words(i)}</p>`).join('') + `</main>`;
                if (style.includes('textarea')) document.querySelector('textarea').focus(); else scrollTo(0, 700);
                return '';
                """, ["style": style])
            await window.rest()
            for _ in 0..<2 {
                for (name, move) in [
                    ("panel", { shell.toggleAssistant(from: .pointer) }), ("sidebar", { shell.toggleSidebar(from: .pointer) }),
                ] {
                    let film = try await Film.take(of: window, seconds: 0.7, move).coarse(5)
                    #expect(film.pictures.count > 12)
                    // With the sidebar the white margin beside a centered text glides past, which is no flash.
                    if kind != "centered" || name == "panel" {
                        #expect(film.flashes(tolerance: 0.25) == [], "\(kind), \(name)")
                    }
                    await window.rest()
                }
            }
        }

        /// Pressed again halfway, everything goes back from where it is.
        @Test func `every movement can be turned around on its way`() async throws {
            shell.look.set(.right)
            let others = [await page("bay"), await page("cove")]
            await pageAndChat()
            /// Where each surface is on the screen now.
            func places() -> [ObjectIdentifier: CGRect] {
                CATransaction.flush()
                let shown = window.stage.subviews.filter { !$0.isHidden && $0.alphaValue > 0 }
                return Dictionary(
                    uniqueKeysWithValues: shown.compactMap { view in
                        view.layer?.presentation().map { (ObjectIdentifier(view), $0.frame) }
                    })
            }
            /// What is on its way. The toolbar and the line to pull have their new place at once, as the page has.
            func onTheirWay() -> Set<ObjectIdentifier> {
                Set(
                    window.stage.subviews.filter {
                        $0.layer?.animationKeys()?.contains { $0.hasPrefix("selancar.") } == true
                    }.map(ObjectIdentifier.init))
            }
            for move in Move.allCases {
                let start = layout
                move.there(shell, others)
                try await Task.sleep(for: .milliseconds(80))
                let moving = onTheirWay(), looked = CACurrentMediaTime(), before = places()
                move.back(shell)
                let after = places(), passed = CACurrentMediaTime() - looked
                // Until it is turned around it goes on, and a slow Mac takes a while for that: a surface makes a twelfth of its
                // way in 7 ms at most. The 60 points below are one picture more, because where it was can be as old as that.
                let onItsWay = 400 * passed * 12
                for (view, now) in after where moving.contains(view) {
                    guard let old = before[view] else { continue }
                    let jump = max(abs(now.midX - old.midX), abs(now.midY - old.midY))
                    // Another tab is simply there, see below.
                    #expect(jump < 60 + onItsWay || move == .newTab, "\(move), \(passed) s: \(old) to \(now)")
                }
                await window.rest()
                // Without the new page or the pages beside each other, another one can be in view.
                #expect(layout == start || move == .split || move == .newTab, "\(move)")
                func running() -> [String] {
                    animations().filter { $1.repeatCount > 0 || $1.beginTime + $1.duration > CACurrentMediaTime() }.map(\.name)
                }
                try await until("nothing to move after \(move)", sees: running) { running().isEmpty }
            }
        }

        // MARK: The sidebar and the panel beside a page, a new tab and a full chat

        /// The owner on 2026-12-25: "it has some black or empty space about page since page is instantly resized but the task
        /// still animated". The ground of the window is one loud color here, and is never seen but in the thin gaps.
        @Test(arguments: [NSAppearance.Name.aqua, .darkAqua], ["a page", "a new tab", "a full chat"])
        func `no bare ground is seen while the sidebar or the panel opens and closes`(
            _ look: NSAppearance.Name, _ beside: String
        ) async throws {
            window.appearance = NSAppearance(named: look)
            shell.look.set(.vertical)
            switch beside {
            case "a page": _ = await page("reef")
            case "a new tab": _ = store.openNewTab(from: .keyboard)
            default:
                await pageAndChat()
                shell.showFullChat(from: .keyboard)
            }
            await window.rest()
            let stage = window.stage, loud = NSView(frame: stage.bounds)
            loud.wantsLayer = true
            loud.layer?.backgroundColor = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1).cgColor
            stage.addSubview(loud)
            CATransaction.flush()
            try await Task.sleep(for: .milliseconds(60))
            let covered = try #require(Film.now(of: window)), ground = covered.pictures[0].squares[covered.columns * 50 + 70]
            stage.addSubview(loud, positioned: .below, relativeTo: stage.oldSheet)
            await window.rest()

            // Not the outermost squares: where a thin gap meets the edge of the window, one square is all ground, also at rest.
            let inside = stage.bounds.insetBy(dx: 0, dy: 16)
            func bare(_ film: Film) -> [String] {
                film.pictures.enumerated().compactMap { index, picture in
                    let seen = film.area(in: inside) { Film.difference(picture.squares[$0], ground) < 0.1 }
                    guard seen.count > 0 else { return nil }
                    // Also what was before and after it, because it is mostly a single one.
                    film.pictures[max(0, index - 2)..<min(index + 3, film.pictures.count)].forEach(film.keep)
                    return "\(Int(picture.time * 1000)) ms: \(seen.count) squares in \(seen.frame)"
                }
            }
            let list = { shell.isListOpen ? shell.closeList(from: .pointer) : shell.openList(from: .pointer) }
            let sidebar = { shell.toggleSidebar(from: .pointer) }
            for (name, move) in [("the list", list), ("the sidebar", sidebar)] {
                for way in ["there", "back"] {
                    let film = try await Film.take(of: window, seconds: 0.5) { move() }
                    #expect(film.pictures.count > 12)
                    #expect(bare(film) == [], "\(name), \(way), beside \(beside)")
                    await window.rest()
                }
                let film = try await Film.take(of: window, seconds: 0.7) {
                    for pause in [30, 60, 20, 90, 45, 0] {
                        move()
                        try await Task.sleep(for: .milliseconds(pause) * shell.motion.slowness)
                    }
                }
                #expect(bare(film) == [], "\(name), quickly, beside \(beside)")
                await window.rest()
                try await until("the old picture to go") { stage.oldSheet.isHidden }
            }
        }

        @Test func `the old picture of the page stays until the panel is over it`() async throws {
            let id = await page("reef")
            shell.toggleAssistant(from: .pointer)
            try await until("the old picture") { window.stage.oldSheet.pictured == [id] }
            await window.rest()
            #expect(window.stage.oldSheet.isHidden && window.stage.oldSheet.pictured.isEmpty)
        }

        /// The logo and the input go together, one way, from where they were.
        @Test func `a new tab makes room for the list without a jump`() async throws {
            _ = store.openNewTab(from: .keyboard)
            await window.rest()
            let stage = window.stage, logo = try #require(all(LogoLayerView.self).first)
            func middles() -> (logo: CGFloat, input: CGFloat)? {
                guard let whole = stage.layer?.presentation(), let layer = logo.layer?.presentation() else { return nil }
                return (whole.convert(layer.bounds, from: layer).midX, stage.input.frameOnScreen.midX)
            }
            for opens in [true, false] {
                CATransaction.flush()
                let before = try #require(middles())
                if opens { shell.openList(from: .pointer) } else { shell.closeList(from: .pointer) }
                var seen: [(logo: CGFloat, input: CGFloat)] = []
                let start = ContinuousClock.now
                while start.duration(to: .now) < .milliseconds(240) {
                    CATransaction.flush()
                    if let now = middles() { seen.append(now) }
                    try await Task.sleep(for: .milliseconds(8))
                }
                await window.rest()
                #expect(seen.allSatisfy { abs($0.logo - $0.input) < 1 }, "they go together")
                let way = seen.map(\.input), end = layout.input(height: shell.inputHeight).midX
                #expect(way.contains { abs($0 - before.input) > 5 && abs($0 - end) > 5 }, "they are on their way")
                #expect(way == (opens ? way.sorted(by: >) : way.sorted()), "one way, and no bounce")
            }
        }

        // MARK: Between a page and the full chat

        /// How far things are from the window's left side, at many moments of a movement.
        private func watch(_ move: () -> Void) async -> [[String: CGRect]] {
            var seen: [[String: CGRect]] = []
            move()
            let start = ContinuousClock.now
            while start.duration(to: .now) < .milliseconds(240) * shell.motion.slowness {
                CATransaction.flush()
                seen.append(window.stage.framesOnScreen)
                try? await Task.sleep(for: .milliseconds(8))
            }
            return seen
        }

        /// The person said that everything moved at once in different directions. Now the page stays, the edge goes one way, and
        /// the input goes with it.
        @Test(arguments: TabLayout.allCases) func `between a page and the full chat only the edge moves`(
            _ tabs: TabLayout
        ) async throws {
            shell.look.set(tabs)
            await pageAndChat()
            // So that a slow Mac also sees many moments of it.
            shell.motion.isSlow = true
            let page = window.stage.pages.frameOnScreenOfActive, layouts = PageHostView.layoutCount
            let panel = layout.assistantPanel, host = host
            for isFull in [true, false] {
                let seen = await watch { isFull ? shell.showFullChat(from: .pointer) : shell.showPage(from: .pointer) }
                #expect(seen.count > 8)
                var last: CGFloat = isFull ? .infinity : -.infinity
                for now in seen {
                    let chat = try #require(now["chat"]), input = try #require(now["input"])
                    #expect(now["page"] == page, "the page stands still")
                    #expect(!host.isHidden)
                    #expect(isFull ? chat.minX <= last + 0.5 : chat.minX >= last - 0.5, "one way, and no bounce")
                    #expect(abs(chat.maxX - panel.maxX) < 1, "only its left edge moves")
                    #expect(input.minX >= chat.minX, "the input is on the chat")
                    last = chat.minX
                }
                #expect(seen.contains { ($0["chat"]?.minX ?? 0) > page.minX + 20 && ($0["chat"]?.minX ?? 0) < panel.minX - 20 })
                await window.rest()
                #expect(host.isHidden == isFull)
            }
            #expect(PageHostView.layoutCount == layouts, "the page is never laid out for it")
        }

        @Test func `by keyboard the full chat and the page are there at once`() async throws {
            await pageAndChat()
            for isFull in [true, false] {
                if isFull { shell.showFullChat(from: .keyboard) } else { shell.showPage(from: .keyboard) }
                CATransaction.flush()
                #expect(window.stage.framesOnScreen["chat"] == layout.chat())
                #expect(!animations().contains { $0.animation is CASpringAnimation })
            }
        }

        /// In light and in dark, back and forth, and turned around on its way.
        @Test(arguments: [NSAppearance.Name.aqua, .darkAqua], TabLayout.allCases)
        func `nothing flashes between a page and the full chat`(_ look: NSAppearance.Name, _ tabs: TabLayout) async throws {
            window.appearance = NSAppearance(named: look)
            shell.look.set(tabs)
            await pageAndChat()
            for (name, move) in [
                ("to the chat", { shell.showFullChat(from: .pointer) }), ("to the page", { shell.showPage(from: .pointer) }),
            ] {
                let film = try await Film.take(of: window, seconds: 0.6, move).coarse(5)
                #expect(film.pictures.count > 12)
                // The chat is a sheet that is pulled over the page. The old words go and then the new ones come, so nothing is
                // lighter or darker than the page, the chat, and the sheet without words, as it is beside them.
                let chat = try #require(name == "to the chat" ? film.pictures.last : film.pictures.first)
                let beside = Int(layout.chat().minX / film.square) + 1, middle = film.rows / 2 * film.columns
                #expect(film.flashes(over: chat.squares[middle + beside], tolerance: 0.12) == [], "\(name)")
                await window.rest()
            }
            shell.showFullChat(from: .pointer)
            try await Task.sleep(for: .milliseconds(70) * shell.motion.slowness)
            let before = try #require(window.stage.framesOnScreen["chat"])
            // While the way back is worked out it still goes on. It never begins again from the panel or from the end.
            let back = await watch { shell.showPage(from: .pointer) }.compactMap { $0["chat"]?.minX }
            let turn = try #require(back.first)
            #expect(
                turn < before.minX + 1 && turn > window.stage.pages.frameOnScreenOfActive.minX - 1, "it turns around where it is")
            // Until the way back is worked out it goes on, for a moment.
            let turned = try #require(back.min().flatMap(back.firstIndex))
            #expect(turned < 4, "it turns around at once")
            let way = back[turned...]
            #expect(zip(way, way.dropFirst()).allSatisfy { $1 >= $0 - 0.5 }, "and goes one way: \(way)")
            await window.rest()
            #expect(window.stage.framesOnScreen["chat"] == layout.assistantPanel)
        }

        // MARK: Switching

        @Test(arguments: TabLayout.allCases) func `another tab is there at once`(_ layout: TabLayout) async throws {
            shell.look.set(layout)
            // The color of the page comes with the page, see the next one.
            shell.look.setTakesPageColor(false)
            let same = chat("Alpha")
            var tabs: [String: TabID] = [:]
            let beside = await page("mole")
            tabs["split"] = await page("pier")
            shell.openSideBySide([beside, tabs["split"]!], from: .keyboard)
            await window.rest()
            for (name, chat) in [("reef", same), ("bay", same), ("cove", chat("Beta"))] {
                tabs[name] = await page(name)
                await open(chat)
            }
            tabs["dune"] = await page("dune")
            tabs["list"] = await page("wave")
            shell.openList(from: .keyboard)
            tabs["full"] = store.openNewTab(from: .keyboard)
            shell.openChat(chat("Gamma").id, from: .keyboard)
            await window.rest()
            tabs["new"] = store.openNewTab(from: .keyboard)
            await window.rest()
            let sleeper = await page("shoal")
            tabs["asleep"] = sleeper
            store.select(tabs["reef"]!, from: .keyboard)
            await window.rest()

            for to in [
                "asleep", "full", "asleep", "reef", "bay", "cove", "split", "dune", "full", "reef", "new", "list", "cove", "full",
                "new", "dune", "bay",
            ] {
                if to == "asleep" { #expect(await store.sleep([sleeper]).count == 1) }
                let before = self.layout.view == .page ? self.layout.page : .null
                let height = window.stage.bounds.height
                let bars = all(NSScroller.self).map { $0.convert($0.bounds, to: nil) }.map {
                    CGRect(x: $0.minX, y: height - $0.maxY, width: $0.width, height: $0.height).insetBy(dx: -12, dy: -12)
                }
                let film = try await Film.take(of: window, seconds: 0.25) { store.select(tabs[to]!, from: .pointer) }
                // The old page stays until the new one is drawn. The background in the list is there with the first picture.
                // And a scroll bar fades as macOS wants it.
                let hidden = [before, self.layout.view == .page ? self.layout.page : .null] + bars
                #expect(film.between(without: hidden.map { $0.insetBy(dx: -8, dy: -8) }) == [], "to \(to)")
                await window.rest()
            }
        }

        /// Somebody may move the window with the hand while it is filmed. macOS then takes a picture of where it was.
        @Test func `a picture that misses a part of the window is known`() {
            let maths = PictureMaths(columns: 6, rows: 4, square: 8), full = [SIMD4<Float>](repeating: [1, 1, 1, 1], count: 24)
            #expect(maths.isWhole(full))
            var moved = full
            for row in 0..<4 { moved[row * 6 + 5] = .zero }
            #expect(!maths.isWhole(moved))
        }

        /// The toolbar, and the open tab on top, have the color of the page below them until the next page is drawn. The one of
        /// the theme never shows in between, also when a page is seen for the first time.
        @Test(arguments: TabLayout.allCases) func `the bar goes from the color of one page to the next`(
            _ layout: TabLayout
        ) async throws {
            // Light pages in a dark window: the theme would be seen.
            window.appearance = NSAppearance(named: .darkAqua)
            shell.look.set(layout)
            let reef = await page("reef"), bay = await page("bay"), sleeper = await page("shoal")
            try await until("its color") { shell.toolbarTint != nil }
            store.select(reef, from: .keyboard)
            await window.rest()
            #expect(await store.sleep([sleeper]).count == 1)
            let steps: [(String, () -> Void)] = [
                ("another tab", { store.select(bay, from: .pointer) }),
                ("one that slept", { store.select(sleeper, from: .pointer) }),
                ("a new one", { _ = store.open(URL(string: "https://a.example/new")!, from: .pointer) }),
            ]
            let bar = CGRect(
                x: self.layout.page.minX, y: self.layout.page.minY - 34, width: self.layout.page.width, height: 28)
            for (name, step) in steps {
                let film = try await Film.take(of: window, seconds: 0.45, step)
                #expect(film.flashes(in: bar, tolerance: 0.25) == [], "\(name)")
                await window.rest()
            }
        }

        /// The background of the chosen tab never travels, also from and to a tab that has one of its own.
        @Test(arguments: TabLayout.allCases) func `a pinned tab keeps its background when it is chosen`(
            _ layout: TabLayout
        ) async throws {
            shell.look.set(layout)
            shell.look.setTakesPageColor(false)
            var tabs: [TabID] = []
            for name in ["mole", "pier", "reef", "bay", "cove", "wave"] { tabs.append(await page(name)) }
            for id in tabs.prefix(2) { store.arrange { $0.setPinned(true, id) } }
            await window.rest()
            let frames = TabArea.arrangement(for: shell).frames(store.outline).tabs, list = window.stage.tabs.frame
            func place(_ id: TabID) throws -> CGRect { try #require(frames[id]).offsetBy(dx: list.minX, dy: list.minY) }
            let (first, second, near, far) = (tabs[0], tabs[1], tabs[2], tabs[5])
            for (from, to) in [(far, first), (first, second), (second, far), (near, second), (first, near)] {
                store.select(from, from: .keyboard)
                await window.rest()
                let film = try await Film.take(of: window, seconds: 0.5) { store.select(to, from: .pointer) }
                #expect(film.between(in: list) == [], "\(layout), there at once")
                for id in [from, to] {
                    #expect(film.flashes(in: try place(id)) == [], "\(layout), only from one color to the other")
                }
                // By keyboard it is there at once, and looks the same.
                let clicked = try #require(Film.now(of: window))
                store.select(from, from: .keyboard)
                await window.rest()
                let quick = try await Film.take(of: window, seconds: 0.3) { store.select(to, from: .keyboard) }
                #expect(quick.between(in: list) == [], "\(layout), by keyboard")
                await window.rest()
                let typed = try #require(Film.now(of: window))
                let other = clicked.area(in: list) {
                    Film.difference(clicked.pictures[0].squares[$0], typed.pictures[0].squares[$0]) > 0.04
                }
                #expect(other.count == 0, "\(layout)")
            }

            // Quickly between all of them: one is chosen in the end, and nothing is left behind.
            for id in [first, near, second, far, first, second, near, first] {
                store.select(id, from: .pointer)
                try await Task.sleep(for: .milliseconds(40))
            }
            await window.rest()
            let quick = try #require(Film.now(of: window))
            store.select(near, from: .keyboard)
            store.select(first, from: .keyboard)
            await window.rest()
            let calm = try #require(Film.now(of: window))
            let left = quick.area(in: list) {
                Film.difference(quick.pictures[0].squares[$0], calm.pictures[0].squares[$0]) > 0.04
            }
            #expect(left.count == 0, "\(layout)")
        }

        /// Pages stay in the window behind what covers them. The one that was not in view may not bridge to the next one.
        @Test(arguments: [0.03, 0.4]) func `a page that was covered is not seen on the way to another tab`(
            _ delay: Double
        ) async throws {
            try #require(shell.space.engine as? PaintedEngine).delay = delay
            var tabs: [String: TabID] = [:]
            tabs["reef"] = await page("reef")
            tabs["bay"] = await page("bay")
            shell.openSideBySide([await page("mole"), await page("pier")], from: .keyboard)
            tabs["split"] = store.activeID
            await window.rest()
            // Each covers a page of its own.
            var grounds: [(name: String, color: SIMD4<Float>)] = []
            for (name, hidden) in [("full", "isle"), ("other full", "shoal")] {
                tabs[name] = await page(hidden)
                // The margin of the page, where no word is.
                let picture = try #require(Film.now(of: window)), place = layout.page
                let index = Int(place.midY / 8) * picture.columns + Int((place.minX + 16) / 8)
                grounds.append((hidden, picture.pictures[0].squares[index]))
                await open(chat(name))
                shell.perform(.toggleFullChat, from: .keyboard)
                await window.rest()
                try #require(layout.view == .chat)
            }
            tabs["new"] = store.openNewTab(from: .keyboard)
            await window.rest()

            for covered in ["full", "other full"] {
                for to in ["reef", "split", "new", covered == "full" ? "other full" : "full"] {
                    for quick in [false, true] {
                        store.select(tabs[covered]!, from: .keyboard)
                        await window.rest()
                        let film = try await Film.take(of: window, seconds: 0.3) {
                            if quick { store.select(tabs["bay"]!, from: .keyboard) }
                            store.select(tabs[to]!, from: .pointer)
                        }
                        for (name, color) in grounds {
                            let seen = film.pictures.filter { picture in
                                picture.squares.count { Film.difference($0, color) < 0.02 } > 60
                            }
                            #expect(
                                seen.isEmpty,
                                "\(name) at \(seen.first?.time ?? 0) from \(covered) to \(to)\(quick ? ", quickly" : "")")
                        }
                    }
                }
            }
        }

        @Test func `another profile is there at once`() async throws {
            Preferences.useScratch()
            let center = WindowCenter()
            center.motion.override(.full)
            await center.start()
            let window = try #require(center.windows.first).window
            center.addProfile("Work")
            for number in [1, 0, 1, 0] {
                await window.rest()
                let film = try await Film.take(of: window, seconds: 0.25) {
                    window.shell.perform(BrowserCommand.profiles[number], from: .keyboard)
                }
                #expect(film.between() == [], "to \(number)")
            }
            await center.prepareToQuit()
            window.orderOut(nil)
            center.windows.forEach { $0.shell.shutDown() }
        }

        @Test func `setup opens into the window without a flash`() async throws {
            await pageAndChat()
            window.shell.space.search.choose(.duckDuckGo)
            window.showSetup()
            while let setup = window.setup, setup.step != .ready { setup.skip() }
            await window.rest()
            let film = try await Film.take(of: window, seconds: 0.6) { window.setup?.skip() }.coarse(5)
            #expect(window.setup == nil && film.pictures.count > 12)
            // The page inside grows out of the middle, so only what lies left of it can be compared.
            #expect(film.flashes(in: CGRect(x: 0, y: 0, width: 240, height: 800), tolerance: 0.35) == [])
        }
    }
}
