import AppKit
import SelancarCore
import SelancarEngine

/// Uses the real app to check that its web engine does what the shell needs:
///   Selancar --check-engine <report.json> --pages http://127.0.0.1:8124
/// Needs Tools/demo/server.py. Also saves a picture of a page next to the report.
final class EngineCheck {
    private struct Report: Codable {
        var engine: String
        var architecture: String
        var checks: [Check] = []
        var milliseconds: [String: Double] = [:]
        var megabytes: [String: Double] = [:]
        var notes: [String: String] = [:]
    }
    private struct Check: Codable {
        var name: String
        var isFine: Bool
        var detail: String
    }

    private static var running: EngineCheck?

    let shell: ShellModel
    let window: BrowserWindow
    let output: URL
    let pages: URL
    private var report: Report
    private var skipped = 0

    static func start(shell: ShellModel, window: BrowserWindow, output: URL, pages: URL) {
        let check = EngineCheck(shell: shell, window: window, output: output, pages: pages)
        running = check
        Task { await check.run() }
    }

    private init(shell: ShellModel, window: BrowserWindow, output: URL, pages: URL) {
        self.shell = shell
        self.window = window
        self.output = output
        self.pages = pages
        report = Report(engine: "\(type(of: shell.store.space.engine))", architecture: MotionBench.architecture)
    }

    func tell(_ what: String, _ words: String) { report.notes[what] = words }

    var store: BrowserStore { shell.store }
    var page: PageModel { store.activePage! }

    /// Leaves a hidden tab alone until Chromium's own Memory Saver unloads it, which takes two hours:
    ///   Selancar --watch-memory-saver <report.json>
    static func watchMemorySaver(shell: ShellModel, window: BrowserWindow, output: URL, pages: URL) {
        let check = EngineCheck(shell: shell, window: window, output: output, pages: pages)
        running = check
        Task { await check.watchMemorySaver() }
    }

    private func watchMemorySaver() async {
        store.space.engine.setMemorySaver(.maximum)
        // From another site than the page that stays, like most tabs: Chromium lets tabs of one site
        // share a process, and its memory then only comes back when the script engine cleans up.
        var heavy = URLComponents(url: pages.appending(path: "heavy"), resolvingAgainstBaseURL: false)!
        heavy.host = "localhost"
        let id = store.open(heavy.url!, from: .keyboard)
        let model = store.models[id]!.page!
        _ = await wait { !model.isLoading && model.title.hasPrefix("Heavy") }
        let start = CACurrentMediaTime()
        store.open(pages.appending(path: "page/1"), from: .keyboard)
        await pause(5)
        report.megabytes["all processes, tab awake"] = Self.memory().megabytes
        while !model.engine.state.isAsleep, CACurrentMediaTime() - start < 3 * 3600 { await pause(10) }
        let minutes = (CACurrentMediaTime() - start) / 60
        await pause(5)
        report.megabytes["all processes, tab asleep"] = Self.memory().megabytes
        check("Memory Saver unloads a tab by itself", model.engine.state.isAsleep, "after \(Int(minutes)) minutes")
        save()
        shell.windows?.quit()
    }

    private func run() async {
        let parts: [(String, () async -> Void)] = [
            ("loading", loading), ("history", history), ("everyday", everyday), ("files", files), ("calls", calls),
            ("video", video), ("pages", specialPages),
            ("passkeys", passkeys), ("data", siteData),
            ("failures", failures),
            ("warnings", warnings), ("proxy", proxy), ("hands", hands), ("offers", offers), ("media", media), ("codecs", codecs),
            ("solve", solve), ("several", several), ("picture", livePicture), ("drafts", drafts), ("shops", shops),
            ("cards", results), ("peek", peeks),
            ("links", links),
            ("translate", translate), ("macros", macroRuns), ("macrotasks", macroTasks), ("outside", outside),
            ("claude", claudeCode), ("signin", signInForAI), ("import", importSecrets), ("suggestions", suggestions),
            ("replay", replays), ("tools", developerTools),
            ("input", input),
            ("resizing", resizing),
            ("windows", windows), ("profiles", profiles), ("passwords", passwords), ("forms", forms), ("apple", apple),
            ("control", control),
            ("actions", actions),
            ("crash", crash),
            ("hidden", hiddenControl),
            ("sleeping", sleeping),
            ("tabs", manyTabs), ("tabrow", tabRow), ("extensions", tabExtension), ("blocker", adBlocker),
            ("blocking", blocking), ("clicks", clicks), ("clickcost", clickCost), ("realsites", realSites),
            ("panel", panelExtension),
            ("together", extensionsInWindow),
            ("bitwarden", bitwarden), ("language", language),
        ]
        // `--parts input,crash` runs only these, after the first page has loaded.
        let wanted = LaunchOptions.value(after: "--parts").map { ["loading"] + $0.split(separator: ",").map(String.init) }
        for (name, part) in parts where wanted?.contains(name) ?? true { await part() }
        save()
        shell.windows?.quit()
    }

