import AppKit
import SelancarCore
import SelancarEngine

/// Plays the same movements every time and writes down when each frame came.
///
///     Selancar --bench out.json [--probe] [--metronome] [--pages http://127.0.0.1:8124]
///
/// Clicks and drags are real mouse events sent to the window, so they take the normal path through
/// SwiftUI without moving the person's pointer.
final class MotionBench {
    private let shell: ShellModel
    private let window: BrowserWindow
    private let output: URL
    private let pages: URL
    private var store: BrowserStore { shell.store }

    private struct Frame: Codable { var time: Double; var expected: Double; var arrived: Double }
    private struct Scene: Codable {
        var name: String
        var start: Double
        var end = 0.0
        var pageLayouts = 0
        /// Moments an animation was turned around.
        var interruptions: [Double] = []
        /// When something was meant to be moving.
        var moves: [[Double]] = []
        /// What the movements cost, however busy the Mac was.
        var work = WorkCount.Sum()
    }
    private struct DragSample: Codable { var time: Double; var pointer: Double }
    private struct Report: Codable {
        var refreshRate: Int
        var effects: String
        var material: String
        var architecture: String
        /// How busy the whole Mac was. Above the number of cores, the numbers say little about Selancar.
        var loadAverage: Double
        var scenes: [Scene]
        var frames: [Frame]
        var drag: [DragSample]
        var probes: [String: [[Double]]]
        var checks: [String: Bool]
        var content: String
        var blocks: [MainThreadMeter.Block]
        var engineWork: [Work]
    }
    /// Some of the engine's work, with the place in its source that asked for it.
    private struct Work: Codable {
        var start: Double
        var seconds: Double
        var origin: String
    }

    private var frames: [Frame] = []
    private var scenes: [Scene] = []
    private var drag: [DragSample] = []
    private var moves: [[Double]] = []
    /// Only drags in the list are compared with where the tab was drawn.
    private var recordsDrag = false
    private var checks: [String: Bool] = [:]
    private var link: CADisplayLink?
    private let meter = MainThreadMeter()
    private var metronome: CALayer?
    /// Blocks the main thread this long during every large movement, in seconds. Layers have to go on without it.
    private let block = (LaunchOptions.value(after: "--block").flatMap(Double.init) ?? 0) / 1000
    private var watcher: AnswerWatcher?

    /// Which demo pages the tabs show: page, work or reloading.
    private let content: String

    private static var running: MotionBench?

    static func startIfRequested(shell: ShellModel, window: BrowserWindow) {
        let value = LaunchOptions.value(after:)
        if let choice = value("--motion").flatMap(MotionSettings.Choice.init) { shell.motion.override(choice) }
        if let name = value("--appearance").flatMap(Appearance.init) { name.apply() }
        if let needs = value("--display") {
            DisplayNeeds.shared.ask(for: Set(needs.split(separator: ",").compactMap { DisplayNeeds.Need(rawValue: String($0)) }))
        }
        let pages = LaunchOptions.localPages ?? URL(string: "http://127.0.0.1:8124")!
        if let output = value("--check-engine") {
            pretendToBeActive(window)
            return EngineCheck.start(shell: shell, window: window, output: URL(fileURLWithPath: output), pages: pages)
        }
        if let output = value("--watch-memory-saver") {
            return EngineCheck.watchMemorySaver(
                shell: shell, window: window, output: URL(fileURLWithPath: output), pages: pages)
        }
        guard let output = value("--bench") else {
            for argument in LaunchOptions.pages {
                if argument != value("--pages"), let url = URL(string: argument) { shell.store.open(url, from: .keyboard) }
            }
            return
        }
        if LaunchOptions.has("--probe") { MotionProbe.start() }
        let bench = MotionBench(
            shell: shell, window: window, output: URL(fileURLWithPath: output), pages: pages,
            content: value("--content") ?? "page")
        if LaunchOptions.has("--metronome") { bench.addMetronome() }
        pretendToBeActive(window)
        running = bench
        Task { await bench.run() }
    }

