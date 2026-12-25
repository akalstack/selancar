import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import SwiftUI

/// Plays a list of steps in the real window and takes pictures of it.
///
///     Selancar --steps "type:how do waves form; enter; wait:2; shot:/tmp/chat.png; quit"
enum Rehearsal {
    /// Where the pretend pointer is while it holds something.
    private static var held = CGPoint.zero

    private static func passkey(_ what: String, _ shell: ShellModel) async {
        guard let engine = shell.space.engine.passwords as? any PasskeyEngine else { return print("passkeys none") }
        switch what {
        case "agree":
            // This Mac or its passkey where there is a choice, and otherwise the main button, like a person who agrees.
            for _ in 0..<40 {
                await pause(0.2)
                guard let page = shell.store.activePage, let sheet = page.sheet, sheet.shown.isBusy != true else { continue }
                let shown = sheet.shown
                if let row = shown.rows.firstIndex(where: { $0.kind == .mac || $0.kind == .passkey }) {
                    print("passkey row \(shown.rows[row].title)")
                    shell.answer(sheet, of: page, .row(row))
                } else if shown.canAccept == true {
                    print("passkey card \(shown.staysHere == true ? "says it stays here" : shown.title)")
                    shell.answer(sheet, of: page, .accept(Secret("")))
                }
            }
        case "offers":
            let rows = shell.store.activePage?.sheet?.shown.rows.map(\.kind.rawValue) ?? []
            print("passkey offers \(rows.contains("mac") || rows.contains("passkey") ? "this Mac" : "no Mac")")
        case "ai":
            // As if a task had begun to work in this page.
            guard let page = shell.store.activePage, let control = page.engine as? any PageControl else { return }
            control.isControlled = true
            page.engine.reload()
        case "delete": print("passkeys deleted", (try? await engine.deletePasskeys()) != nil)
        default:
            let found = try? await engine.savedPasskeys()
            print("passkeys \(found?.count ?? -1) \(found?.passkeys.map { "\($0.site) \($0.name)" } ?? [])")
        }
    }

    static func startIfRequested(center: WindowCenter, shell: ShellModel, window: BrowserWindow) {
        guard let steps = LaunchOptions.value(after: "--steps") else { return }
        MotionBench.pretendToBeActive(window)
        // What is copied on the way leaves the clipboard of the person alone.
        Clipboard.board = .withUniqueName()
        Task {
            var shell = shell, window = window
            await pause(0.8)
            for step in steps.split(separator: ";") {
                let parts = step.trimmingCharacters(in: .whitespaces).split(separator: ":", maxSplits: 1).map(String.init)
                await play(parts[0], parts.count > 1 ? parts[1] : "", shell, window)
                // A new window is the one the next steps are about.
                if let front = center.front, front !== shell,
                    let next = center.windows.first(where: { $0.shell === front })?.window
                {
                    shell = front
                    window = next
                    MotionBench.pretendToBeActive(window)
                }
            }
        }
    }

    /// Not from inside a task: what is saved on the way out needs the main queue.
    static func quit() { RunLoop.main.perform { MainActor.assumeIsolated { NSApp.terminate(nil) } } }

    /// The window over the browser, such as the library, or the sheet on it. Without one the browser, with Settings in a tab.
    private static func front(of window: NSWindow) -> NSWindow? {
        let others = NSApp.windows.filter { $0 !== window && $0.isVisible && $0.frame.width > 200 }
        // Chromium has windows of its own that are never seen.
        return others.first { $0.sheetParent != nil } ?? others.first ?? window
    }

    @discardableResult
    private static func pretend(_ kind: String, _ index: Int, _ shell: ShellModel) -> ChatID {
        let titles = [
            "Compare the three boards", "Find a train to the coast", "Book a table for four", "Tide times for Saturday",
            "Collect prices for wax", "Summarize the forecast", "What is a point break?", "Plan three days by the sea",
        ]
        let words = [
            "Reading 3 pages", "Comparing times", "Waits for your answer", "Reading the forecast", "Reading Board shapes",
        ]
        let date = Date.now.addingTimeInterval(Double(index) * -4000)
        var chat = Chat(question: titles[index % titles.count], at: date)
        switch kind {
        case "working": chat.apply(.status(words[index % words.count]), at: date)
        case "asks":
            chat.request(ChatRequest(.question, "Which time suits you?", options: ["19:00", "20:30"]), at: date)
        default:
            chat.apply(.text("The answer to this one."), at: date)
            chat.finish(at: date)
        }
        shell.chats?.put(chat)
        if kind == "news" { shell.chats?.models[chat.id]?.setNews(true) }
        return chat.id
    }

