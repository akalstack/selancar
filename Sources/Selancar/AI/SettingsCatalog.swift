import SelancarAI
import SelancarCore

/// The settings a chat can find and change, by name. Everything about AI, permissions, passwords, privacy and
/// security is only listed, so AI can show the person where it is.
struct SettingsCatalog {
    struct Item {
        var key: String
        var title: String
        /// Other words for it.
        var words: String
        var place: SettingsPlace
        var values: [String]
        var isProtected = false
        var get: () -> String
        var set: (String) -> Void = { _ in }
    }

    let items: [Item]

    init(shell: ShellModel) {
        let look = shell.look, motion = shell.motion
        func isOn(_ value: Bool) -> String { value ? "on" : "off" }
        var items = [
            Item(
                key: "tab-layout", title: say("Tab layout"), words: say(search: "tabs top sidebar vertical horizontal"),
                place: .tabs,
                values: TabLayout.allCases.map(\.rawValue), get: { look.tabs.rawValue },
                set: { TabLayout(rawValue: $0).map(look.set) }),
            Item(
                key: "tab-size", title: say("Tab size"), words: say(search: "compact comfortable small dense"), place: .tabs,
                values: TabSize.allCases.map(\.rawValue), get: { look.tabSize.rawValue },
                set: { TabSize(rawValue: $0).map(look.set) }),
            Item(
                key: "group-suggestions", title: say("Suggest groups"), words: say(search: "tabs groups"), place: .tabs,
                values: ["on", "off"],
                get: { isOn(look.suggestsGroups) }, set: { look.setSuggestsGroups($0 == "on") }),
            Item(
                key: "floating-video", title: say("Float videos when their tab is left"),
                words: say(search: "picture in picture pip window media"),
                place: .tabs, values: ["on", "off"], get: { isOn(look.floatsVideos) }, set: { look.setFloatsVideos($0 == "on") }),
            Item(
                key: "links-from-other-apps", title: say("Open links from other apps in a small window"),
                words: say(search: "mail default browser tab compact"), place: .defaultBrowser, values: ["on", "off"],
                get: { isOn(look.opensLinksSmall) }, set: { look.setOpensLinksSmall($0 == "on") }),
            Item(
                key: "earlier-days", title: say("Days until an unused tab goes to Earlier"),
                words: say(search: "unused old tidy never"),
                place: .earlier, values: LookSettings.earlierChoices.map { $0 == 0 ? "never" : String($0) },
                get: { look.earlierDays == 0 ? "never" : String(look.earlierDays) },
                set: { look.setEarlierDays(Int($0) ?? 0) }),
            Item(
                key: "sidebar-side", title: say("Side of the sidebar"), words: say("left right"), place: .sidebar,
                values: SidebarSide.allCases.map(\.rawValue), get: { look.side.rawValue },
                set: { SidebarSide(rawValue: $0).map(look.set) }),
            Item(
                key: "sidebar-hidden", title: say("Hide the sidebar"), words: say(search: "show slide"), place: .sidebar,
                values: ["on", "off"],
                get: { isOn(look.hidesSidebar) }, set: { look.changeHidesSidebar($0 == "on") }),
            Item(
                key: "theme", title: say("Light or dark"), words: say(search: "appearance color theme dark light automatic"),
                place: .appearance,
                values: Appearance.allCases.map(\.rawValue), get: { look.appearance.rawValue },
                set: { Appearance(rawValue: $0).map(look.set) }),
            Item(
                key: "color-theme", title: say("Theme of this profile"), words: say(search: "color colors look customize accent"),
                place: .appearance, values: ReadyTheme.allCases.map(\.rawValue),
                get: {
                    switch shell.space.look.look.colors {
                    case .ready(let theme): theme.rawValue
                    // Only Undo gives this back.
                    case .own(let blend): "#" + String(format: "%06x", blend.first.hex)
                    }
                },
                set: { name in
                    if let theme = ReadyTheme(rawValue: name) {
                        shell.space.look.change { $0.colors = .ready(theme) }
                    } else if name.hasPrefix("#"), let hex = UInt32(name.dropFirst(), radix: 16) {
                        shell.space.look.change { $0.colors = .own(Blend(Shade(hex))) }
                    }
                }),
        ]
        items += ToolbarButton.allCases.map { button in
            Item(
                key: "toolbar-\(button.rawValue)", title: say("Toolbar button: \(button.title)"),
                words: say(search: "customize show hide"),
                place: .toolbar, values: ["on", "off"], get: { isOn(look.toolbar.contains(button)) },
                set: { look.set(button, $0 == "on") })
        }
        items.append(
            Item(
                key: "motion", title: say("Motion"), words: say("animation effects reduce"), place: .motion,
                values: MotionSettings.Choice.allCases.map(\.rawValue), get: { motion.choice.rawValue },
                set: { MotionSettings.Choice(rawValue: $0).map { motion.choice = $0 } }))
        let search = shell.space.search
        items.append(
            Item(
                key: "search-engine", title: say("Search engine of this profile"),
                words: say(search: "default web google duckduckgo bing"),
                // Only those that are there. AI cannot add one.
                place: .search, values: search.choice.all.map { $0.name.lowercased() },
                isProtected: shell.space.isPrivate, get: { search.engine.name.lowercased() },
                set: { name in search.choice.all.first { $0.name.lowercased() == name }.map(search.choose) }))
        items.append(
            Item(
                key: "shortcuts", title: say("Keyboard shortcuts"), words: say(search: "keys hotkeys"), place: .shortcuts,
                values: [],
                isProtected: true, get: { "see Settings" }))
        items.append(
            Item(
                key: "passwords", title: say("Passwords"), words: say(search: "login sign in autofill keychain"),
                place: .passwords, values: [],
                isProtected: true, get: { "only the person" }))
        items.append(
            Item(
                key: "language", title: say("Language"), words: say(search: "english indonesian bahasa translate"),
                place: .language,
                values: [], isProtected: true, get: { Language.current.name }))
        items.append(
            Item(
                key: "extensions", title: say("Extensions"), words: say(search: "add-ons plugins chrome web store install"),
                place: .extensions,
                values: [], isProtected: true, get: { "only the person" }))
        items.append(
            Item(
                key: "suggestions", title: say("Suggestions"), words: say(search: "ideas ask page skills hide show"), place: .ai,
                values: [], isProtected: true, get: { isOn(shell.ai.isOn(.suggestions)) }))
        items.append(
            Item(
                key: "ai", title: say("AI, its permissions and allowed sites"),
                words: say(search: "assistant model permission mode approval sites"),
                place: .ai, values: [], isProtected: true, get: { "only the person" }))
        items.append(
            Item(
                key: "ai-models", title: say("Models for chats, routines and quick jobs"),
                words: say(search: "model default background work claude codex local effort"), place: .ai, values: [],
                isProtected: true,
                get: {
                    guard let center = shell.center, let settings = center.settings else { return "only the person" }
                    let works: [AiWork] = settings.modelsApart ? [.chats, .routines, .quickJobs] : [.chats]
                    return works.map { work in
                        let name = center.choice(for: work).map(center.name(of:)) ?? "nobody"
                        return works.count == 1 ? "\(name) for everything" : "\(work.title): \(name)"
                    }.joined(separator: ", ")
                }))
        self.items = items
    }

    subscript(key: String) -> Item? { items.first { $0.key == key } }

    func find(_ query: String) -> [Item] {
        let words = query.lowercased().split(separator: " ")
        guard !words.isEmpty else { return items }
        return items.map { item -> (Item, Int) in
            let text = "\(item.key) \(item.title) \(item.words)".lowercased()
            return (item, words.count { text.contains($0) })
        }
        .filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.map(\.0)
    }
}