    static func pretendToBeActive(_ window: BrowserWindow) {
        window.pretendsToBeActive = true
        // SwiftUI ignores gestures while the app is not active, and a locked Mac never activates an app.
        // The class of NSApp depends on the engine, so its answer is replaced instead of overridden.
        let isActive: @convention(block) @Sendable (AnyObject) -> Bool = { _ in true }
        class_replaceMethod(
            type(of: NSApp), #selector(getter: NSApplication.isActive), imp_implementationWithBlock(isActive), "B@:")
        // Said out loud, or SwiftUI finds out during the first click and takes it as the one that activates.
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        NotificationCenter.default.post(name: NSWindow.didBecomeMainNotification, object: window)
    }

    private var waiting: [CheckedContinuation<Void, Never>] = []

    private init(shell: ShellModel, window: BrowserWindow, output: URL, pages: URL, content: String) {
        self.shell = shell
        self.content = content
        self.window = window
        self.output = output
        self.pages = pages
    }

    /// A corner that changes on every frame, so a frame without a visible change means a dropped frame.
    private func addMetronome() {
        guard let content = window.contentView else { return }
        let view = NSView(frame: CGRect(x: 0, y: 0, width: 6, height: 6))
        view.wantsLayer = true
        content.addSubview(view)
        metronome = view.layer
    }

    @objc private func tick(_ link: CADisplayLink) {
        frames.append(Frame(time: link.timestamp, expected: link.duration, arrived: CACurrentMediaTime()))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metronome?.backgroundColor = frames.count.isMultiple(of: 2) ? NSColor.black.cgColor : NSColor.white.cgColor
        CATransaction.commit()
        if MotionProbe.isOn {
            for (name, frame) in window.stage.framesOnScreen {
                MotionProbe.record(name + ".x", frame.minX)
                MotionProbe.record(name + ".y", frame.minY)
                MotionProbe.record(name + ".width", frame.width)
            }
        }
        watcher?.look()
        let ready = waiting
        waiting = []
        for each in ready { each.resume() }
    }

    private func run() async {
        // Without this, macOS slows the timers of an app in the background and the pointer moves in steps.
        let activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .latencyCritical], reason: "Measuring motion")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        // Runs one group of movements, such as "surfaces", while working on it.
        let only = CommandLine.arguments.firstIndex(of: "--only").map { CommandLine.arguments[$0 + 1] }
        for index in 0..<6 { store.open(pages.appending(path: "\(content)/\(index)"), activate: index == 0, from: .keyboard) }
        // The empty new tab the window starts with.
        if let first = store.tabs.tabs.first(where: { store.models[$0.id]?.place.view == .start }) {
            store.close(first.id, from: .keyboard)
        }
        await pause(2.5)
        MainThreadWatch.start()
        let link = window.displayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
        meter.start()
        WorkCount.start()
        store.space.engine.recordWork(true)
        // The first click in an inactive window only activates it, as in any Mac app.
        click(CGPoint(x: layout.sidebar.midX, y: layout.sidebar.maxY - 40))
        await pause(0.5)

        if only == nil || only == "tabs" { await tabScenes() }
        if only == nil || only == "drag" { await dragScenes() }
        if only == nil || only == "surfaces" { await surfaceScenes() }
        if only == nil || only == "split" { await splitScenes() }
        if only == nil || only == "loading" { await loadingScene() }
        if only == nil || only == "chat" { await chatScenes() }
        if only == nil || only == "answers" { await answerScenes() }
        if only == nil || only == "setup" { await setupScenes() }
        if only == nil || only == "windows" { await windowScenes() }
        if only == nil || only == "picker" { await pickerScenes() }
        await idle()