    private static func showCard(_ kind: String, _ shell: ShellModel) {
        guard let page = shell.store.activePage, let tab = shell.store.activeID, let url = page.url else { return }
        (page.passwordQuestion, page.suggestions, shell.playbackOffer) = (nil, nil, nil)
        switch kind {
        case "password", "newPassword":
            page.passwordQuestion = PasswordQuestion(
                id: 1, isUpdate: kind == "newPassword", site: url.absoluteString, username: "ann@example.com")
        case "names":
            var names = PasswordSuggestions(
                rows: [.init(name: "ann@example.com"), .init(name: "ann.work@example.com")],
                field: CGRect(x: 60, y: 120, width: 280, height: 36))
            names.selected = 0
            page.suggestions = names
        case "playback": shell.playbackOffer = PlaybackOffer(tab: tab, place: url.playbackHost)
        case "extension":
            shell.space.extensions.take(
                .asks(
                    ExtensionQuestion(
                        id: 1, kind: .install, name: "Tide Table",
                        permissions: [
                            ExtensionPermission(text: "Read and change what you see on all sites"),
                            ExtensionPermission(text: "Show notifications"),
                            ExtensionPermission(text: "Know which tabs are open"),
                        ])))
        case "offline": page.pretend(.couldNotLoad(url, reason: "ERR_INTERNET_DISCONNECTED"))
        case "notPrivate": page.pretend(.couldNotLoad(url, reason: "ERR_CERT_DATE_INVALID"))
        case "crashed": page.pretend(.crashed)
        case let name where name.hasPrefix("warning:"):
            let kind = PageWarning.Kind.allCases.first { "\($0)" == name.dropFirst(8) } ?? .phishing
            page.pretend(.stopped(url, PageWarning(kind, canOpen: kind != .clock)))
        case "noExtension": shell.space.extensions.questions.first.map { shell.answer($0, false) }
        default: break
        }
    }

