import AppKit
import PictureMaths
import NuaCore
import NuaEngine
import Testing

@testable import Nua

/// Films from one tab to another: what is there at once, and what must not be seen on the way.
extension AppTests {
    @Suite struct SwitchFilmTests: MotionRoom {
        let shell: ShellModel
        let window: BrowserWindow

        init() {
            (shell, window) = Self.room()
            shell.motion.slowness = Film.slowness
        }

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

        @Test func `an unfinished picture at the end of a film is known, and a late change is none`() {
            let maths = PictureMaths(columns: 6, rows: 4, square: 8), calm = [SIMD4<Float>](repeating: [1, 1, 1, 1], count: 24)
            var other = calm
            for column in 0..<6 { other[18 + column] = [0, 0, 0, 1] }
            #expect(maths.endsWithBadPicture([calm, calm, other], later: calm))
            #expect(!maths.endsWithBadPicture([calm, calm, other], later: other))
            #expect(!maths.endsWithBadPicture([calm, other, calm], later: calm))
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
    }
}