        link.invalidate()
        meter.stop()
        store.space.engine.recordWork(false)
        save()
        Rehearsal.quit()
    }

    // MARK: Scenes

    private func tabScenes() async {
        await scene("Switch tabs by click") { _ in
            var hits = 0
            for index in [4, 1, 5, 0] {
                click(tab: index)
                await pause(0.7)
                if store.tabs.activeID == store.tabs.tabs[index].id { hits += 1 }
            }
            check("every clicked tab becomes active", hits == 4)
        }
        await scene("Switch tabs quickly") { scene in
            for index in [5, 1, 4, 2, 0, 3] { interrupt(&scene); click(tab: index); await pause(0.11) }
            check("last quick click wins", store.tabs.activeID == store.tabs.tabs[3].id)
            await pause(0.7)
        }
        await scene("Switch tabs by keyboard") { _ in
            for number in [1, 5, 2, 9] { key("\(number)"); await pause(0.15) }
            check("Cmd+9 picks the last tab", store.tabs.activeID == store.tabs.tabs.last?.id)
        }
        await scene("Open and close tabs") { _ in
            for index in 6..<8 {
                store.open(pages.appending(path: "\(content)/\(index)"), from: .pointer); moved(); await pause(0.6)
            }
            for _ in 0..<2 { store.close(store.tabs.tabs[1].id, from: .pointer); moved(); await pause(0.6) }
        }
        await scene("Reopen while closing") { scene in
            let id = store.tabs.tabs[2].id
            for _ in 0..<3 {
                interrupt(&scene)
                store.close(id, from: .pointer)
                moved()
                await pause(0.09)
                interrupt(&scene)
                store.reopen(from: .pointer)
                moved()
                await pause(0.09)
            }
            check("reopened tab keeps its place", store.tabs.tabs[2].id == id)
            await pause(0.8)
        }
    }

    private func dragScenes() async {
        recordsDrag = true
        defer { recordsDrag = false }
        await scene("Drag a tab and throw it") { _ in
            let id = store.tabs.tabs[1].id
            await drag(from: center(ofTab: 1), by: [(0, 150, 0.45), (0, -70, 0.25), (0, 60, 0.10)])
            await pause(0.8)
            check("dragged tab moved", store.tabs.slot(of: id)?.index ?? 0 > 1)
        }
        await scene("Catch a tab while it settles") { scene in
            let id = store.tabs.tabs[2].id
            await drag(from: center(ofTab: 2), by: [(0, 58, 0.12)])
            await pause(0.03)
            interrupt(&scene)
            await drag(from: center(of: id), by: [(0, -60, 0.2)])
            await pause(0.8)
        }
        await scene("Drag to pin and back") { _ in
            let id = store.tabs.tabs[0].id
            await drag(from: center(of: id), by: [(-60, -40, 0.4)])
            await pause(0.7)
            check("dragging above the list pins", store.tabs[id]?.isPinned == true)
            await drag(from: center(of: id), by: [(60, 120, 0.4)])
            await pause(0.7)
            check("dragging down unpins", store.tabs[id]?.isPinned == false)
        }
    }

    /// Pages side by side, groups, and the sidebar over the page.
    private func splitScenes() async {
        let ids = store.tabs.tabs.map(\.id)
        store.select(ids[0], from: .keyboard)
        await pause(0.6)
        await scene("Hold a tab beside the page and drop it") { _ in
            let start = center(of: ids[2]), page = layout.page
            await drag(
                from: start,
                by: [(page.midX - start.x, page.midY - start.y, 0.4), (page.width / 2 - 40, 0, 0.35), (0, 20, 0.5)])
            await pause(0.8)
            check("a tab dropped at the side opens there", window.stage.pages.split?.panes == [ids[0], ids[2]])
        }
        await scene("Line between pages") { _ in
            let page = layout.page
            await drag(from: page.center, by: [(140, 0, 0.5), (-260, 0, 0.6), (120, 0, 0.4)])
            await pause(0.6)
            check("the line stays on its pages", shell.isInSplit)
        }
        await scene("Pages change places") { _ in
            let page = layout.page
            await drag(
                from: CGPoint(x: page.minX + page.width / 4, y: page.minY + 8),
                by: [(0, 160, 0.25), (page.width / 2, 120, 0.5), (0, 10, 0.4)])
            await pause(0.8)
            check("a page moves by its handle", window.stage.pages.split?.panes == [ids[2], ids[0]])
        }
        await scene("Leave and return to the pages") { _ in
            for id in [ids[1], ids[0], ids[1], ids[0]] { click(center(of: id)); await pause(0.4) }
        }
        shell.separate(from: .keyboard)
        await pause(0.6)
        store.arrange { _ = $0.group([ids[3], ids[4], ids[5]], name: "Reef") }
        await pause(0.6)
        await scene("Fold and unfold a group") { scene in
            for step in 0..<6 {
                if step > 2 { interrupt(&scene) }
                moved()
                if let group = store.tabs.groups.first { shell.toggleFold(group.id, from: .pointer) }
                await pause(step > 2 ? 0.12 : 0.6)
            }
            await pause(0.6)
        }
        await scene("Sidebar width") { _ in
            let edge = CGPoint(x: layout.sidebarEdge.midX, y: 500)
            await drag(from: edge, by: [(90, 0, 0.5), (-90, 0, 0.5)])
            await pause(0.6)
        }
        shell.perform(.toggleSidebar, from: .keyboard)
        await pause(0.6)
        await scene("Sidebar over the page") { scene in
            for step in 0..<6 {
                if step > 1 { interrupt(&scene) }
                moved()
                window.stage.pointer(at: step.isMultiple(of: 2) ? layout.peekStrip.center : layout.page.center)
                await pause(step > 1 && step < 5 ? 0.14 : 0.8)
            }
            check("the page keeps its size under the sidebar", !shell.isSidebarOpen)
        }
        shell.perform(.toggleSidebar, from: .keyboard)
        await pause(0.6)
    }

    private func surfaceScenes() async {
        await scene("AI panel open and close") { _ in
            for _ in 0..<4 { large(); click(layout.assistantButton.center); await pause(0.9) }
            check("AI panel closed after four clicks", !shell.isAssistantOpen)
        }
        await scene("AI panel interrupted") { scene in
            let size = window.frame.size
            for _ in 0..<7 { interrupt(&scene); click(layout.assistantButton.center); await pause(0.13) }
            check("quick clicks on a button do not zoom the window", window.frame.size == size)
            check("AI panel open after seven clicks", shell.isAssistantOpen)
            await pause(1)
            click(layout.assistantButton.center)
            await pause(0.9)
        }
        await scene("Sidebar hide and show") { _ in
            for _ in 0..<2 { large(); click(layout.sidebarButton.center); await pause(0.8) }
        }
        await scene("Double click on empty toolbar space") { _ in
            let size = window.frame.size
            let empty = CGPoint(x: layout.navigation.maxX + 20, y: 26)
            for _ in 0..<2 {
                for _ in 0..<2 { click(empty); await pause(0.06) }
                await pause(0.9)
            }
            check("double click zooms and zooms back", window.frame.size == size)
        }
        await scene("Sidebar interrupted") { scene in
            for _ in 0..<6 { interrupt(&scene); click(layout.sidebarButton.center); await pause(0.12) }
            await pause(0.8)
            check("sidebar open after six clicks", shell.isSidebarOpen)
        }
        await scene("Command bar open and close") { _ in
            for _ in 0..<2 {
                click(layout.addressBar.center)
                await pause(0.7)
                check("address bar opens on click", shell.bar.isOpen)
                click(CGPoint(x: layout.page.midX, y: layout.page.maxY - 60))
                await pause(0.7)
                check("click outside closes the bar", !shell.bar.isOpen)
            }
        }
        await scene("Command bar interrupted") { scene in
            for _ in 0..<3 {
                interrupt(&scene)
                shell.openBar(.address, from: .pointer)
                moved()
                await pause(0.12)
                interrupt(&scene)
                shell.closeBar(from: .pointer)
                moved()
                await pause(0.10)
            }
            await pause(0.8)
        }
        await scene("Command bar by keyboard") { _ in
            key("t")
            await pause(0.4)
            check("Cmd+T opens a new tab with the keyboard in its input", shell.view == .start && isInputFocused)
            key("l")
            await pause(0.2)
            check("Cmd+L in a new tab stays in its input", !shell.bar.isOpen && isInputFocused)
            key("w")
            await pause(0.3)
            key("l")
            await pause(0.4)
            check("Cmd+L changes the bar to the address", shell.bar.isOpen && shell.bar.mode == .address)
            key("l")
            await pause(0.4)
            check("Cmd+L again closes the bar", !shell.bar.isOpen)
            // Someone who types without looking: no pause between the shortcut and the letters.
            key("t")
            key("h", code: 4, modifiers: [])
            key("i", code: 34, modifiers: [])
            await pause(0.4)
            check("letters typed right after Cmd+T are not lost", shell.tab?.input.text == "hi")
            key("\u{1B}", code: 53, modifiers: [])
            await pause(0.3)
            check("Escape clears the input", shell.tab?.input.text == "")
            key("w")
            await pause(0.3)
            key("l")
            key("h", code: 4, modifiers: [])
            key("i", code: 34, modifiers: [])
            await pause(0.4)
            check("letters typed right after Cmd+L are not lost", shell.bar.text == "hi")
            key("\u{1B}", code: 53, modifiers: [])
            await pause(0.3)
            check("Escape closes the bar", !shell.bar.isOpen)
        }
        await scene("Tabs to the top and back") { scene in
            for _ in 0..<2 {
                large(); shell.look.set(TabLayout.horizontal); moved(); await pause(0.7); large();
                shell.look.set(TabLayout.vertical); moved(); await pause(0.7)
            }
            for _ in 0..<2 {
                interrupt(&scene)
                shell.look.set(TabLayout.horizontal); moved(); await pause(0.12)
                interrupt(&scene)
                shell.look.set(TabLayout.vertical); moved(); await pause(0.12)
            }
            await pause(0.6)
            check("tabs are back in the sidebar", shell.look.tabs == .vertical && layout.tabs == .vertical)
        }
    }

    private var isInputFocused: Bool { window.firstResponder is InputTextView }

    /// Opens a new tab, types and presses Return, as a person would.
    private func ask(_ question: String) async {
        key("t")
        for character in question { key(String(character), code: 200, modifiers: []) }
        await pause(0.25)
        large()
        key("\r", code: 36, modifiers: [])
        moved()
    }

    private func until(_ seconds: Double = 8, _ condition: () -> Bool) async -> Bool {
        let end = CACurrentMediaTime() + seconds
        while CACurrentMediaTime() < end { if condition() { return true }; await pause(0.01) }
        return condition()
    }

    private func chatScenes() async {
        await scene("New tab, ready to type") { _ in
            var slowest = 0.0
            for _ in 0..<3 {
                let start = CACurrentMediaTime()
                key("t")
                key("a", code: 200, modifiers: [])
                if shell.tab?.input.text == "a", isInputFocused {
                    slowest = max(slowest, CACurrentMediaTime() - start)
                } else {
                    slowest = 9
                }
                await pause(0.3)
                key("\u{1B}", code: 53, modifiers: [])
                key("w")
                await pause(0.3)
            }
            MotionProbe.record("newTab.ms", slowest * 1000)
            check("a new tab takes letters within 100 ms", slowest < 0.1)
        }
        await scene("Ask, and the page slides in") { _ in
            await ask("Show me how waves form")
            await pause(0.5)
            check("the question opens the chat in the same tab", shell.view == .chat)
            check("the input keeps the keyboard on its way", isInputFocused)
            let didSlide = await until { shell.view == .page }
            large()
            moved()
            await pause(0.8)
            check("the page of AI slides in", didSlide)
            check("the chat is beside its page", shell.isAssistantOpen && isInputFocused)
        }
        await scene("Chat and page interrupted") { scene in
            for index in 0..<6 {
                interrupt(&scene)
                if index.isMultiple(of: 2) { shell.showFullChat(from: .pointer) } else { shell.showPage(from: .pointer) }
                moved()
                await pause(0.13)
            }
            await pause(0.8)
            check("the last of six turns wins", shell.view == .page)
            large(); shell.showFullChat(from: .pointer); moved()
            await pause(0.8)
            large(); shell.perform(.back, from: .pointer); moved()
            await pause(0.8)
            check("Back leads to the input", shell.view == .start)
            large(); shell.perform(.forward, from: .pointer); moved()
            await pause(0.8)
            check("Forward leads to the chat again", shell.view == .chat)
        }
        await scene("Stopping") { _ in
            await ask("Show me how waves form")
            await pause(0.3)
            key(".")
            await pause(0.4)
            check("Cmd+. stops the answer and moves nothing", shell.view == .chat && shell.chat?.isRunning == false)
        }
        await scene("Typing holds the page back") { _ in
            await ask("Show me how waves form")
            await pause(0.35)
            key("x", code: 200, modifiers: [])
            _ = await until { shell.tab?.place.forward == .page && shell.tab?.page?.isLoading == false }
            await pause(1.5)
            check("no page slides in while someone types", shell.view == .chat && shell.tab?.input.text == "x")
            key("\u{7F}", code: 51, modifiers: [])
            large(); shell.showPage(from: .pointer); moved()
            await pause(0.8)
            check("Show page shows it", shell.view == .page)
            key(".")
        }
        await scene("Leaving halfway") { _ in
            await ask("Compare three places to surf")
            await pause(0.1)
            let tab = store.tabs.activeID
            let chat = shell.chat?.id
            key("1")
            await pause(0.4)
            check("switching tabs halfway shows the other page", shell.view == .page)
            if let tab { store.select(tab, from: .keyboard) }
            await pause(0.4)
            check("the chat is there when its tab comes back", shell.view == .chat && shell.chat?.id == chat)
            if let tab { store.close(tab, from: .pointer) }
            await pause(0.4)
            check("a closed tab leaves its chat in the history", shell.chats?.closedChats.contains { $0.id == chat } == true)
            check("and stops it", shell.chats?.closedChats.first { $0.id == chat }?.isRunning == false)
        }
    }

    private var reading: Reading? { shell.chat.map { shell.reading(of: $0) } }

    private func answerScenes() async {
        await scene("A long answer in bursts") { _ in
            await ask("Write a surf guide with a tide table")
            let watcher = AnswerWatcher(window: window)
            self.watcher = watcher
            _ = await until { shell.chat?.isRunning == true }
            let start = CACurrentMediaTime()
            _ = await until(20) { shell.chat?.isRunning == false }
            moves.append([start, CACurrentMediaTime()])
            await pause(0.4)
            self.watcher = nil
            check("the answer was seen while it grew", watcher.looks > 60)
            check("no line that was shown moved", watcher.moved == 0)
            check("the question stays near the top, and the arrow says that more is below", reading?.hasMore == true)
        }
        await scene("Reading back while text arrives") { _ in
            shell.ask("Write a surf guide with a tide table")
            _ = await until { (shell.chat?.entries.last?.isAnswer ?? false) }
            await pause(1.5)
            for _ in 0..<12 { Self.scroll(60, at: layout.page.center, in: window); await pause(0.016) }
            await pause(0.5)
            let before = window.stage.transcriptOffset
            await pause(1.5)
            check("the transcript stays where someone reads", abs(window.stage.transcriptOffset - before) < 1)
            check("it knows that someone reads", reading?.isScrolledBack == true)
            key(".")
            await pause(0.2)
        }
        await scene("A hundred steps") { _ in
            await ask("Check 40 surf spots for this weekend")
            _ = await until { shell.chat?.liveSteps != nil }
            if let id = shell.chat?.liveSteps?.id { shell.chat?.folds.toggle("group \(id)") }
            let start = CACurrentMediaTime()
            _ = await until(25) { shell.chat?.isRunning == false }
            moves.append([start, CACurrentMediaTime()])
            check("a hundred steps were taken", shell.chat?.isRunning == false)
            await pause(0.3)
        }
    }

    private func setupScenes() async {
        await scene("Setup, step by step") { _ in
            shell.openSetup()
            await pause(1.2)
            // The arrow skips. Return would bring things here, and ask for a file when there is nothing to bring.
            for _ in 0..<4 { key("\u{F703}", code: 124, modifiers: []); moved(); await pause(0.6) }
            large()
            key("\r", code: 36, modifiers: [])
            moved()
            await pause(1)
            check("setup ends in the window", !window.isSetupOpen)
        }
        await scene("Setup without waiting") { _ in
            shell.openSetup()
            for _ in 0..<5 { key("\u{F703}", code: 124, modifiers: []); moved(); await pause(0.04) }
            await pause(1)
            check("clicking ahead never waits", !window.isSetupOpen)
        }
    }

    /// Settings and the library, and the buttons that appear by themselves.
    private func windowScenes() async {
        func close(_ title: String) { NSApp.windows.first { $0.title == title && $0.isVisible }?.close() }
        await scene("Settings, page by page") { _ in
            shell.openSettings()
            moved()
            await pause(0.8)
            for page in SettingsPage.allCases.dropFirst() where page != .ai {
                shell.settingsTab?.model.open(page)
                moved()
                await pause(0.6)
            }
            check("settings are open", shell.settingsTab != nil)
            if let id = store.activeID { store.close(id, from: .keyboard) }
        }
        await scene("Library") { _ in
            for page in LibraryPage.tabs {
                shell.showLibrary(page)
                moved()
                await pause(0.6)
            }
            check("the library is open", NSApp.windows.contains { $0.title == "Library" && $0.isVisible })
            close("Library")
        }
        await scene("The update button appears") { _ in
            shell.windows?.updates.pretend(.ready("9.9"))
            shell.makeRoomForButtons()
            moved()
            await pause(0.8)
        }
        await scene("A download begins and ends") { _ in
            let download = PretendDownload(), downloads = shell.space.downloads
            downloads.begin(download)
            moved()
            for part in 1...60 {
                downloads.download(download, didReceive: Int64(part) * 1_000_000, of: 60_000_000)
                await pause(0.02)
            }
            downloads.downloadDidEnd(download, problem: nil)
            moved()
            await pause(0.8)
        }
    }

    /// Last, because the 300 tabs stay.
    private func pickerScenes() async {
        for index in 0..<300 {
            store.addSleeping(
                URL(string: "https://site\(index % 40).example/\(index)")!, title: "Tab number \(index)", asApp: false)
        }
        store.openNewTab(from: .keyboard)
        await pause(1)
        await scene("Tab list with 300 tabs") { _ in
            for _ in 0..<8 {
                moved()
                shell.togglePicker(.tabs)
                await pause(0.4)
                shell.closePicker()
                await pause(0.4)
            }
        }
        shell.togglePicker(.tabs)
        await pause(0.5)
        check("the list has all tabs", shell.picker.rows.count == 306)
        await scene("Search in 300 tabs") { _ in
            for _ in 0..<3 {
                for letter in "number 29" {
                    moves.append([CACurrentMediaTime(), CACurrentMediaTime() + 0.08])
                    key(String(letter), modifiers: [])
                    await pause(0.08)
                }
                check("the search found its tabs", shell.picker.rows.first?.title == "Tab number 29")
                shell.picker.query = ""
                await pause(0.1)
            }
        }
        shell.closePicker()
    }

    private func loadingScene() async {
        await scene("Loading") { _ in
            store.activePage?.engine.load(pages.appending(path: "slow"))
            moves.append([CACurrentMediaTime(), CACurrentMediaTime() + 3])
            await pause(4.5)
            check("slow page finished", store.activePage?.isLoading == false)
        }
        // Real sites, all at once, while the window moves: "--sites https://example.com,https://example.org"
        guard let sites = LaunchOptions.value(after: "--sites")?.split(separator: ",").compactMap({ URL(string: String($0)) })
        else { return }
        await scene("Sites load while things move") { _ in
            for site in sites { store.open(site, from: .keyboard) }
            for _ in 0..<5 {
                click(layout.sidebarButton.center)
                moves.append([CACurrentMediaTime(), CACurrentMediaTime() + 0.5])
                await pause(0.7)
                click(layout.assistantButton.center)
                moves.append([CACurrentMediaTime(), CACurrentMediaTime() + 0.5])
                await pause(0.7)
            }
            await pause(2)
            let loaded = sites.filter { site in store.tabs.tabs.contains { $0.url?.host() == site.host() && !$0.title.isEmpty } }
            check("sites have a title", loaded.count >= sites.count / 2)
        }
    }

    private func idle() async {
        await scene("Nothing moves") { _ in await pause(1) }
    }

    // MARK: Helpers

    private var layout: ShellLayout { window.stage.layout }

    private func scene(_ name: String, _ body: (inout Scene) async -> Void) async {
        print("scene", name)
        fflush(stdout)
        _ = WorkCount.take()
        var scene = Scene(name: name, start: CACurrentMediaTime())
        let layouts = PageHostView.layoutCount
        moves = []
        await body(&scene)
        scene.moves = moves
        scene.end = CACurrentMediaTime()
        scene.pageLayouts = PageHostView.layoutCount - layouts
        scene.work = WorkCount.take()
        scenes.append(scene)
        await pause(0.35)
    }

    /// Something large is about to move. With `--block` the main thread stands still shortly after it began.
    private func large() {
        guard block > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [block] in
            let end = CACurrentMediaTime() + block
            while CACurrentMediaTime() < end {}
        }
    }

    private func interrupt(_ scene: inout Scene) { scene.interruptions.append(CACurrentMediaTime()) }

    private func check(_ name: String, _ passed: Bool) { checks[name] = (checks[name] ?? true) && passed }

    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds), tolerance: .zero) }

    private func center(ofTab index: Int) -> CGPoint { center(of: store.tabs.tabs[index].id) }

    private func center(of id: TabID) -> CGPoint {
        let frames = TabArea.arrangement(for: shell).frames(store.outline)
        let frame = frames.tabs[id] ?? .zero
        let area = layout.tabArea(contentWidth: frames.size.width)
        return CGPoint(x: frame.midX + area.minX, y: frame.midY + area.minY)
    }

    private func click(tab index: Int) { click(center(ofTab: index)) }

    /// Springs here look settled after 0.4 seconds.
    private func moved(since start: Double = CACurrentMediaTime()) { moves.append([start, CACurrentMediaTime() + 0.4]) }

    private func click(_ point: CGPoint) {
        moved()
        Self.click(point, in: window)
    }

    private func mouse(_ type: NSEvent.EventType, _ point: CGPoint) { Self.mouse(type, point, in: window) }

    private func key(_ character: String, code: UInt16 = 0, modifiers: NSEvent.ModifierFlags = .command) {
        Self.key(character, code: code, modifiers: modifiers, in: window)
    }

    static func click(_ point: CGPoint, in window: BrowserWindow) {
        mouse(.leftMouseDown, point, in: window)
        mouse(.leftMouseUp, point, in: window)
    }

    static func mouse(_ type: NSEvent.EventType, _ point: CGPoint, in window: NSWindow) {
        let height = window.contentView?.bounds.height ?? 0
        guard
            let event = NSEvent.mouseEvent(
                with: type, location: CGPoint(x: point.x, y: height - point.y), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)
        else { return }
        NSApp.postEvent(event, atStart: false)
    }

    /// Straight to the view below the point: macOS only passes a pretend movement on while the real pointer is near.
    static func hover(_ point: CGPoint, in window: BrowserWindow) {
        guard let content = window.contentView,
            let event = NSEvent.mouseEvent(
                with: .mouseMoved, location: CGPoint(x: point.x, y: content.bounds.height - point.y), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 0, pressure: 0)
        else { return }
        window.pretendPointer = event.locationInWindow
        rest(event, on: content)
        guard let view = content.hitTest(content.superview?.convert(event.locationInWindow, from: nil) ?? .zero) else { return }
        // In a list that scrolls, the view around it is the one that listens.
        var listener = view
        while listener.trackingAreas.isEmpty, let next = listener.superview { listener = next }
        for area in listener.trackingAreas {
            let entered = NSEvent.enterExitEvent(
                with: .mouseEntered, location: event.locationInWindow, modifierFlags: [], timestamp: event.timestamp,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                trackingNumber: unsafeBitCast(area, to: Int.self), userData: nil)
            if let entered { (area.owner as? NSResponder)?.mouseEntered(with: entered) }
            (area.owner as? NSResponder)?.mouseMoved(with: event)
        }
    }

    /// macOS tells everything below the pointer, not only what would take a click.
    private static func rest(_ event: NSEvent, on view: NSView) {
        guard !view.isHidden else { return }
        if let spot = view as? SpotView {
            let isIn = spot.bounds.contains(spot.convert(event.locationInWindow, from: nil))
            isIn ? spot.mouseEntered(with: event) : spot.mouseExited(with: event)
        }
        if !view.bounds.contains(view.convert(event.locationInWindow, from: nil)) {
            for area in view.trackingAreas { (area.owner as? PointerWatch)?.mouseExited(with: event) }
        }
        for part in view.subviews { rest(event, on: part) }
    }

    /// Whole lines, as a mouse wheel sends them. Positive goes back up.
    static func scroll(_ lines: Int32, at point: CGPoint, in window: BrowserWindow) {
        guard
            let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0),
            let content = window.contentView, let screen = window.screen
        else { return }
        let place = window.convertPoint(toScreen: CGPoint(x: point.x, y: content.bounds.height - point.y))
        wheel.location = CGPoint(x: place.x, y: (NSScreen.screens.first ?? screen).frame.maxY - place.y)
        guard let event = NSEvent(cgEvent: wheel) else { return }
        content.hitTest(CGPoint(x: point.x, y: content.bounds.height - point.y))?.scrollWheel(with: event)
    }

    static func key(
        _ character: String, code: UInt16 = 0, modifiers: NSEvent.ModifierFlags = .command, in window: BrowserWindow
    ) {
        guard
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code)
        else { return }
        NSApp.sendEvent(event)
    }

    /// One mouse event per refresh, like a real mouse. The last leg ends at full speed.
    private func drag(from start: CGPoint, by legs: [(x: CGFloat, y: CGFloat, seconds: Double)]) async {
        let pressed = CACurrentMediaTime()
        mouse(.leftMouseDown, start)
        await pause(0.05)
        var origin = start
        for leg in legs {
            let began = CACurrentMediaTime()
            while true {
                let t = min((CACurrentMediaTime() - began) / leg.seconds, 1)
                let point = CGPoint(x: origin.x + leg.x * t, y: origin.y + leg.y * t)
                if recordsDrag { drag.append(DragSample(time: CACurrentMediaTime(), pointer: point.y)) }
                mouse(.leftMouseDragged, point)
                if t >= 1 { break }
                await nextFrame()
            }
            origin.x += leg.x
            origin.y += leg.y
        }
        mouse(.leftMouseUp, origin)
        moved(since: pressed)
    }

    /// A hand moves the pointer once per refresh. A timer cannot stand in for it: macOS wakes the timers of an
    /// app in the background up to 40 ms late.
    private func nextFrame() async { await withCheckedContinuation { waiting.append($0) } }

    static var architecture: String {
        #if arch(arm64)
            "arm64"
        #else
            "x86_64"
        #endif
    }

    private func save() {
        var load = [0.0]
        getloadavg(&load, 1)
        let report = Report(
            refreshRate: window.screen?.maximumFramesPerSecond ?? 0, effects: "\(shell.motion.effects)",
            material: "\(shell.motion.surfaceMaterial)",
            architecture: Self.architecture, loadAverage: load[0], scenes: scenes, frames: frames, drag: drag,
            probes: MotionProbe.samples().mapValues { $0.map { [$0.time, $0.value] } }, checks: checks, content: content,
            blocks: meter.blocks,
            engineWork: store.space.engine.recordedWork().map {
                Work(start: $0.start, seconds: $0.seconds, origin: $0.origin)
            })
        do {
            try JSONEncoder().encode(report).write(to: output)
        } catch {
            NSLog("Could not save the bench: \(error)")
        }
    }
}

extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}

/// Looks at the answer that is being written on every refresh and counts lines that changed their place or size.
private final class AnswerWatcher {
    private(set) var looks = 0
    private(set) var moved = 0
    private weak var view: AnswerTextView?
    private let window: BrowserWindow
    private var lines: [CGRect] = []
    private var top: CGFloat?

    init(window: BrowserWindow) { self.window = window }

    func look() {
        if view?.window == nil { view = find(in: window.contentView); lines = []; top = nil }
        guard let view, let manager = view.layoutManager, view.textStorage?.length ?? 0 > 0 else { return }
        looks += 1
        var now: [CGRect] = []
        manager.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: manager.numberOfGlyphs)) { _, used, _, _, _ in
            now.append(used)
        }
        // The last line may still grow to the right, but its height and beginning hold.
        for (old, new) in zip(lines, now) where old.minX != new.minX || old.minY != new.minY || new.width < old.width {
            moved += 1
        }
        if now.count < lines.count { moved += 1 }
        lines = now
        let place = view.convert(CGPoint.zero, to: view.enclosingScrollView?.documentView).y
        if let top, abs(top - place) > 0.5 { moved += 1 }
        top = place
    }

    private func find(in view: NSView?) -> AnswerTextView? {
        guard let view, !view.isHidden else { return nil }
        if let found = view as? AnswerTextView { return found }
        return view.subviews.lazy.compactMap { self.find(in: $0) }.first
    }
}

/// How long the main thread works before it rests again. More than 4 ms during a movement can cost a frame.
private enum MainThreadWatch {
    static func start() {
        guard MotionProbe.isOn else { return }
        var woke = CACurrentMediaTime()
        let observer = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity([.afterWaiting, .beforeWaiting]).rawValue, true, .max
        ) { _, activity in
            let now = CACurrentMediaTime()
            if activity == .afterWaiting { woke = now } else { MotionProbe.record("mainThread.ms", (now - woke) * 1000) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }
}

/// Nothing is written anywhere.
private final class PretendDownload: PageDownload {
    let source = URL(string: "https://tides.example/table.pdf")
    weak var delegate: (any PageDownloadDelegate)?
    func cancel() {}
}