    private static func play(_ name: String, _ value: String, _ shell: ShellModel, _ window: BrowserWindow) async {
        let numbers = value.split(separator: ",").compactMap { Double($0) }
        switch name {
        case "frames": Camera.takeFrames(of: window.windowNumber, in: value)
        // As if the person had answered this site before: "answered:camera,-location"
        case "answered":
            guard let origin = shell.store.activePage?.url.flatMap(SiteRules.origin) else { break }
            for name in value.split(separator: ",") {
                guard let kind = SitePermission(rawValue: name.filter { $0 != "-" }) else { continue }
                shell.space.sites.setPermission(!name.hasPrefix("-"), [kind], for: origin)
            }
        case "wait": await pause(Double(value) ?? 1)
        // One made-up entry in a part of the Keychain that only Selancar may use, for scripts/check-keychain.sh.
        case "guarded":
            let words = value.split(separator: ",").map(String.init)
            guard words.count == 2, let group = KeychainKeys.group(words[1]) else { return print("guarded no group") }
            let keys = KeychainKeys(service: "com.akalstack.selancar.check", label: "Selancar check", group: group)
            if words[0] == "write" { print("guarded write", keys.write(id: "made-up", key: "Harbour")) }
            if words[0] == "remove" { keys.remove(id: "made-up") }
            print("guarded", keys.read(id: "made-up") ?? "nothing")
        case "privately":
            if let url = URL(string: value) {
                shell.windows?.openPrivate(from: shell.space).shell.store.open(url, from: .keyboard)
            }
        // The passkeys of this Mac on a made-up page: who may, and that they last.
        case "passkey": await passkey(value, shell)
        case "type":
            for character in value {
                MotionBench.key(String(character), code: 200, modifiers: [], in: window)
                await pause(0.02)
            }
        case "enter": MotionBench.key("\r", code: 36, modifiers: [], in: window)
        case "tab": MotionBench.key("\t", code: 48, modifiers: [], in: window)
        case "escape": MotionBench.key("\u{1B}", code: 53, modifiers: [], in: window)
        case "down": MotionBench.key("\u{F701}", code: 125, modifiers: [], in: window)
        case "right": MotionBench.key("\u{F703}", code: 124, modifiers: [], in: window)
        case "command": MotionBench.key(value, modifiers: .command, in: window)
        case "run": if let command = BrowserCommand(rawValue: value) { shell.perform(command, from: .pointer) }
        case "click" where numbers.count == 2: MotionBench.click(CGPoint(x: numbers[0], y: numbers[1]), in: window)
        case "hover" where numbers.count == 2:
            for step in [6.0, 3, 0] {
                MotionBench.hover(CGPoint(x: numbers[0] + step, y: numbers[1]), in: window)
                await pause(0.03)
            }
        case "fullscreen": window.toggleFullScreen(nil)
        case "scroll":
            MotionBench.scroll(
                Int32(numbers.first ?? 0), at: CGPoint(x: numbers.count > 2 ? numbers[1] : 700, y: 400), in: window)
        case "size" where numbers.count == 2:
            window.setContentSize(CGSize(width: numbers[0], height: numbers[1]))
            window.center()
        case "open": if let url = URL(string: value) { shell.store.open(url, from: .keyboard) }
        // The address in view with this at its end: a link of a page that a pretend click cannot reach.
        case "onward":
            if let id = shell.store.tabs.activeID, let now = shell.store.activePage?.url, let url = URL(string: "\(now)\(value)")
            {
                shell.store.load(url, in: id)
            }
        case "ask": shell.ask(value)
        case "asklater": shell.ask(value, waits: true)
        case "sendwaiting": shell.sendWaiting()
        case "stop": shell.stopAnswer()
        // A skill for every page: "skill:Weekly report", or for one site: "skill:Weekly report@example.com"
        case "skill":
            let parts = value.split(separator: "@").map(String.init), title = parts.first ?? ""
            let text = SkillText(title, about: "Use it for \(title).", text: title, sites: Array(parts.dropFirst()))
            _ = await shell.skills?.save(Skills.Draft(text: text))
        case "use": if let skill = shell.usableSkills.first(where: { $0.name == value }) { shell.use(skill, from: .pointer) }
        case "skills": shell.openGallery(.part(.added))
        case "chooseSkill": if let id = shell.skills?.all.first(where: { $0.name == value })?.id { shell.openGallery(.skill(id)) }
        case "editSkill":
            if let skill = shell.skills?.chosen { shell.skills?.draft = Skills.Draft(skill: skill, text: skill.skill) }
        case "readSkill": shell.skills?.open(URL(filePath: value))
        // "gallery:connectors", "gallery:item/github"
        case "gallery": shell.openGallery(GalleryAddress(URL(string: "selancar:gallery/\(value)")) ?? .part(.discover))
        // What the person uses for a role, or nothing: "tool:tickets linear"
        case "tool":
            let words = value.split(separator: " ").map(String.init)
            guard let role = words.first, let package = shell.skills?.packages.first(where: { $0.roles.contains(role) }) else {
                return
            }
            shell.choose(words.dropFirst().first.flatMap { shell.skills?.book[service: $0] }, for: role, in: package)
        // Sets it up without its sign-ins, and says how it is: "package:office"
        case "package":
            guard let package = shell.package(value) else { return print("no such package") }
            await shell.setUp(package, wanted: Set(package.skills.map(PackagePart.skill)))
            print("  package", shell.state(of: package), shell.services(of: package).map(\.name))
        case "readAddress": await shell.skills?.open(address: value)
        // What waits to be read, and "review:add" adds a package.
        case "review":
            guard let review = shell.skills?.review else { return print("  no review", shell.skills?.problem ?? "") }
            for found in review.found { print("  found", found.isPackage ? "package" : "skill", found.name) }
            guard let package = review.package else { return }
            print("  package", package.title, package.maker, package.license, package.skills.map(\.skill.title))
            print("  roles", Set(package.skills.flatMap(\.skill.roles)).sorted(), "connectors", package.connectors.map(\.name))
            print("  left out", package.leftOut, package.warnings)
            if value == "add" { print("  added", await shell.add(package, from: review.source, without: [])) }
        // Answers what a skill asks about its services: "place:gmail", or "none"
        case "place":
            guard let question = shell.input?.placeQuestion else { return print("  nothing is asked") }
            print("  asks", question.need?.question ?? "", question.services.map(\.name))
            if value == "none" { shell.answerNone() } else { shell.answerPlace(question.services.first { $0.id == value }) }
        case "action": shell.read(action: URL(filePath: value))
        case "list":
            let kinds: [String: PickerModel.Kind] = [
                "providers": .providers, "permission": .permission, "add": .add, "connectors": .connectors,
                "skills": .skills,
            ]
            shell.togglePicker(kinds[value] ?? .tabs)
        // Adds a connector and waits until it is tested: "connector:python3 connector.py"
        case "connector":
            guard let connectors = shell.center?.connectors else { return print("no AI") }
            do {
                for new in try await connectors.understand(value) { _ = try await connectors.add(new) }
            } catch { print("connector", AICenter.words(error)) }
            for _ in 0..<200 where !connectors.work.isEmpty { await pause(0.05) }
            for connector in connectors.all { print("connector", connector.name, connectors.words(for: connector)) }
            fflush(stdout)
        case "signin": if let first = shell.center?.connectors.all.last { shell.center?.connectors.signIn(first.id) }
        // Which of them this chat may use, by their place in the list: "connect:1,2"
        case "connect":
            for number in numbers where shell.connectorChoices.indices.contains(Int(number) - 1) {
                shell.toggle(shell.connectorChoices[Int(number) - 1])
            }
        // Clicks in Settings, or in the window in front of the browser, from its top left corner.
        case "clickSettings" where numbers.count == 2:
            if let other = front(of: window) {
                let point = CGPoint(x: numbers[0], y: numbers[1])
                MotionBench.mouse(.leftMouseDown, point, in: other)
                MotionBench.mouse(.leftMouseUp, point, in: other)
            }
        case "typeSettings": front(of: window)?.firstResponder?.tryToPerform(#selector(NSText.insertText(_:)), with: value)
        // How far down its longest list is, from its top.
        case "scrollSettings":
            func lists(_ view: NSView) -> [NSScrollView] { (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(lists) }
            let all = front(of: window)?.contentView.map(lists) ?? []
            if let list = all.max(by: { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }) {
                list.contentView.scroll(to: CGPoint(x: 0, y: numbers.first ?? 0))
                list.reflectScrolledClipView(list.contentView)
            }
        // What the person answers on a card, by the words on the button.
        case "answer": if let chat = shell.chat { shell.chats?.answer(value, for: chat.id) }
        // The person's turn is over: "turn:done" or "turn:no".
        case "turn": if let chat = shell.chat { shell.chats?.core?.turnDone(value == "done", for: chat.id) }
        case "remember": _ = await shell.center?.memory.add(value)
        case "notes": await shell.center?.memory.setNotes(NotesFolder(path: value, maySave: true))
        // Chats that are only made up: "chats:working,working,asks,news,past"
        case "chats":
            for (index, kind) in value.split(separator: ",").enumerated() { pretend(String(kind), index, shell) }
        // A made-up task that is on this page: "task:http://…"
        case "task":
            guard let chats = shell.chats, let url = URL(string: value) else { return }
            let id = pretend("working", 4, shell)
            let tab = shell.store.open(url, activate: false, task: chats.task(of: id), from: .pointer)
            chats.attach(tab, to: id)
            chats.setPlace(tab, of: id)
            shell.openChat(id, from: .pointer)
        case "button": shell.pressAssistantButton()
        // The chat of the page in view, whatever the panel shows now.
        case "beside": shell.showPagePanel(from: .pointer)
        case "openTask":
            if let task = shell.chats?.tasks.first(where: { $0.title == value }) { shell.openChat(task.id, from: .pointer) }
        // Over a row of the list of tasks, counted from its top.
        case "hoverTask":
            let frames = window.stage.list?.rows.frames.sorted { $0.value.minY < $1.value.minY } ?? []
            if let n = Int(value), frames.indices.contains(n - 1) { shell.hoveredTask = frames[n - 1].key }
        case "picture": _ = window.stage.picture?.accessibilityPerformPress()
        case "growPicture": if let tab = window.stage.picture?.tab { shell.showPage(ofTask: tab, from: .pointer) }
        case "myPage": shell.showOwnPage(from: .pointer)
        case "panel": shell.finishPanel(at: CGFloat(Double(value) ?? 348))
        case "watch": if let chat = shell.chat { shell.chats?.watch(chat.id) }
        case "used": if let id = shell.store.tabs.activeID { shell.chats?.personUsed(id) }
        case "fold": if let id = shell.store.tabs.groups.first?.id { shell.toggleFold(id, from: .pointer) }
        case "add": shell.add(files: value.split(separator: ",").map { URL(fileURLWithPath: String($0)) })
        case "space": MotionBench.key(" ", code: 49, modifiers: [], in: window)
        // Everything, nothing, or a list: "chat browsing".
        case "ai":
            shell.ai.set(
                value == "all"
                    ? .all : AIFeatures(Set(value.split(separator: " ").compactMap { AIFeature(rawValue: String($0)) })))
        case "tabs": if let tabs = TabLayout(rawValue: value) { shell.look.set(tabs) }
        case "look": if let look = Appearance(rawValue: value) { shell.look.set(look) }
        // As if asked for in the settings of the Mac: "display:contrast,color", or "display:" for none.
        // How much color, from 0 to 1, as the slider has it: "colorAmount:1"
        case "colorAmount": if let amount = Double(value) { shell.space.look.change { $0.amount = amount } }
        case "theme":
            shell.space.look.change { look in
                if let theme = ReadyTheme(rawValue: value) { look.colors = .ready(theme) }
                if let hex = UInt32(value, radix: 16) { look.colors = .own(Blend(Shade(hex))) }
            }
            print("theme", shell.space.look.look.name, shell.space.look.made.isMovedInLight, shell.space.look.made.isMovedInDark)
        // One that comes with Selancar or a kept one: "wear:selancar-night-city"
        case "wear":
            if let theme = shell.space.look.theme(value) { await shell.wear(theme) }
            let look = shell.space.look, side = window.stage.effectiveAppearance.side
            try? await Task.sleep(for: .seconds(1))
            print("wears", look.themes.filter(look.isWearing).map(\.name), look.look.pictures.keys.map(\.rawValue).sorted())
            for place in PicturePlace.allCases {
                if let ready = look.picture(at: place, side) {
                    print(place, ready.image.width, ready.image.height, look.veil(at: place, side))
                }
            }
        case "keeptheme": print("kept", shell.space.look.keep(as: value)?.id ?? "-", shell.space.look.saved.count)
        case "opentheme": await shell.openTheme(at: URL(filePath: value))
        // "style:Quicksand,pixel,0.4"
        case "style":
            let parts = value.split(separator: ",").map(String.init)
            shell.space.look.change { look in
                look.style = LookStyle(
                    font: parts.first.flatMap(ThemeFont.init(name:)) ?? .system,
                    icons: parts.dropFirst().first.flatMap(IconSet.init(rawValue:)) ?? .standard,
                    corners: parts.dropFirst(2).first.flatMap(Double.init) ?? 1)
            }
            print("style", Typeface.font(13, in: shell.space.look.style.font).familyName ?? "-", shell.space.look.style.icons)
        case "background":
            shell.space.look.change { look in
                look.newTab.background =
                    DrawnBackground(rawValue: value).map { .drawn($0) } ?? (value == "plain" ? .plain : .glow)
            }
        case "ownPicture":
            do { try await shell.space.look.usePicture(URL(filePath: value)) } catch { print("picture", error) }
        case "display":
            DisplayNeeds.shared.ask(for: Set(value.split(separator: ",").compactMap { DisplayNeeds.Need(rawValue: String($0)) }))
        case "effects": shell.motion.choice = MotionSettings.Choice(rawValue: value) ?? .automatic
        // The pointer goes to the edge of the window and waits, "edge:off" takes it away.
        case "edge":
            let strip = window.stage.layout.peekStrip
            window.stage.pointer(at: value == "off" ? window.stage.layout.page.center : CGPoint(x: strip.midX, y: strip.midY))
        case "side": if let side = SidebarSide(rawValue: value) { shell.look.set(side) }
        case "width": shell.finishSidebar(at: CGFloat(Double(value) ?? 240))
        case "tabsize": if let size = TabSize(rawValue: value) { shell.look.set(size) }
        // "press:30,80; to:500,300; release" holds something, so a picture can be taken of it.
        case "press" where numbers.count == 2:
            held = CGPoint(x: numbers[0], y: numbers[1])
            window.pretendsToBeActive = true
            MotionBench.mouse(.leftMouseDown, held, in: window)
        case "to" where numbers.count == 2:
            let start = held
            for step in 1...12 {
                let t = Double(step) / 12
                let point = CGPoint(x: start.x + (numbers[0] - start.x) * t, y: start.y + (numbers[1] - start.y) * t)
                MotionBench.mouse(.leftMouseDragged, point, in: window)
                await pause(0.016)
            }
            held = CGPoint(x: numbers[0], y: numbers[1])
        case "release": MotionBench.mouse(.leftMouseUp, held, in: window)
        // Tabs by their number in the list: "select:1,2,3", "group:1,2=Work", "split:1,2"
        case "tab#": if let n = Int(value) { shell.store.select(shortcut: n) }
        case "select":
            let outline = shell.store.outline
            for id in picked(numbers, shell) {
                if let row = outline.row(of: id), !shell.store.selection.ids.contains(id) {
                    shell.store.selection.toggle(row, in: outline, active: shell.store.tabs.activeID)
                }
            }
        case "group":
            let parts = value.split(separator: "=").map(String.init)
            let ids = picked(parts[0].split(separator: ",").compactMap { Double($0) }, shell)
            shell.store.arrange { $0.group(ids, name: parts.count > 1 ? parts[1] : "") }
        // WebKit does not draw a page again while the screen is locked, unless it loads.
        case "repaint":
            for id in shell.split?.panes ?? [shell.store.tabs.activeID].compactMap({ $0 }) {
                shell.store.models[id]?.page?.engine.reload()
            }
            await pause(1.2)
        case "split": shell.openSideBySide(picked(numbers, shell), from: .pointer)
        // As if everything else had not been used for a week.
        case "earlier":
            await shell.store.sweep(days: 3, now: .now.addingTimeInterval(7 * 86_400))
            if value == "open" { shell.store.toggleEarlier(from: .pointer) }
        // Opens links of the page in view in new tabs: "links:4"
        case "links":
            guard let page = shell.store.activePage?.engine, let base = page.state.url else { return }
            for index in 0..<(Int(value) ?? 3) {
                let next = shell.space.engine.makePage()
                next.load(base.deletingLastPathComponent().appending(path: "\(index)"))
                shell.store.page(page, didOpen: next, placement: .background)
            }
        case "app": for id in picked(numbers, shell) { shell.toggleApp(id, from: .keyboard) }
        case "rename": shell.store.renamedGroup = shell.store.tabs.groups.first?.id
        case "bar": shell.openBar(value == "commands" ? .commands : .address, from: .keyboard)
        case "options": shell.openSettings(SettingsPlace(rawValue: value))
        case "engineOptions": shell.openEngineSettings(EngineSetting(rawValue: value))
        case "searchOptions": shell.settingsTab?.model.query = value
        // As after Command-Q with a routine that goes on. Then how it is some seconds later.
        case "iconOnly":
            guard let center = shell.windows else { break }
            await center.background.enter()
            print(
                "only the icon:", center.background.isActive, "work", center.background.hasWork, "windows", center.windows.count)
            fflush(stdout)
            await pause(Double(value) ?? 1)
            print("after that:", center.background.isActive, "windows", center.windows.count)
            fflush(stdout)
        // The same event macOS sends for a click on the Dock.
        case "openedAgain":
            let event = NSAppleEventDescriptor(
                eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEReopenApplication),
                targetDescriptor: NSAppleEventDescriptor(processIdentifier: getpid()),
                returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            _ = try? event.sendEvent(options: .noReply, timeout: 2)
            await pause(2)
            print("opened again, windows", shell.windows?.windows.count ?? -1)
            fflush(stdout)
        case "protect": shell.space.playback?.choose(true, value)
        // Opens this many local pages behind the one in view, a few at a time: "fill:100"
        case "fill":
            guard let pages = LaunchOptions.localPages else { return print("needs --pages") }
            for index in 0..<(Int(value) ?? 10) {
                shell.store.open(pages.appending(path: "page/\(index)"), activate: false, from: .keyboard)
                if index % 5 == 4 { await pause(0.4) }
            }
        // Everything that was not used for the time of the chosen memory saving: "idle:maximum"
        case "idle":
            if let saving = MemorySaving(rawValue: value) {
                let start = ContinuousClock.now
                await shell.store.sleepUnused(saving, now: .now.addingTimeInterval((saving.idle ?? 0) + 60))
                let freed = shell.store.models.values.compactMap(\.saved).reduce(0, +)
                print(
                    "asleep", shell.store.models.values.count(where: \.isAsleep), "freed", freed.bytes, "in",
                    start.duration(to: .now))
                fflush(stdout)
            }
        // Many Apps that sleep, with long and short names. "300", or "300 tabs"
        case "many":
            for index in 0..<(value.split(separator: " ").first.flatMap { Int($0) } ?? 30) {
                let site = ["reef", "tides", "boards", "forecast", "travel"][index % 5]
                shell.store.addSleeping(
                    URL(string: "https://\(site).example/page/\(index)")!,
                    title: index % 7 == 3
                        ? "Everything about \(site), number \(index), with a title that is much longer than any list has room for"
                        : "\(site.capitalized) \(index)",
                    asApp: !value.hasSuffix("tabs"))
            }
        case "slow": shell.motion.isSlow = value != "off"
        case "setup": shell.openSetup()
        // Only the page, as its engine draws it: also right while the screen is locked.
        case "page":
            guard let picture = await shell.store.activePage?.engine.snapshot() else { return print("no picture") }
            try? NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])?.write(to: URL(filePath: value))
        // What the page itself says, also while the screen is locked: "value:document.title"
        case "value":
            let said = try? await (shell.store.activePage?.engine as? any PageActions)?.run("return String(\(value))", [:])
            print(value, "=", said ?? "nothing")
            fflush(stdout)
        case "import": shell.openImport()
        // In setup: "bring:Safari" chooses it, "bringfile:/tmp/export.zip" stands for the file panel.
        case "bring":
            guard let setup = window.setup else { return print("no setup") }
            withAnimation(shell.motion.morph(.setupStep)) { setup.choose(setup.browsers.first { $0.name == value }) }
        case "bringfile": window.setup?.bring(URL(filePath: value))
        // Keeps up with the first profile of Chrome, or looks for news when it does already.
        case "follow":
            guard let follower = shell.windows?.follower else { return }
            if follower.following != nil {
                await follower.update()
            } else if let source = await Importer.profiles(of: ChromeFollower.browser).first {
                follower.follow(source, into: shell.space.profile.id)
            }
            await pause(1)
            let space = shell.space
            print("follows", follower.following?.source.name ?? "nobody", "bookmarks", space.library.bookmarks.pages.map(\.title))
            fflush(stdout)
        // Only shows it. Real updates are tried with scripts/try-update.sh: "update:0.2.0"
        case "update": shell.windows?.updates.pretend(value == "current" ? .upToDate : .ready(value))
        // In a test build: asks for an update, or waits for the one that loads by itself, and says what came of it.
        case "updateCheck": shell.windows?.updates.check()
        case "updateWait":
            guard let updates = shell.windows?.updates else { return }
            for _ in 0..<((Int(value) ?? 20) * 5) {
                await pause(0.2)
                switch updates.state {
                case .ready, .problem, .upToDate: break
                default: continue
                }
                break
            }
            print("update", updates.state, "available", updates.isAvailable)
            fflush(stdout)
        case "updateNow": shell.windows?.updates.restart()
        case "restore": Preferences.startChoice = value == "tabs" ? .lastTabs : .newTab
        case "library":
            let pages: [String: LibraryPage] = ["bookmarks": .bookmarks, "downloads": .downloads]
            shell.showLibrary(pages[value] ?? .history)
        case "find":
            shell.openFind()
            await pause(0.4)
            shell.find.text = value
        // As if the site in view asked. The real question waits for macOS, which asks first: "question:camera microphone"
        case "question":
            guard let page = shell.store.activePage?.engine, let site = page.state.url else { return }
            let kinds = value.split(separator: " ").compactMap { PagePermission(rawValue: String($0)) }
            Task { print("answered", await shell.store.page(page, asksFor: kinds, site: site)) }
            await pause(0.5)
        // The other cards over a page, with made-up content: "card:password"
        case "card": showCard(value, shell)
        // Answers what a site asks for: "decide:yes"
        case "decide": if let question = shell.question { shell.answer(question, value == "yes") }
        case "profile": shell.windows?.addProfile(value)
        case "switch":
            if let next = shell.windows?.profiles.all.first(where: { $0.name == value }) { shell.windows?.show(next.id) }
        // Two fingers on the sidebar, by this many points: "swipe:-150".
        case "swipe":
            let swipe = window.swipe, parts = 24, seconds = shell.motion.isSlow ? 1.8 : 0.3
            swipe.begin(on: window.stage)
            for part in 1...parts {
                swipe.move(by: (numbers.first ?? -150) / Double(parts), at: seconds * Double(part) / Double(parts))
                await pause(seconds / Double(parts))
            }
            swipe.end()
        case "settings": shell.openSettings()
        // Routines that are there at once: "routine:Title|when|site,site|task", with when as click, days, every or page:address
        case "routine":
            let parts = value.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 4, let routines = shell.profile.routines else { return }
            var plan = Routines.empty
            (plan.title, plan.sites, plan.task) = (parts[0], parts[2].split(separator: ",").map(String.init), parts[3])
            if parts[1] == "click" { plan.when = .click }
            if parts[1] == "every" { plan.when = .every(minutes: 120) }
            if parts[1].hasPrefix("page:") { plan.when = .pageChange(url: String(parts[1].dropFirst(5)), minutes: 60, words: "") }
            plan.mayAct = parts[3].contains("buy") || parts[3].contains("fill")
            if let problem = await routines.save(RoutineDraft(plan: plan)) { print("routine:", problem) }
        // "startRoutine:1" runs the first of the list.
        case "startRoutine", "chooseRoutine", "openRun":
            guard let routines = shell.profile.routines, let n = Int(value), routines.all.indices.contains(n - 1) else { return }
            let info = routines.all[n - 1]
            switch name {
            case "startRoutine": routines.start(info.routine.id)
            case "chooseRoutine": routines.chosenID = info.routine.id
            default: if let chat = info.runs.first?.chat { shell.openRun(chat) }
            }
        case "routines": shell.showRoutines()
        case "editRoutine":
            guard let info = shell.profile.routines?.chosen else { return }
            shell.profile.routines?.draft = RoutineDraft(routine: info.routine.id, plan: info.routine.plan)
        case "describe": shell.makeRoutine(from: value)
        case "delete": MotionBench.key("\u{7F}", code: 51, modifiers: [], in: window)
        case "shot", "shotSettings":
            let window = name == "shot" ? window : front(of: window) ?? window
            await shoot(window.windowNumber, value)
        // With everything that lies over the window, such as a menu, a panel or a sheet.
        case "shotScene": Camera.save(Camera.scene(in: window.frame.insetBy(dx: -24, dy: -24)), to: value)
        // One picture for each browser window: "/tmp/two" becomes /tmp/two-1.png and so on.
        case "shotWindows":
            for (index, open) in (shell.windows?.windows ?? []).enumerated() {
                await shoot(open.window.windowNumber, "\(value)-\(index + 1).png")
            }
        // The handles of all edges at once, as if a pointer were on each.
        case "handles":
            let stage = window.stage
            for handle in [stage.sidebarEdge.line, stage.panelEdge?.line].compactMap({ $0 }) + stage.pages.dividers.map(\.line) {
                handle.alphaValue = 1
            }
        case "models":
            for row in shell.picker.models { print(row.id, row.source?.models.count ?? 0, row.kind) }
        // What the player shows, or a button of one of its rows: "media:0 pause", "media:1 float", "media:0 open".
        case "media":
            let words = value.split(separator: " "), player = shell.media
            if let row = words.first.flatMap({ Int($0) }), player.rows.indices.contains(row), let word = words.last {
                let id = player.rows[row]
                switch word {
                case "open": player.show(id)
                case "toggle": player.toggle(id)
                case "next": player.send(.next, to: id)
                case "previous": player.send(.previous, to: id)
                case "jump": player.send(.seek(to: 12), to: id)
                case "microphone": player.send(.microphone, to: id)
                case "camera": player.send(.camera, to: id)
                case "leave": player.send(.hangUp, to: id)
                case "float": player.toggleFloating(id)
                case "close": player.close(id)
                case "go": player.go(to: id)
                default: print("no button \(word)")
                }
            } else {
                print("media", player.rows.count, "rows, height", player.height, player.open == nil ? "closed" : "open")
                for item in player.rows.compactMap({ player.items[$0] }) { print("  row", item.facts) }
                for window in NSApp.windows where window.isVisible && window.level == .floating {
                    print("  floating", window.className, window.frame, window.title)
                }
            }
        // "reader" opens or leaves it, "reader:panel", "reader:paper", "reader:always", "reader:next", "reader:say"
        case "reader":
            switch value {
            case "": shell.perform(.readerView, from: .keyboard)
            case "panel": shell.toggleReaderPanel()
            case "paper": shell.readerLook.colors = .paper
            case "always": shell.setAlwaysReadsHere(true)
            default:
                guard let page = shell.store.activePage, let actions = page.engine as? any PageActions else { return }
                let script =
                    value == "next"
                    ? "document.querySelector('footer a')?.click(); return ''"
                    : "return [document.URL, scrollY, document.querySelectorAll('main p').length, getComputedStyle(document.documentElement).backgroundColor, [...document.images].map(i => i.naturalWidth), document.body.dataset.ran ?? 'no script'].join(' ')"
                let said = try? await actions.run(script, [:])
                print("  reader", shell.isReading, "can", shell.canRead, "back", shell.canGoBack, said ?? "")
            }
        case "print":
            print(
                "view \(shell.view), tabs \(shell.store.tabs.tabs.count), panel \(shell.isAssistantOpen), list \(shell.isListOpen), focus",
                window.firstResponder.map { String(describing: type(of: $0)) } ?? "none", "text", shell.tab?.input.text ?? "",
                "question", shell.question?.text ?? "none", "notice",
                shell.notice?.text ?? "none", "seen", window.occlusionState.contains(.visible))
            if let page = shell.store.activePage {
                print(
                    "  page", page.url?.absoluteString ?? "", page.title, page.progress, page.isLoading,
                    page.failure.map { "\($0)" } ?? "fine",
                    page.engine.view.frame)
            }
            if let list = shell.shownChat?.waiting, !list.messages.isEmpty {
                print("  waiting", list.title, list.messages.map(\.text))
            }
            if let chat = shell.shownChat { print("  chat", chat.isRunning, chat.entries.count) }
            if shell.picker.kind == .skills {
                for row in shell.picker.skills { print("  skill", row.heading ?? "", row.skill.title, row.skill.sites) }
                print("  row", shell.picker.selection, shell.picker.hasNoSkill ? "no match" : "")
            }
            if let skill = shell.input?.skill { print("  follows", skill.title, shell.place(of: skill) as Any) }
            fflush(stdout)
        // What still moves. An idle window should print nothing.
        case "animations":
            func walk(_ layer: CALayer, _ path: String) {
                let path =
                    path + "/" + (layer.delegate.map { String(describing: type(of: $0)) } ?? String(describing: type(of: layer)))
                if let keys = layer.animationKeys(), !keys.isEmpty { print(keys, layer.frame, path.suffix(150)) }
                for child in layer.sublayers ?? [] { walk(child, path) }
            }
            if let layer = window.contentView?.superview?.layer { walk(layer, "") }
        case "hide": NSApp.hide(nil)
        case "show":
            NSApp.unhide(nil)
            window.deminiaturize(nil)
            cover?.close()
            cover = nil
        case "minimize": window.miniaturize(nil)
        // As if somebody sees the window, also while the screen is locked. "seen:no" covers it, "seen:" asks macOS again.
        case "seen": window.pretendsToBeSeen = value.isEmpty ? nil : value != "no"
        // As if the window of another app lay over all of it.
        case "cover":
            let over = NSWindow(
                contentRect: window.frame.insetBy(dx: -40, dy: -40), styleMask: [], backing: .buffered, defer: false)
            over.isReleasedWhenClosed = false
            over.backgroundColor = .gray
            over.level = .floating
            over.orderFrontRegardless()
            cover = over
        // What the app itself uses while nobody touches it, for this many seconds: "meter:60,open window"
        case "meter":
            let parts = value.split(separator: ",").map(String.init)
            let start = Usage.now(), time = Double(parts[0]) ?? 60
            await pause(time)
            print(parts.last ?? "", Usage.now().since(start, seconds: time))
            fflush(stdout)
        // Opens and closes something many times: "churn:tabs,50", with tabs, chats, windows or private
        case "churn":
            let parts = value.split(separator: ",").map(String.init)
            for _ in 0..<(parts.count > 1 ? Int(parts[1]) ?? 10 : 10) { await churn(parts[0], shell) }
            await pause(3)
            print("after", value, Usage.now().memory, lastClosed == nil ? "" : "the last page is still held")
            fflush(stdout)
        // Opens a tab without going there.
        case "background": if let url = URL(string: value) { shell.store.open(url, activate: false, from: .keyboard) }
        // As Command-Q, which may leave the icon in the menu bar. Then these are what can still be done.
        case "leave":
            quit()
            await pause(1)
        case "shotAlert": if let alert = NSApp.modalWindow { await shoot(alert.windowNumber, value) }
        case "clickAlert":
            let buttons = NSApp.modalWindow?.contentView.map(buttons(in:)) ?? []
            buttons.first { $0.title == value }?.performClick(nil)
        case "openAgain": shell.windows?.background.open(nil)
        case "keep": shell.windows?.background.setKeepsRunning(value != "off")
        case "login":
            guard let background = shell.windows?.background else { return }
            if !value.isEmpty { background.setOpensAtLogin(value == "on") }
            print("login \(background.login) \(background.loginProblem ?? "")")
        case "pauseRoutines": shell.windows?.pauseRoutines(value != "off")
        case "film": Camera.start(in: value, frame: window.screen?.frame ?? window.frame)
        case "shotIcon": shell.windows?.background.shoot(value)
        case "quit":
            quit()
            await pause(3)
            // An open sheet holds an app back from ending.
            exit(0)
        default: print("Unknown step: \(name)")
        }
    }

