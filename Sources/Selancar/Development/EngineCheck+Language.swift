import AppKit
import SelancarAI
import SelancarCore
import SwiftUI

/// Opens every screen in another language and reads it, as VoiceOver does. With the made-up language of
/// scripts/languages.py every text of ours stands in brackets, so whatever does not is still English.
extension EngineCheck {
    func language() async {
        guard LaunchOptions.languages != nil else { return skip("language", "scripts/check-engine.sh language") }
        AccessibilityTree.listen()
        let isPretend = Language.current.code == "eo"
        check("the app has the language", Language.current.code != "en", Language.current.name)
        check("setup and Settings offer all of them", Languages.all.map(\.code).sorted() == ["en", "eo", "id"])
        shell.ai.set(.all)

        var english: [String] = [], cut: [String] = [], read: [String: Int] = [:], marks = 0
        // Tabs on both sides, and the smallest window there is.
        for (tabs, size) in [
            (TabLayout.vertical, NSSize(width: 1100, height: 760)), (.horizontal, NSSize(width: 1100, height: 760)),
            (.horizontal, window.contentMinSize), (.vertical, window.contentMinSize),
        ] {
            shell.look.set(tabs)
            window.setContentSize(size)
            let small = size == window.contentMinSize ? "small " : ""
            for (name, open, close) in screens {
                if LaunchOptions.has("--say-screens") { FileHandle.standardError.write(Data("screen \(name)\n".utf8)) }
                open()
                await pause(0.9)
                for window in NSApp.windows where window.isVisible {
                    guard let view = window.contentView else { continue }
                    let tree = AccessibilityTree(view)
                    read[name, default: 0] += tree.items.count { $0.name.contains("[") || $0.value.contains("[") }
                    marks += CutOffMeter.count(in: view)
                    english += tree.items.flatMap { item in left(in: [item.name, item.value]).map { "\($0) (\(item.role))" } }.map
                    { "\(name): \($0)" }
                    // A row of the Gallery shows the beginning, and its page all of it.
                    if name.hasPrefix("Gallery") { continue }
                    cut += CutOffMeter.cuts(in: view).compactMap { place in
                        words(at: place, in: tree).map { "\(small)\(name): \($0)" }
                    }
                }
                close()
                await pause(0.4)
            }
        }
        if let menu = NSApp.mainMenu { english += titles(of: menu).flatMap { left(in: [$0]) }.map { "menu bar: \($0)" } }
        if isPretend { report("no text of the browser is English", english) }
        check("words without room are noticed", await isNoticed())
        // The made-up language is much longer than a real one: where it has no room is worth knowing, and not wrong.
        if isPretend { tell("words without room", "\(cut.count)") } else { report("no words are cut off", cut) }
        tell("texts of each screen", read.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        tell("words that were measured", "\(marks)")
    }

    private func isNoticed() async -> Bool {
        let host = NSHostingView(rootView: Text(verbatim: "Words that need more room").words(13).frame(width: 60, height: 20))
        let panel = NSPanel(
            contentRect: CGRect(x: 80, y: 80, width: 80, height: 40), styleMask: .borderless, backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        panel.orderFront(nil)
        defer { panel.close() }
        return await wait(2) { CutOffMeter.cuts(in: host).count == 1 }
    }

    private func report(_ what: String, _ found: [String]) {
        let all = Array(Set(found)).sorted()
        check(what, all.isEmpty, "\(all.count): \(all.prefix(900).joined(separator: " | "))")
    }

    private var screens: [(String, () -> Void, () -> Void)] {
        let nothing = {}
        let shell = shell, window = window
        var all: [(String, () -> Void, () -> Void)] = [
            ("page", nothing, nothing),
            ("address bar", { shell.openBar(.address, from: .keyboard) }, { shell.closeBar(from: .keyboard) }),
            ("commands", { shell.openBar(.commands, from: .keyboard) }, { shell.closeBar(from: .keyboard) }),
            ("site panel", { shell.toggleSitePanel(from: .keyboard) }, { shell.toggleSitePanel(from: .keyboard) }),
            ("find", { shell.openFind() }, { shell.closeFind() }),
            ("AI panel", { shell.toggleAssistant(from: .keyboard) }, { shell.toggleAssistant(from: .keyboard) }),
            ("new tab", { shell.store.openNewTab(from: .keyboard) }, nothing),
            ("Customize", { shell.customize(from: .keyboard) }, { shell.customize(from: .keyboard) }),
        ]
        for place in SettingsPlace.allCases { all.append(("Settings \(place)", { shell.openSettings(place) }, nothing)) }
        all.append(("Gallery own macros", { shell.openGallery(.yours(.macros)) }, nothing))
        for part in GalleryAddress.Part.allCases { all.append(("Gallery \(part)", { shell.openGallery(.part(part)) }, nothing)) }
        for page in [LibraryPage.history, .bookmarks, .downloads] {
            all.append(
                ("\(page)", { shell.showLibrary(page) }, { NSApp.windows.first { $0 !== window && $0.isKeyWindow }?.close() }))
        }
        all.append(("routines", { shell.showRoutines() }, { NSApp.windows.first { $0 !== window && $0.isKeyWindow }?.close() }))
        if let windows = shell.windows {
            let ask = OutsideAsk(
                app: "1", name: "Claude Code",
                program: OutsideProgram(
                    path: "/usr/bin/x", name: "Claude Code", maker: nil, team: nil, identifier: nil, runsOthers: false))
            all.append(
                (
                    "another app asks",
                    { windows.outsideWindow.show(OutsideCard(ask: ask, profiles: windows.profiles.all) { _, _ in }) {} },
                    { windows.outsideWindow.hide() }
                ))
        }
        all.append(("setup", { shell.openSetup() }, nothing))
        for step in 1...7 { all.append(("setup \(step)", { window.setup?.next() }, nothing)) }
        all.append(("after setup", { window.setup?.leave() }, nothing))
        return all
    }

    /// What is left of a text when everything that came from the language file is taken out.
    private func left(in texts: [String]) -> [String] {
        texts.filter { text in
            // The page itself, and what macOS calls two symbols that VoiceOver passes over.
            if text.hasPrefix("The first waves arrive") || ["Search", "Globe"].contains(text) { return false }
            var rest = text
            while let part = rest.range(of: #"\[[^\[\]]*\]"#, options: .regularExpression) {
                rest.replaceSubrange(part, with: " ")
            }
            for name in Self.names { rest = rest.replacing(name, with: " ") }
            rest = rest.replacing(/selancar:[\w\/]+/, with: " ").replacing(
                /(https?:\/\/)?[\w-]+(\.[\w-]+)+(:\d+)?(\/\S*)?/, with: " ")
            // How a skill is called in the input, which is made from its name.
            rest = rest.replacing(/\/[a-z0-9-]+/, with: " ")
            // How a date is written comes from macOS, which does not know the made-up language.
            rest = rest.replacing(/(Mon|Tues|Wednes|Thurs|Fri|Satur|Sun)day, \d+ \w+ \d+/, with: " ")
            return rest.contains(/[A-Za-z]{3,}/)
        }
    }

    /// Names, which are the same in every language, and what the pages of the check say.
    private static let names: [String] = [
        "Selancar", "Tide tables", "macOS", "Bahasa Indonesia", "English", "Pretend", "Bing", "Brave Search", "DuckDuckGo",
        "Ecosia",
        "Google", "Startpage", "Antigravity", "Claude Code", "Claude", "Codex", "Grok Build", "Muse", "OpenCode", "Test model",
        "ombak-1", "Arc",
        "Brave", "Chrome", "Dia", "Edge", "Firefox", "Opera", "Safari", "Vivaldi", "Zen",
        // From the pages and the made-up browser.
        "Wind forecast", "Travel", "Work", "Reef", "Tides", "Wind", "What makes a good first wave?", ", resized 1 times",
        ", resized 2 times",
        // From macOS, in its own language.
        "AutoFill", "Start Dictation…", "Downloads",
    ]

    /// Only our own words. A name, an address or the title of a page may end in dots.
    private func words(at place: CGRect, in tree: AccessibilityTree) -> String? {
        let point = CGPoint(x: place.midX, y: place.midY)
        let here = tree.items.filter { $0.frame.contains(point) }.min {
            $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height
        }
        guard let here else { return "\(place.integral)" }
        let text = here.name.isEmpty ? here.value : here.name
        return "\(text.prefix(60)) (\(Int(place.width)) wide)"
    }

    private func titles(of menu: NSMenu) -> [String] {
        menu.items.flatMap { item in
            // The rest is from macOS, which speaks its own language.
            (item.target == nil && item.submenu == nil ? [] : [item.title]) + (item.submenu.map(titles) ?? [])
        }
    }
}