    // MARK: Checks

    private func loading() async {
        let start = CACurrentMediaTime()
        store.open(pages.appending(path: "page/0"), from: .keyboard)
        let isLoaded = await wait { !self.page.isLoading && self.page.title == "Tide tables" }
        measure("first page", since: start)
        check("a page loads and has its title", isLoaded, page.title)
        check("the address is known", page.url?.path() == "/page/0", "\(page.url?.absoluteString ?? "none")")
        check("the site icon arrives", await wait { self.page.favicon != nil })
        // Behind a locked screen macOS never answers with a picture.
        if LaunchOptions.has("--without-picture") { return }
        let image = await page.engine.snapshot()
        await checkWindowShowsPage("the page is in the window")
        check("a picture of the page can be taken", image != nil, image.map { "\($0.width) x \($0.height)" } ?? "none")
        if let image, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
            try? png.write(to: output.deletingPathExtension().appendingPathExtension("png"))
        }
    }

    private func history() async {
        page.engine.load(pages.appending(path: "links"))
        _ = await wait { self.page.title == "Links" && !self.page.isLoading }
        check("a second page can go back", await wait { self.page.canGoBack && !self.page.canGoForward })
        page.engine.goBack()
        check("back", await wait { self.page.title == "Tide tables" && self.page.canGoForward }, page.title)
        page.engine.goForward()
        check("forward", await wait { self.page.title == "Links" }, page.title)
        page.engine.reload()
        let didStart = await wait(1) { self.page.isLoading }
        check("reload", await wait { !self.page.isLoading && self.page.title == "Links" }, "seen loading: \(didStart)")
        page.engine.load(pages.appending(path: "slow"))
        await pause(0.7)
        let wasLoading = page.isLoading
        let progress = page.progress
        page.engine.stopLoading()
        check("stop", await wait(1) { !self.page.isLoading } && wasLoading, "at \(progress)")
    }

    /// The page says whether its cookie came back.
    private func siteData() async {
        func visit() async -> String {
            await show("page/1")
            await show("cookie")
            return page.title
        }
        _ = await visit()
        check("a site finds its cookie again", await visit() == "Cookie yes", page.title)
        if let center = shell.windows {
            let other = center.openPrivate(from: shell.space)
            other.shell.store.open(pages.appending(path: "cookie"), from: .keyboard)
            let title = { other.shell.store.activePage?.title ?? "" }
            _ = await wait { title().hasPrefix("Cookie") }
            check("a private window does not have it", title() == "Cookie no", title())
            other.window.close()
            window.makeKeyAndOrderFront(nil)
        }
        await store.space.engine.clearData(ofSite: "example.com")
        check("clearing another site leaves it", await visit() == "Cookie yes", page.title)
        await store.space.engine.clearData(ofSite: "127.0.0.1")
        check("clearing this site deletes it", await visit() == "Cookie no", page.title)
        await clearingParts()
        await store.space.engine.clearData(since: nil)
        check("clearing everything deletes it too", await visit() == "Cookie no", page.title)
    }

    /// Its parts share a sign-in, so clearing one of them clears all, and the panel has to say that.
    private func clearingParts() async {
        // Only Chromium finds these made-up names on this Mac.
        guard store.space.engine.hasMemorySaver else { return }
        func visit(_ host: String) async -> String {
            var address = URLComponents(url: pages.appending(path: "cookie"), resolvingAgainstBaseURL: false)!
            address.host = host
            page.engine.load(address.url!)
            _ = await wait { !self.page.isLoading && self.page.url?.host() == host && self.page.title.hasPrefix("Cookie") }
            return page.title
        }
        for host in ["docs.waves.example", "mail.waves.example"] { _ = await visit(host) }
        let reach = await store.space.engine.reach(ofSite: "mail.waves.example")
        check("clearing names the whole site it reaches", reach == "waves.example", reach ?? "nothing")
        await store.space.engine.clearData(ofSite: "mail.waves.example")
        check("and its other parts are really cleared", await visit("docs.waves.example") == "Cookie no", page.title)
        await show("page/1")
    }

    private func failures() async {
        page.engine.load(URL(string: "http://127.0.0.1:1/")!)
        let hasFailed = await wait { if case .couldNotLoad = self.page.failure { true } else { false } }
        check("a page that cannot load says so", hasFailed, "\(page.failure.map { "\($0)" } ?? "none")")
        await show("page/2")
        check("the next page clears the failure", page.failure == nil && page.title == "Reef map", page.title)
    }

    /// The page writes what it received in its title.
    private func input() async {
        await show("typing")
        window.stage.focusPage()
        await pause(0.3)
        for (letter, code) in [("w", 13), ("a", 0), ("v", 9), ("e", 14)] { key(letter, UInt16(code)) }
        check(
            "typing reaches the page", await wait(2) { self.page.title.hasPrefix("wave|") },
            "\(page.title), keyboard: \(window.firstResponder.map { "\(type(of: $0))" } ?? "nobody")")
        let center = page.engine.view.convert(
            CGPoint(x: page.engine.view.bounds.midX, y: page.engine.view.bounds.midY), to: nil)
        for _ in 0..<10 {
            wheel(-30, at: center)
            await pause(0.016)
        }
        let hasScrolled = await wait(2) { !self.page.title.contains("|0|") }
        check("the wheel scrolls the page", hasScrolled, page.title)
        // While another app is in front, the first click only brings this window forward, as in any Mac app.
        let content = window.contentView?.bounds.size ?? .zero
        let sidebar = shell.layout(in: content).sidebar
        mouse(at: CGPoint(x: sidebar.midX, y: content.height - sidebar.maxY + 40))
        await pause(0.3)
        mouse(at: center)
        let wasInFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid()
        check(
            "a click reaches the page", await wait(2) { self.page.title.hasSuffix("|1") },
            "\(page.title), in front: \(wasInFront)")
        key("l", 37, .command)
        check("browser shortcuts come before the page", await wait(1) { self.shell.bar.isOpen })
        shell.closeBar(from: .keyboard)
    }

    private func resizing() async {
        await show("page/1")
        let old = window.frame
        var slowest = 0.0
        for width in [900.0, 1100, 1280] {
            let start = CACurrentMediaTime()
            window.setFrame(CGRect(origin: old.origin, size: CGSize(width: width, height: 760)), display: true)
            await pause(0.02)
            await page.engine.didRenderCurrentSize()
            slowest = max(slowest, CACurrentMediaTime() - start)
        }
        report.milliseconds["slowest page redraw after a resize"] = slowest * 1000
        check("the page redraws after a resize", slowest < 1, "\(Int(slowest * 1000)) ms")
        var pictures: [Double] = []
        for _ in 0..<5 {
            let start = CACurrentMediaTime()
            _ = await page.engine.snapshot()
            pictures.append(CACurrentMediaTime() - start)
        }
        report.milliseconds["slowest picture"] = pictures.max()! * 1000
        check("a picture is ready in time for a panel", pictures.max()! < 0.25, "\(Int(pictures.max()! * 1000)) ms")
        window.setFrame(old, display: true)
    }

    private func windows() async {
        await show("opener")
        let count = store.tabs.tabs.count
        window.stage.focusPage()
        mouse(at: page.engine.view.convert(CGPoint(x: 60, y: page.engine.view.bounds.height - 60), to: nil))
        mouse(at: page.engine.view.convert(CGPoint(x: 60, y: 60), to: nil))
        let hasOpened = await wait(3) { self.store.tabs.tabs.count == count + 1 }
        check(
            "a script opens a tab next to its page", hasOpened,
            "\(store.tabs.tabs.count - count) opened, \(store.tabs.tabs.compactMap { store.models[$0.id]?.page?.title })")
        check("the script can close it", await wait(5) { self.store.tabs.tabs.count == count })
    }

    private func control() async {
        await show("typing")
        guard let engine = page.engine as? any PageControl else {
            report.notes["page control"] = "This engine has none."
            return
        }
        engine.isControlled = true
        defer { engine.isControlled = false }
        do {
            let start = CACurrentMediaTime()
            let text = try await engine.read()
            measure("reading a page", since: start)
            report.notes["read"] = String(text.prefix(600))
            let content = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] ?? [:]
            let elements = content["elements"] as? [[String: Any]] ?? []
            check("a page can be read", (content["text"] as? String)?.contains("Paddle out") == true)
            check("its controls are listed", elements.count >= 2, "\(elements.count) found")
            try await engine.scroll(by: CGVector(dx: 0, dy: 400))
            check("a page can be scrolled", await wait(2) { !self.page.title.contains("|0|") }, page.title)
            let button = elements.first { ($0["label"] as? String) == "Count" }?["id"] as? Int
            check("the button is found", button != nil)
            if let button { try await engine.click(element: button) }
            check("a button can be clicked", await wait(2) { self.page.title.hasSuffix("|1") }, page.title)
        } catch {
            check("page control answers", false, "\(error)")
        }
    }

    private func crash() async {
        guard page.engine is any PageControl else { return }
        await show("page/3")
        page.engine.load(URL(string: "chrome://crash")!)
        check("a crashed page is reported", await wait { self.page.failure == .crashed })
        page.engine.load(pages.appending(path: "page/3"))
        let isBack = await wait { self.page.failure == nil && !self.page.isLoading && self.page.title == "Wind forecast" }
        check("and works again afterwards", isBack, page.title)
        await page.engine.didRenderCurrentSize()
        check("and draws again", await page.engine.snapshot() != nil)
        await checkWindowShowsPage("and is in the window again")
    }

    /// How many timers and frames the page at /clock gets in a second. It counts for half a second at
    /// a time, which is a rough number, so this is the middle one of nine.
    private static func rates(of page: PageModel) async -> (timers: Int, frames: Int) {
        var timers: [Int] = [], frames: [Int] = []
        for _ in 0..<9 {
            let says = page.title.components(separatedBy: "|")
            timers.append(says.count == 6 ? Int(says[3]) ?? 0 : 0)
            frames.append(says.count == 6 ? Int(says[4]) ?? 0 : 0)
            try? await Task.sleep(for: .milliseconds(500))
        }
        return (timers.sorted()[4], frames.sorted()[4])
    }

    /// Works on a tab that is not shown while a person types in another one. For AI in the background.
    private func hiddenControl() async {
        guard page.engine is any PageControl else { return }
        // The same page in view, to compare with.
        await show("clock")
        await pause(3)
        let normal = await Self.rates(of: page)
        report.notes["the same page in view"] = "\(normal.timers) timers and \(normal.frames) frames a second"
        await show("typing")
        let person = store.tabs.activeID!
        let personPage = page
        let id = store.open(pages.appending(path: "clock"), activate: false, from: .keyboard)
        let hidden = store.models[id]!.page!
        guard let engine = hidden.engine as? any PageControl else { return }
        _ = await wait { !hidden.isLoading && hidden.title != "" }
        await pause(6)
        /// What the page says about itself: typed text, scroll position, clicks, timers, frames, width.
        func says() -> [String] { hidden.title.components(separatedBy: "|") }
        let alone = await Self.rates(of: hidden)
        report.notes["hidden page, left alone"] = "\(alone.timers) timers and \(alone.frames) frames a second"
        let idle = await cost()
        engine.isControlled = true
        await pause(2)
        let working = await cost()
        for (name, cost) in [("left alone", idle), ("controlled", working)] {
            report.notes["cost with a hidden page \(name)"] =
                String(format: "%.1f%% of one core, %.0f MB", cost.processor * 100, cost.megabytes)
        }
        let fast = await Self.rates(of: hidden)
        check(
            "a controlled hidden page runs at full speed",
            // The page sets 25 timers a second. The one in view stands still in a covered window, so it alone says little.
            fast.timers >= 23 && fast.frames >= max(50, normal.frames * 9 / 10),
            "\(fast.timers) timers and \(fast.frames) frames a second")
        check(
            "it is laid out like the page that is shown", says().last == "\(Int(personPage.engine.view.frame.width))",
            says().last ?? "")

        window.stage.focusPage()
        await pause(0.3)
        let responder = window.firstResponder
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let isKey = NSApp.keyWindow === window
        let pointer = NSEvent.mouseLocation
        var failure = "none"
        async let typing: Void = typeAsPerson()
        do {
            let text = try await engine.read()
            let content = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
            let elements = content?["elements"] as? [[String: Any]] ?? []
            func number(_ label: String) -> Int {
                elements.first { $0["label"] as? String == label }?["id"] as? Int ?? 0
            }
            try await engine.click(element: number("Name"))
            try await engine.type("high tide at 9")
            try await engine.scroll(by: CGVector(dx: 0, dy: 500))
            try await engine.click(element: number("Count"))
        } catch {
            failure = "\(error)"
        }
        await typing
        _ = await wait(3) { says().first == "high tide at 9" && says()[2] == "2" }
        check(
            "the hidden page is typed into, scrolled and clicked",
            says().first == "high tide at 9" && says()[2] == "2"
                && says()[1] != "0", "\(hidden.title), problem: \(failure)")
        check("the person's typing is untouched", await wait(2) { personPage.title.hasPrefix("surfsurfsurf|") }, personPage.title)
        check("the person's tab stays in view", store.tabs.activeID == person)
        check("the keyboard stays where it was", window.firstResponder === responder)
        check(
            "no app or window came forward",
            NSWorkspace.shared.frontmostApplication?.processIdentifier == front
                && (NSApp.keyWindow === window) == isKey)
        report.notes["pointer during hidden work"] =
            NSEvent.mouseLocation == pointer ? "did not move" : "moved (a person may have)"

        // Following the AI: the page comes into view in the middle of its work.
        let scrollBefore = Int(says()[1]) ?? 0
        let scrolling = Task {
            for _ in 0..<40 {
                try? await engine.scroll(by: CGVector(dx: 0, dy: -20))
                await pause(0.016)
            }
        }
        await pause(0.2)
        report.notes["brought into view at"] = "\(CACurrentMediaTime())"
        let start = CACurrentMediaTime()
        store.select(id, from: .keyboard)
        await engine.didRenderCurrentSize()
        measure("a controlled page comes into view", since: start)
        await scrolling.value
        await checkWindowShowsPage("and is really in the window")
        check(
            "it can still be controlled in view", await wait(2) { (Int(says()[1]) ?? 0) <= max(0, scrollBefore - 700) },
            "scrolled from \(scrollBefore) to \(says()[1])")
        engine.isControlled = false
        store.close(id, from: .keyboard)
    }

    private func typeAsPerson() async {
        for (letter, code) in Array(repeating: [("s", 1), ("u", 32), ("r", 15), ("f", 3)], count: 3).joined() {
            key(letter, UInt16(code))
            await pause(0.08)
        }
    }

    /// Processor time of the app and all its processes over four seconds, and their memory.
    private func cost() async -> (processor: Double, megabytes: Double) {
        let before = Self.memory()
        let start = CACurrentMediaTime()
        await pause(4)
        let after = Self.memory()
        return ((after.processorSeconds - before.processorSeconds) / (CACurrentMediaTime() - start), after.megabytes)
    }

    /// A tab that is not shown is unloaded, keeps its place, title and icon, and loads when it is chosen.
    private func sleeping() async {
        guard page.engine is any PageControl, let first = store.tabs.activeID else { return }
        // From another site than the page that stays, like most tabs: Chromium lets tabs of one site
        // share a process, and its memory then only comes back when the script engine cleans up.
        var heavy = URLComponents(url: pages.appending(path: "heavy"), resolvingAgainstBaseURL: false)!
        heavy.host = "localhost"
        let id = store.open(heavy.url!, from: .keyboard)
        let model = store.models[id]!.page!
        _ = await wait { !model.isLoading && model.title.hasPrefix("Heavy") && model.favicon != nil }
        let engine = model.engine as? any PageControl
        engine?.isControlled = true
        try? await engine?.scroll(by: CGVector(dx: 0, dy: 900))
        _ = await wait(3) { model.title == "Heavy 900" }
        let title = model.title
        engine?.isControlled = false
        store.select(first, from: .keyboard)
        // Chromium notes down where a hidden page is scrolled to only every five seconds.
        await pause(6)
        let awake = Self.memory()
        let refusal = await model.engine.sleep()
        check(
            "a hidden tab goes to sleep", refusal == nil && model.engine.state.isAsleep,
            refusal ?? "")
        let slot = store.tabs.slot(of: id)
        check(
            "it keeps its place, title and icon",
            slot?.index == store.tabs.regular.count - 1 && model.title == title && model.favicon != nil, model.title)
        report.notes["Chromium's own estimate of the memory saved"] = "\(model.engine.state.memorySaved / 1_048_576) MB"
        await pause(2)
        let asleep = Self.memory()
        report.megabytes["all processes, tab awake"] = awake.megabytes
        report.megabytes["all processes, tab asleep"] = asleep.megabytes
        check(
            "sleeping frees its memory", awake.megabytes - asleep.megabytes > 200,
            "\(Int(awake.megabytes - asleep.megabytes)) MB, \(awake.processes) processes became \(asleep.processes)")
        let start = CACurrentMediaTime()
        store.select(id, from: .keyboard)
        let isAwake = await wait { !model.engine.state.isAsleep && !model.isLoading && model.title.hasPrefix("Heavy") }
        measure("waking a tab", since: start)
        check("choosing it wakes it", isAwake)
        check("it draws again", await model.engine.snapshot() != nil)
        check("it returns to its scroll position", await wait(3) { model.title == title }, model.title)
        report.megabytes["all processes, tab awake again"] = Self.memory().megabytes
        let shown = await model.engine.sleep()
        check("the page that is shown never sleeps", shown != nil && !model.engine.state.isAsleep, shown ?? "it slept")
        store.close(id, from: .keyboard)
        await typedTextStaysAwake(first)
    }

    private func typedTextStaysAwake(_ first: TabID) async {
        let id = store.open(pages.appending(path: "typing"), from: .keyboard)
        let model = store.models[id]!.page!
        _ = await wait { !model.isLoading && model.title != "" }
        window.stage.focusPage()
        await pause(0.3)
        key("w", 13)
        _ = await wait(2) { model.title.hasPrefix("w") }
        store.select(first, from: .keyboard)
        await pause(1.5)
        let refusal = await model.engine.sleep()
        check("a page with unsent text stays awake", refusal != nil, refusal ?? "it slept and lost the text")
        store.close(id, from: .keyboard)
    }

    /// The app and the processes it started, counted the way Activity Monitor does.
    private static func memory() -> (megabytes: Double, processes: Int, processorSeconds: Double) {
        var children = [pid_t](repeating: 0, count: 256)
        let size = Int32(children.count * MemoryLayout<pid_t>.size)
        let count = Int(proc_listchildpids(getpid(), &children, size))
        var bytes: UInt64 = 0
        var ticks: UInt64 = 0
        let processes = [getpid()] + children.prefix(max(0, count)).filter { $0 > 0 }
        for process in processes {
            var usage = rusage_info_v2()
            let isKnown = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(process, RUSAGE_INFO_V2, $0) == 0
                }
            }
            guard isKnown else { continue }
            bytes += usage.ri_phys_footprint
            ticks += usage.ri_user_time + usage.ri_system_time
        }
        // These times are in the ticks of the system clock, not in nanoseconds.
        var scale = mach_timebase_info()
        mach_timebase_info(&scale)
        let seconds = Double(ticks) * Double(scale.numer) / Double(scale.denom) / 1_000_000_000
        return (Double(bytes) / 1_048_576, processes.count, seconds)
    }

    private func manyTabs() async {
        let first = store.tabs.activeID!
        for index in 1...5 { store.open(pages.appending(path: "page/\(index)"), activate: index == 5, from: .keyboard) }
        let areLoaded = await wait { self.store.models.values.compactMap(\.page).allSatisfy { !$0.isLoading } }
        check("background tabs load", areLoaded, "\(store.tabs.tabs.count) tabs")
        store.select(store.tabs.tabs[2].id, from: .keyboard)
        await page.engine.didRenderCurrentSize()
        await pause(0.2)
        await checkWindowShowsPage("a tab from the background is really in the window")
        store.setPinned(true, [store.tabs.tabs[3].id], from: .keyboard)
        store.select(first, from: .keyboard)
        let start = CACurrentMediaTime()
        await page.engine.didRenderCurrentSize()
        measure("a tab shows after a switch", since: start)
        // An App stays when it is closed, and a part before this one can have brought some.
        for tab in store.tabs.tabs where tab.isApp { shell.toggleApp(tab.id, from: .keyboard) }
        while store.tabs.tabs.count > 1 { store.close(store.tabs.tabs.last!.id, from: .keyboard) }
        await pause(0.3)
        check("tabs close", store.models.values.compactMap(\.page).count == 1)
        store.close(store.tabs.tabs[0].id, from: .keyboard)
        store.load(pages.appending(path: "page/3"), in: store.tabs.activeID!)
        check("a page opens right after the last one closed", await wait { self.page.title == "Wind forecast" }, page.title)
        await pause(0.5)
        store.close(store.tabs.tabs[0].id, from: .keyboard)
        await pause(0.5)
        store.load(pages.appending(path: "page/4"), in: store.tabs.activeID!)
        check("a page opens in a window that was empty", await wait { self.page.title == "Travel notes" }, page.title)
        store.reopen(from: .keyboard)
        check("a closed tab comes back", await wait { self.page.title != "" && !self.page.isLoading }, page.title)
    }

    // MARK: Extensions

    private struct TabReport: Decodable {
        struct Tab: Decodable, Equatable { let path: String, pinned: Bool, active: Bool }
        let name: String
        let error: String?
        let tabs: [Tab]
    }

    /// The test extension does one step for every click, and tells in its tooltip which tabs it sees.
    private func tabExtension() async {
        guard let engine = store.space.engine.extensions, let folder = LaunchOptions.value(after: "--tab-extension") else {
            return
        }
        let problem = await engine.loadExtension(at: URL(fileURLWithPath: folder))
        check("an extension loads", problem == nil, problem ?? "")
        let hasButton = await wait { self.shell.extensions.buttons.contains { $0.name == "Tab test" } }
        check("its button is in the toolbar", hasButton, "room for \(window.stage.layout.visibleExtensions)")
        guard hasButton else { return }
        store.open(pages.appending(path: "page/1"), activate: false, from: .keyboard)
        store.open(pages.appending(path: "page/2"), activate: false, from: .keyboard)
        _ = await wait { self.store.models.values.compactMap(\.page).allSatisfy { !$0.isLoading } }

        _ = await wait { self.shell.extensions.buttons.contains { $0.tooltip == "listening" } }
        for step in ["list", "open", "first", "pin", "show", "close"] {
            func button() -> ExtensionButton? { shell.extensions.buttons.first { $0.name == "Tab test" } }
            func report() -> TabReport? {
                button().flatMap { try? JSONDecoder().decode(TabReport.self, from: Data($0.tooltip.utf8)) }
            }
            button().map { shell.extensions.press($0.id) }
            _ = await wait { report()?.name == step }
            // What the shell shows has to be the same.
            let shown = store.tabs.tabs.filter { store.models[$0.id]?.page != nil }.map {
                TabReport.Tab(path: $0.url?.path() ?? "", pinned: $0.isPinned, active: $0.id == store.tabs.activeID)
            }
            let seen = report()
            // The extension closes the tab in view, which is an App by now. An empty tab takes its place, and the engine,
            // which knows nothing of that one, calls the first page active.
            let hasPage = store.activePage != nil
            let list = (seen?.tabs ?? []).map { "\($0.path)\($0.pinned ? " pinned" : "")\($0.active ? " active" : "")" }
            check(
                "extension and shell agree: \(step)",
                seen?.name == step && seen?.error == nil && seen?.tabs.map(\.path) == shown.map(\.path)
                    && seen?.tabs.map(\.pinned) == shown.map(\.pinned) && (!hasPage || seen?.tabs == shown),
                seen?.error ?? "\(list.joined(separator: ", ")); here \(shown.map { "\($0.path)\($0.active ? " active" : "")" })")
        }
    }

    private func adBlocker() async {
        guard let engine = store.space.engine.extensions, let folder = LaunchOptions.value(after: "--ad-blocker") else { return }
        func ads() async -> String {
            // The title is the answer, so it must not be the one from last time.
            await show("page/1")
            page.engine.load(pages.appending(path: "ads"))
            _ = await wait { self.page.title.hasPrefix("Ads|") && self.page.title != "Ads|waiting" }
            return page.title
        }
        // Ours would do it already.
        shell.space.blocking.set(false)
        defer { shell.space.blocking.set(true) }
        check("without a blocker the advertisement comes", await ads() == "Ads|came", page.title)
        let before = Set(shell.extensions.buttons.map(\.id))
        let problem = await engine.loadExtension(at: URL(fileURLWithPath: folder))
        check("the ad blocker loads", problem == nil, problem ?? "")
        _ = await wait { self.shell.extensions.buttons.contains { !before.contains($0.id) } }
        // Its rules are ready a moment later.
        await pause(3)
        check("the ad blocker blocks it", await ads() == "Ads|blocked", page.title)
        guard let button = shell.extensions.buttons.first(where: { !before.contains($0.id) }) else { return }
        shell.extensions.press(button.id)
        let isOpen = await wait { self.shell.extensions.popover?.isShown == true }
        await pause(1)
        let size = shell.extensions.popover?.contentSize ?? .zero
        check("its popup opens", isOpen && size.width > 100, "\(Int(size.width)) x \(Int(size.height))")
        if LaunchOptions.has("--linger") { await pause(8) }
        shell.extensions.press(button.id)
        check("its popup closes", await wait { self.shell.extensions.popover == nil })
        // The next part checks our own blocking, and this one would block as well.
        engine.removeExtension(button.id)
        _ = await wait { !self.shell.extensions.buttons.contains { $0.id == button.id } }
        check("removed, the advertisement comes again", await ads() == "Ads|came", page.title)
    }

    // MARK: Helpers

    func show(_ path: String) async {
        // An extension or a check before this one may have closed the last page.
        if store.activePage == nil { store.open(pages.appending(path: path), from: .keyboard) }
        page.engine.personLeads()
        page.engine.load(pages.appending(path: path))
        await pause(0.1)
        _ = await wait { !self.page.isLoading && self.page.url?.path() == "/\(path)" && self.page.title != "" }
        // Chromium drops clicks and keys until the page has drawn for the first time.
        await page.engine.didRenderCurrentSize()
    }

    func check(_ name: String, _ isFine: Bool, _ detail: String = "") {
        report.checks.append(Check(name: name, isFine: isFine, detail: detail))
        print(isFine ? "ok      " : "FAILED  ", name, detail.isEmpty ? "" : "(\(detail))")
        fflush(stdout)
    }

    /// The engine says that it cannot do this. Only WebKit may say so: with our own, something is not connected.
    func lacks(_ name: String) {
        if LaunchOptions.has("--webkit") { return skip(name, "WebKit cannot do it") }
        check(name, false, "our own engine says that it cannot")
    }

    /// A check that cannot be made here. It counts neither as passed nor as failed.
    func skip(_ name: String, _ reason: String) {
        report.notes["not checked: \(name)"] = reason
        skipped += 1
        print("SKIPPED ", name, "(\(reason))")
        fflush(stdout)
    }

    func measure(_ name: String, since start: Double) {
        report.milliseconds[name] = (CACurrentMediaTime() - start) * 1000
    }

    func note(_ name: String, _ milliseconds: Double) {
        report.milliseconds[name] = milliseconds
        print("        ", name, String(format: "%.1f ms", milliseconds))
    }

    func wait(_ seconds: Double = 8, until isDone: () -> Bool) async -> Bool {
        let end = CACurrentMediaTime() + seconds
        while !isDone() {
            guard CACurrentMediaTime() < end else { return false }
            await pause(0.02)
        }
        return true
    }

    func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds), tolerance: .zero) }

    func key(_ letter: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = [], in other: NSWindow? = nil) {
        let window = other ?? window
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard
                let event = NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: modifiers,
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    characters: letter, charactersIgnoringModifiers: letter, isARepeat: false, keyCode: code)
            else { return }
            NSApp.sendEvent(event)
        }
    }

    func mouse(at point: CGPoint, _ modifiers: NSEvent.ModifierFlags = [], in other: NSWindow? = nil) {
        let window = other ?? window
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard
                let event = NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: modifiers,
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)
            else { return }
            NSApp.postEvent(event, atStart: false)
        }
    }

    func rightClick(at point: CGPoint) {
        for type in [NSEvent.EventType.rightMouseDown, .rightMouseUp] {
            guard
                let event = NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            else { return }
            NSApp.postEvent(event, atStart: false)
        }
    }

    /// AppKit makes no wheel events, so this one comes from below and is handed to the view under it.
    private func wheel(_ pixels: Int32, at point: CGPoint) {
        guard
            let event = CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: pixels, wheel2: 0, wheel3: 0)
        else { return }
        let onScreen = window.convertPoint(toScreen: point)
        event.location = CGPoint(x: onScreen.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - onScreen.y)
        guard let wheel = NSEvent(cgEvent: event), let content = window.contentView else { return }
        content.hitTest(content.superview?.convert(point, from: nil) ?? point)?.scrollWheel(with: wheel)
    }

    private func save() {
        let failed = report.checks.count { !$0.isFine }
        let rest = skipped > 0 ? ", \(skipped) not checked" : ""
        print("\(report.checks.count - failed) of \(report.checks.count) checks passed\(rest)")
        fflush(stdout)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(report).write(to: output)
    }
}
