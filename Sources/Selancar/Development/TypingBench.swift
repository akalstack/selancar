import AppKit
import SelancarCore
import SwiftUI

/// Types in every input, one letter after the other on a clock of its own, and writes down when each could be seen.
///
///     Selancar --type-bench out.json [--much] [--busy] [--only address,chat] [--pages http://127.0.0.1:8124]
///
/// `--much` makes up 300 tabs, 100,000 pages in history, 2,000 bookmarks and 200 chats. `--busy` has a page that loads
/// again and again, and an AI that writes.
final class TypingBench {
    struct Letter: Codable {
        /// From the key to the end of the turn of the main thread that sent the letter to the screen, in milliseconds.
        var shown: Double
        /// The part of it in which the main thread itself computed. The rest was waiting, such as for a busy Mac.
        var computed: Double
        /// What the main thread did until the next key, in milliseconds, and the longest piece of it.
        var work: Double
        var longest: Double
    }
    struct Scene: Codable {
        var name: String
        var letters: [Letter]
        var views: [String: Int]
        /// Keys that never became a letter.
        var lost: Int
    }
    private struct Report: Codable {
        var isMuch: Bool
        var isBusy: Bool
        var refreshRate: Int
        var loadBefore: Double
        var loadAfter: Double
        var scenes: [Scene]
    }

    private static var running: TypingBench?
    private let center: WindowCenter
    private let shell: ShellModel
    private let window: BrowserWindow
    private let output: URL
    private let isMuch = LaunchOptions.has("--much")
    private let isBusy = LaunchOptions.has("--busy")
    private let only = LaunchOptions.value(after: "--only").map { Set($0.split(separator: ",").map(String.init)) }
    private let pages = LaunchOptions.localPages ?? URL(string: "http://127.0.0.1:8124")!
    private let meter = MainThreadMeter()
    private var scenes: [Scene] = []
    private var pressed: [Double] = []
    private var typed: [Double] = []
    /// How long the main thread had computed when a key came, and when its letter was sent to the screen.
    private var clocks: (pressed: [Double], shown: [Double]) = ([], [])
    private var shown: [Double] = []
    private var observer: CFRunLoopObserver?

    static func startIfRequested(center: WindowCenter, shell: ShellModel, window: BrowserWindow) {
        guard let output = LaunchOptions.value(after: "--type-bench") else { return }
        MotionBench.pretendToBeActive(window)
        let bench = TypingBench(center: center, shell: shell, window: window, output: URL(filePath: output))
        running = bench
        Task { await bench.run() }
    }

    private init(center: WindowCenter, shell: ShellModel, window: BrowserWindow, output: URL) {
        (self.center, self.shell, self.window, self.output) = (center, shell, window, output)
    }