    private static func shoot(_ window: Int, _ path: String) async {
        let shot = Process()
        shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        shot.arguments = ["-x", "-o", "-l\(window)", path]
        try? shot.run()
        while shot.isRunning { await pause(0.02) }
        // Without permission to record the screen, or while it is locked.
        if shot.terminationStatus != 0 { Camera.save(Camera.picture(of: window), to: path) }
    }

    private static func buttons(in view: NSView) -> [NSButton] {
        ([view as? NSButton].compactMap { $0 }) + view.subviews.flatMap(buttons(in:))
    }

    private static var cover: NSWindow?

    /// The page that was closed last. Its memory comes back when nothing holds this.
    private static weak var lastClosed: NSView?

    private static func churn(_ kind: String, _ shell: ShellModel) async {
        switch kind {
        case "windows", "private":
            guard let center = shell.windows else { return }
            let open =
                kind == "private" ? center.openPrivate(from: shell.space) : center.open(shell.space.profile, opensNewTab: true)
            if let pages = LaunchOptions.localPages { open.shell.store.open(pages.appending(path: "waves"), from: .keyboard) }
            await pause(0.6)
            open.window.close()
        case "chats":
            let id = shell.store.openNewTab(from: .keyboard)
            await pause(0.1)
            shell.ask("Show me how waves form")
            await pause(1.5)
            shell.store.close(id, from: .keyboard)
        default:
            guard let pages = LaunchOptions.localPages else { return print("needs --pages") }
            let id = shell.store.open(pages.appending(path: "waves"), from: .keyboard)
            await pause(0.4)
            lastClosed = shell.store.models[id]?.page?.engine.view
            shell.store.close(id, from: .keyboard)
        }
        await pause(0.2)
    }

    private static func picked(_ numbers: [Double], _ shell: ShellModel) -> [TabID] {
        numbers.compactMap { shell.store.tabs.tabs.indices.contains(Int($0) - 1) ? shell.store.tabs.tabs[Int($0) - 1].id : nil }
    }

    private static func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds), tolerance: .zero) }
}
