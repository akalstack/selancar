import AppKit
import SelancarCore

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
    }

    private var frames: [Frame] = []
    private var scenes: [Scene] = []
    private var drag: [DragSample] = []
    private var moves: [[Double]] = []
    private var checks: [String: Bool] = [:]
    private var link: CADisplayLink?
    private var metronome: CALayer?

    private static var running: MotionBench?

    static func startIfRequested(shell: ShellModel, window: BrowserWindow) {
        let arguments = CommandLine.arguments
        func value(after name: String) -> String? {
            arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        if let choice = value(after: "--motion").flatMap(MotionSettings.Choice.init) { shell.motion.override(choice) }
        if arguments.contains("--no-glass") { shell.motion.allowsGlass = false }
        if let name = value(after: "--appearance").flatMap(Appearance.init) { name.apply() }
        guard let output = value(after: "--bench") else {
            for argument in arguments.dropFirst() where argument.hasPrefix("http") {
                if let url = URL(string: argument) { shell.store.open(url, from: .keyboard) }
            }
            // Opens the floating parts, to look at them over a page.
            if arguments.contains("--pose") {
                Task {
                    pretendToBeActive(window)
                    try? await Task.sleep(for: .seconds(3), tolerance: .zero)
                    if value(after: "--pose") == "page" { return }
                    if value(after: "--pose") == "settings" { return shell.perform(.settings, from: .keyboard) }
                    shell.toggleAssistant(from: .keyboard)
                    shell.openBar(.newTab, from: .keyboard)
                }
            }
            return
        }
        if arguments.contains("--probe") { MotionProbe.start() }
        let bench = MotionBench(
            shell: shell, window: window, output: URL(fileURLWithPath: output),
            pages: URL(string: value(after: "--pages") ?? "http://127.0.0.1:8124")!)
        if arguments.contains("--metronome") { bench.addMetronome() }
        pretendToBeActive(window)
        running = bench
        Task { await bench.run() }
    }

    private static func pretendToBeActive(_ window: BrowserWindow) {
        window.pretendsToBeActive = true
        (NSApp as? BrowserApplication)?.pretendsToBeActive = true
        // Said out loud, or SwiftUI finds out during the first click and takes it as the one that activates.
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        NotificationCenter.default.post(name: NSWindow.didBecomeMainNotification, object: window)
    }

    private init(shell: ShellModel, window: BrowserWindow, output: URL, pages: URL) {
        self.shell = shell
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
    }

    private func run() async {
        // Without this, macOS slows the timers of an app in the background and the pointer moves in steps.
        let activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .latencyCritical], reason: "Measuring motion")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        // Runs one group of movements, such as "surfaces", while working on it.
        let only = CommandLine.arguments.firstIndex(of: "--only").map { CommandLine.arguments[$0 + 1] }
        for index in 0..<6 { store.open(pages.appending(path: "page/\(index)"), activate: index == 0, from: .keyboard) }
        await pause(2.5)
        let link = window.displayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
        // The first click in an inactive window only activates it, as in any Mac app.
        click(CGPoint(x: layout.sidebar.midX, y: layout.sidebar.maxY - 40))
        await pause(0.5)

        if only == nil || only == "tabs" { await tabScenes() }
        if only == nil || only == "drag" { await dragScenes() }
        if only == nil || only == "surfaces" { await surfaceScenes() }
        if only == nil || only == "loading" { await loadingScene() }
        await idle()

        link.invalidate()
        save()
        NSApp.terminate(nil)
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
            for index in 6..<8 { store.open(pages.appending(path: "page/\(index)"), from: .pointer); moved(); await pause(0.6) }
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

    private func surfaceScenes() async {
        await scene("AI panel open and close") { _ in
            for _ in 0..<4 { click(layout.assistantButton.center); await pause(0.9) }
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
            for _ in 0..<2 { click(layout.sidebarButton.center); await pause(0.8) }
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
            check("Cmd+T opens the bar for a new tab", shell.bar.isOpen && shell.bar.mode == .newTab)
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
            check("letters typed right after Cmd+T are not lost", shell.bar.text == "hi")
            key("\u{1B}", code: 53, modifiers: [])
            await pause(0.3)
            check("Escape closes the bar", !shell.bar.isOpen)
        }
    }

    private func loadingScene() async {
        await scene("Loading") { _ in
            store.activePage?.engine.load(pages.appending(path: "slow"))
            moves.append([CACurrentMediaTime(), CACurrentMediaTime() + 3])
            await pause(4.5)
            check("slow page finished", store.activePage?.isLoading == false)
        }
    }

    private func idle() async {
        await scene("Nothing moves") { _ in await pause(1) }
    }

    // MARK: Helpers

    private var layout: ShellLayout {
        ShellLayout(
            window: window.contentView?.bounds.size ?? .zero,
            isSidebarOpen: shell.isSidebarOpen, isAssistantOpen: shell.isAssistantOpen)
    }

    private func scene(_ name: String, _ body: (inout Scene) async -> Void) async {
        var scene = Scene(name: name, start: CACurrentMediaTime())
        let layouts = PageHostView.layoutCount
        moves = []
        await body(&scene)
        scene.moves = moves
        scene.end = CACurrentMediaTime()
        scene.pageLayouts = PageHostView.layoutCount - layouts
        scenes.append(scene)
        await pause(0.35)
    }

    private func interrupt(_ scene: inout Scene) { scene.interruptions.append(CACurrentMediaTime()) }

    private func check(_ name: String, _ passed: Bool) { checks[name] = (checks[name] ?? true) && passed }

    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds), tolerance: .zero) }

    private func center(ofTab index: Int) -> CGPoint { center(of: store.tabs.tabs[index].id) }

    private func center(of id: TabID) -> CGPoint {
        let frames = Sidebar.arrangement.frames(pinned: store.tabs.pinned.map(\.id), regular: store.tabs.regular.map(\.id))
        let frame = frames.tabs[id] ?? .zero
        return CGPoint(x: frame.midX + ShellLayout.margin + Sidebar.inset, y: frame.midY + ShellLayout.toolbarHeight)
    }

    private func click(tab index: Int) { click(center(ofTab: index)) }

    /// Springs here look settled after 0.4 seconds.
    private func moved(since start: Double = CACurrentMediaTime()) { moves.append([start, CACurrentMediaTime() + 0.4]) }

    private func click(_ point: CGPoint) {
        moved()
        mouse(.leftMouseDown, point)
        mouse(.leftMouseUp, point)
    }

    private func mouse(_ type: NSEvent.EventType, _ point: CGPoint) {
        let height = window.contentView?.bounds.height ?? 0
        guard
            let event = NSEvent.mouseEvent(
                with: type, location: CGPoint(x: point.x, y: height - point.y), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)
        else { return }
        NSApp.postEvent(event, atStart: false)
    }

    private func key(_ character: String, code: UInt16 = 0, modifiers: NSEvent.ModifierFlags = .command) {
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
                drag.append(DragSample(time: CACurrentMediaTime(), pointer: point.y))
                mouse(.leftMouseDragged, point)
                if t >= 1 { break }
                await pause(0.008)
            }
            origin.x += leg.x
            origin.y += leg.y
        }
        mouse(.leftMouseUp, origin)
        moved(since: pressed)
    }

    private func save() {
        #if arch(arm64)
            let architecture = "arm64"
        #else
            let architecture = "x86_64"
        #endif
        var load = [0.0]
        getloadavg(&load, 1)
        let report = Report(
            refreshRate: window.screen?.maximumFramesPerSecond ?? 0, effects: "\(shell.motion.effects)",
            material: "\(shell.motion.surfaceMaterial)",
            architecture: architecture, loadAverage: load[0], scenes: scenes, frames: frames, drag: drag,
            probes: MotionProbe.samples().mapValues { $0.map { [$0.time, $0.value] } }, checks: checks)
        do {
            try JSONEncoder().encode(report).write(to: output)
        } catch {
            NSLog("Could not save the bench: \(error)")
        }
    }
}

extension CGRect {
    fileprivate var center: CGPoint { CGPoint(x: midX, y: midY) }
}