    private static var computed: Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }

    private static var load: Double {
        var all = [0.0]
        getloadavg(&all, 1)
        return all[0]
    }

    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds), tolerance: .zero) }

    // MARK: Made-up data

    private static let words = [
        "tide", "wave", "board", "reef", "wind", "coast", "train", "forecast", "wax", "swell", "github", "issue", "report", "map",
        "music", "recipe", "garden", "ticket", "paper", "light",
    ]

    private nonisolated static func title(_ index: Int, _ words: [String]) -> String {
        "\(words[index % words.count].capitalized) \(words[(index / 7) % words.count]) and \(words[(index / 3) % words.count]) \(index)"
    }

    @concurrent private nonisolated static func entries(_ count: Int, _ words: [String]) async -> [HistoryEntry] {
        (0..<count).map { index in
            HistoryEntry(
                url: URL(
                    string:
                        "https://\(words[index % words.count])\(index % 900).example/\(words[(index / 5) % words.count])/\(index)"
                )!,
                title: title(index, words), visits: 1 + index % 9, last: Date(timeIntervalSinceNow: Double(-index * 60)))
        }
    }

    private func fill() async {
        let words = Self.words, store = shell.store
        _ = await shell.space.library.add(Self.entries(isMuch ? 100_000 : 40, words))
        let marks = (0..<(isMuch ? 2000 : 10)).map {
            Bookmark(Self.title($0 * 3, words), url: URL(string: "https://mark\($0).example/\(words[$0 % words.count])")!)
        }
        shell.space.library.shelf.change { _ = $0.merge([Bookmark(folder: "Made up", marks)]) }
        for index in 0..<(isMuch ? 299 : 4) {
            store.addSleeping(
                URL(string: "https://tab\(index).example/\(words[index % words.count])")!, title: Self.title(index * 11, words),
                asApp: false)
        }
        for index in 0..<(isMuch ? 200 : 3) {
            var chat = Chat(question: Self.title(index * 5, words), at: Date(timeIntervalSinceNow: Double(-index * 4000)))
            chat.apply(.text("The answer to this one."), at: .now)
            chat.finish(at: Date(timeIntervalSinceNow: Double(-index * 4000)))
            shell.chats?.put(chat)
        }
    }

    // MARK: Typing

    private func press(_ character: String, code: UInt16, repeats: Bool, in window: NSWindow) {
        guard
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: character, charactersIgnoringModifiers: character,
                isARepeat: repeats, keyCode: code)
        else { return }
        if window === self.window { NSApp.sendEvent(event) } else { window.sendEvent(event) }
    }

    /// The keys come from another thread, as those of a keyboard do: a main thread that is busy does not delay the clock.
    private func type(_ text: String, every seconds: Double, repeats: Bool, in window: NSWindow) async {
        let letters = text.map(String.init)
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            let press: @MainActor @Sendable (Int, Double) -> Void = { [self] index, time in
                pressed.append(time)
                clocks.pressed.append(Self.computed)
                self.press(letters[index], code: 200, repeats: repeats && index > 0, in: window)
                if index == letters.count - 1 { done.resume() }
            }
            Thread.detachNewThread {
                let start = CACurrentMediaTime() + 0.05
                for index in letters.indices {
                    let time = start + Double(index) * seconds
                    Thread.sleep(forTimeInterval: max(0, time - CACurrentMediaTime()))
                    let now = CACurrentMediaTime()
                    DispatchQueue.main.async { press(index, now) }
                }
            }
        }
        await pause(0.4)
    }

    private func scene(
        _ name: String, _ text: String, every seconds: Double = 0.09, repeats: Bool = false, in other: NSWindow? = nil,
        prepare: () async -> Void
    ) async {
        guard only?.contains(name) != false else { return }
        await prepare()
        await pause(0.7)
        (pressed, typed, shown, clocks) = ([], [], [], ([], []))
        let first = meter.blocks.count
        WorkCount.start()
        _ = WorkCount.take()
        await type(text, every: seconds, repeats: repeats, in: other ?? window)
        let views = WorkCount.take().views
        WorkCount.stop()
        let blocks = meter.blocks[first...]
        let letters = zip(pressed, shown).enumerated().map { index, pair -> Letter in
            let end = pressed.indices.contains(index + 1) ? pressed[index + 1] : pair.0 + 0.3
            let own = blocks.filter { $0.start + $0.seconds > pair.0 && $0.start < end }
            return Letter(
                shown: (pair.1 - pair.0) * 1000, computed: (clocks.shown[index] - clocks.pressed[index]) * 1000,
                work: own.reduce(0) { $0 + $1.seconds } * 1000,
                longest: (own.map(\.seconds).max() ?? 0) * 1000)
        }
        scenes.append(Scene(name: name, letters: letters, views: views, lost: pressed.count - shown.count))
        report(scenes[scenes.count - 1])
    }

    private func report(_ scene: Scene) {
        func of(_ part: Double, _ values: [Double]) -> Double {
            let sorted = values.sorted()
            return sorted.isEmpty ? -1 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * part))]
        }
        let shown = scene.letters.map(\.shown), computed = scene.letters.map(\.computed), work = scene.letters.map(\.work)
        let limit = 2000.0 / Double(refreshRate)
        print(
            String(
                format:
                    "%@ %3d letters  shown %5.1f %5.1f %5.1f ms  late %2d  computed %5.1f %5.1f ms  work %5.1f %5.1f ms  longest %5.1f ms  lost %d",
                scene.name.padding(toLength: 18, withPad: " ", startingAt: 0), scene.letters.count, of(0.5, shown),
                of(0.95, shown),
                of(1, shown), shown.count { $0 > limit }, of(0.5, computed), of(1, computed), of(0.5, work), of(1, work),
                of(1, scene.letters.map(\.longest)),
                scene.lost)
        )
        fflush(stdout)
    }

    private var refreshRate: Int { window.screen?.maximumFramesPerSecond ?? 60 }

    private func field(in view: NSView?) -> NSTextField? {
        guard let view else { return nil }
        if let field = view as? NSTextField, field.isEditable { return field }
        return view.subviews.lazy.compactMap { self.field(in: $0) }.first
    }

    /// Another window of the app, such as the library, or Settings in its tab, with the keyboard in its first field.
    private func otherWindow() async -> NSWindow? {
        await pause(1.2)
        if let settings = shell.settingsTab {
            if let field = field(in: settings.view) { window.makeFirstResponder(field) }
            return window
        }
        let other = NSApp.windows.first { $0 !== window && $0.isVisible && $0.frame.width > 200 }
        if let field = field(in: other?.contentView) { other?.makeFirstResponder(field) }
        return other
    }

    // MARK: All of it

    private func run() async {
        observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, .max) {
            [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self, !self.typed.isEmpty else { return }
                self.shown += self.typed.map { _ in CACurrentMediaTime() }
                self.clocks.shown += self.typed.map { _ in Self.computed }
                self.typed = []
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        let token = NotificationCenter.default.addObserver(
            forName: NSText.didChangeNotification, object: nil, queue: nil
        ) { [weak self] _ in MainActor.assumeIsolated { self?.typed.append(CACurrentMediaTime()) } }
        defer { NotificationCenter.default.removeObserver(token) }
        let before = Self.load
        await fill()
        meter.start()
        let store = shell.store
        let page = store.open(pages.appending(path: isBusy ? "reloading/1" : "page/1"), from: .keyboard)
        await pause(2.5)
        let sentence = "tide board forecast github issue"

        await scene("address", sentence) { shell.openBar(.address, from: .keyboard) }
        shell.closeBar(from: .keyboard)
        await scene("address held", String(repeating: "a", count: 40), every: 0.033, repeats: true) {
            shell.openBar(.address, from: .keyboard)
        }
        shell.closeBar(from: .keyboard)
        await scene("commands", sentence) { shell.openBar(.commands, from: .keyboard) }
        shell.closeBar(from: .keyboard)
        await scene("find", sentence) { shell.openFind() }
        shell.closeFind()

        await scene("panel", "What about the tide on this page") {
            shell.toggleAssistant(from: .keyboard)
            if isBusy { shell.ask("Explain how waves form"); await pause(0.5) }
        }
        await scene("mention", "@tide wave") {
            shell.focusForView(); shell.stage?.focusInput(selectingAll: true)
        }
        await scene("skills", "/sum up a page") {
            shell.stage?.focusInput(selectingAll: true)
        }
        await scene("tab list", "tide board") {
            shell.stage?.focusInput(selectingAll: true)
            shell.tab?.input.text = ""
            shell.togglePicker(.tabs)
        }
        shell.closePicker()
        await scene("tasks", "tide board") {
            shell.toggleList(from: .keyboard)
            await pause(0.4)
            shell.stage?.focusTasks()
        }
        shell.taskSearch.query = ""
        shell.toggleList(from: .keyboard)
        shell.toggleAssistant(from: .keyboard)

        await scene("new tab", sentence) { shell.perform(.newTab, from: .keyboard) }
        shell.tab?.input.clear()
        await scene("new tab held", String(repeating: "a", count: 40), every: 0.033, repeats: true) {
            shell.focusForView()
        }
        shell.tab?.input.clear()
        await scene("chat", "What about the tide on this page") {
            shell.ask("Explain how waves form")
            await pause(isBusy ? 0.5 : 4)
        }
        let lines = (1...500).map { "Line \($0) of a long text that somebody wrote about waves" }.joined(separator: "\n")
        await scene("chat 500 lines", "and more") {
            shell.tab?.input.text = lines
            await pause(0.3)
            shell.stage?.focusInput(selectingAll: false)
        }
        shell.tab?.input.clear()

        store.select(page, from: .keyboard)
        await scene("group name", "Tide tables of the week") {
            shell.group([page], from: .keyboard)
            await pause(0.5)
            store.renamedGroup = store.tabs[page]?.groupID
        }
        store.renamedGroup = nil
        for (name, open) in [
            ("library history", { self.shell.showLibrary(.history) }),
            ("library bookmarks", { self.shell.showLibrary(.bookmarks) }),
            ("settings profile", { self.shell.openSettings(.profiles) }),
        ] as [(String, () -> Void)] where only?.contains(name) != false {
            open()
            let other = await otherWindow()
            await scene(name, "tide board", in: other) {}
            if other === window { store.activeID.map { store.close($0, from: .keyboard) } } else { other?.close() }
            await pause(0.3)
        }

        meter.stop()
        let report = Report(
            isMuch: isMuch, isBusy: isBusy, refreshRate: refreshRate, loadBefore: before, loadAfter: Self.load, scenes: scenes)
        try? JSONEncoder().encode(report).write(to: output)
        print(String(format: "%d Hz, load %.1f to %.1f", refreshRate, report.loadBefore, report.loadAfter))
        fflush(stdout)
        Rehearsal.quit()
    }
}
