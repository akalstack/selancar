/// Everything Selancar can do on request: from the menus, the command bar, a shortcut or a button.
public enum BrowserCommand: String, CaseIterable, Sendable {
    case newTab, closeTab, closeOtherTabs, reopenTab, openAddress, openCommands
    case back, forward, reload, copyAddress, makeQuickLink
    case showMacros, recordMacro, newMacro
    case nextTab, previousTab, focusTabs, togglePin, toggleApp, moveTabUp, moveTabDown
    case groupTabs, ungroupTabs, nameGroup, foldGroup, tidyTabs
    case splitView, separatePages, movePageLeft, movePageRight, movePageUp, movePageDown, widenPage, narrowPage, equalPages
    case foldPage, unfoldPages
    case toggleSidebar, switchSidebarSide, widenSidebar, narrowSidebar, toggleTabLayout, toggleTabSize
    case newWindow, newPrivateWindow, closeWindow, toggleFullScreen
    case toggleBookmark, showBookmarks, showHistory, showDownloads
    case find, findNext, findPrevious, readerView, translatePage, showPlayer, zoomIn, zoomOut, actualSize, printPage, sharePage,
        takePicture,
        developerTools, openConsole, chooseElement, toolsRight, toolsBottom, toolsLeft, toolsWindow, pageSource
    case moveToNewWindow, sleepTab, sleepOtherTabs, pageProblems, showSite, clearSiteData, clearData, importData, checkUpdates
    case settings, customize, standardLook, setup
    case toggleAssistant, showTasks, toggleFullChat, newChat, stopAnswer, explainSelection, rewriteSelection
    case widenPanel, narrowPanel
    case showRoutines, newRoutine, routineFromChat
    case showSkills, newSkill, skillFromChat, showGallery
    case profile1, profile2, profile3, profile4, profile5, profile6, profile7, profile8, profile9

    /// The profiles in their order.
    public static let profiles: [BrowserCommand] = [
        .profile1, .profile2, .profile3, .profile4, .profile5, .profile6, .profile7, .profile8, .profile9,
    ]
    public var profileNumber: Int? { Self.profiles.firstIndex(of: self) }

    private var facts: (title: String, symbol: String, shortcut: Shortcut?, words: String) {
        switch self {
        case .newTab: (say("New Tab"), "plus", Shortcut("t"), "")
        case .closeTab: (say("Close Tab"), "xmark", Shortcut("w"), "")
        case .closeOtherTabs: (say("Close Other Tabs"), "xmark.square", Shortcut("w", [.option, .command]), "")
        case .reopenTab:
            (say("Reopen Closed Tabs"), "arrow.uturn.backward", Shortcut("t", [.shift, .command]), say(search: "undo restore"))
        case .openAddress: (say("Open Address…"), "character.cursor.ibeam", Shortcut("l"), say(search: "url search go"))
        case .openCommands: (say("Commands…"), "command", Shortcut("p", [.shift, .command]), "palette")
        case .back: (say("Back"), "chevron.left", Shortcut("["), "")
        case .forward: (say("Forward"), "chevron.right", Shortcut("]"), "")
        case .reload: (say("Reload Page"), "arrow.clockwise", Shortcut("r"), "refresh")
        case .copyAddress: (say("Copy Address"), "link", Shortcut("c", [.shift, .command]), say(search: "url link"))
        case .makeQuickLink:
            (say("Make a Quick Link…"), "link.badge.plus", nil, say(search: "shortcut code ticket number address"))
        case .showMacros: (say("Macros on This Page"), "repeat", nil, say(search: "automatic clicks repeat skip run steps"))
        case .recordMacro: (say("Record a Macro"), "record.circle", nil, say(search: "repeat clicks steps automatic"))
        case .newMacro: (say("New Macro…"), "plus.circle", nil, say(search: "repeat clicks steps automatic"))
        case .nextTab: (say("Next Tab"), "arrow.down.square", Shortcut("tab", .control), "")
        case .previousTab: (say("Previous Tab"), "arrow.up.square", Shortcut("tab", [.control, .shift]), "")
        case .focusTabs:
            (say("Go to Tab List"), "list.bullet", Shortcut("t", [.option, .command]), say(search: "select keyboard focus"))
        case .togglePin: (say("Pin or Unpin Tab"), "pin", Shortcut("d", [.shift, .command]), "")
        case .toggleApp: (say("Keep Site as App"), "app.badge", nil, say(search: "pin remove app"))
        case .moveTabUp: (say("Move Tab Up"), "arrow.up", Shortcut("up", [.control, .command]), "left")
        case .moveTabDown: (say("Move Tab Down"), "arrow.down", Shortcut("down", [.control, .command]), "right")
        case .groupTabs:
            (
                say("New Group with Tab"), "folder.badge.plus", Shortcut("g", [.control, .command]),
                say(search: "group tabs selected")
            )
        case .ungroupTabs:
            (say("Ungroup"), "folder.badge.minus", Shortcut("g", [.control, .shift, .command]), say(search: "group remove"))
        case .nameGroup: (say("Rename Group"), "pencil", nil, "name")
        case .foldGroup:
            (
                say("Fold or Open Group"), "chevron.down.square", Shortcut("f", [.control, .shift, .command]),
                say(search: "collapse expand")
            )
        case .tidyTabs: (say("Tidy Tabs with AI"), "rectangle.3.group", nil, say(search: "ai group topic sort organize clean"))
        case .splitView:
            (
                say("Open Side by Side"), "rectangle.split.2x1", Shortcut("\\", [.option, .command]),
                say(search: "split view tile")
            )
        case .separatePages:
            (
                say("Separate Pages"), "rectangle.on.rectangle", Shortcut("\\", [.option, .shift, .command]),
                say(search: "split view close end")
            )
        case .movePageLeft:
            (
                say("Move Page Left"), "arrow.left.square", Shortcut("left", [.control, .option, .command]),
                say(search: "split swap")
            )
        case .movePageRight:
            (say("Move Page Right"), "arrow.right.square", Shortcut("right", [.control, .option, .command]), say("split swap"))
        case .movePageUp:
            (say("Move Page Up"), "arrow.up.to.line", Shortcut("up", [.control, .option, .command]), say("split swap"))
        case .movePageDown:
            (say("Move Page Down"), "arrow.down.to.line", Shortcut("down", [.control, .option, .command]), say("split swap"))
        case .widenPage:
            (
                say("Make Page Wider"), "arrow.left.and.right", Shortcut("=", [.control, .command]),
                say(search: "split resize bigger")
            )
        case .narrowPage:
            (
                say("Make Page Narrower"), "arrow.right.and.line.vertical.and.arrow.left", Shortcut("-", [.control, .command]),
                say(search: "split resize smaller")
            )
        case .equalPages:
            (say("Make Pages Equal"), "equal.square", Shortcut("0", [.control, .command]), say(search: "split resize same size"))
        case .foldPage:
            (
                say("Fold Page"), "rectangle.leadingthird.inset.filled", Shortcut("\\", [.control, .command]),
                say(search: "split minimize collapse strip")
            )
        case .unfoldPages:
            (
                say("Open Folded Pages"), "rectangle.split.3x1",
                Shortcut("\\", [.control, .shift, .command]), say(search: "split unfold expand restore")
            )
        case .toggleSidebar: (say("Show or Hide Sidebar"), "sidebar.left", Shortcut("s"), "")
        case .switchSidebarSide:
            (say("Move Sidebar to Other Side"), "arrow.left.arrow.right.square", nil, say(search: "left right"))
        case .toggleTabLayout:
            (say("Tabs on Top or in Sidebar"), "menubar.rectangle", nil, say(search: "horizontal vertical layout"))
        case .widenSidebar:
            (say("Make Sidebar Wider"), "rectangle.righthalf.inset.filled.arrow.right", nil, say(search: "resize bigger width"))
        case .narrowSidebar:
            (say("Make Sidebar Narrower"), "rectangle.lefthalf.inset.filled.arrow.left", nil, say(search: "resize smaller width"))
        case .toggleTabSize:
            (say("Compact or Comfortable Tabs"), "arrow.up.and.down.text.horizontal", nil, say(search: "size small dense"))
        case .newWindow: (say("New Window"), "macwindow.badge.plus", Shortcut("n"), "open")
        case .newPrivateWindow:
            (say("New Private Window"), "eyeglasses", Shortcut("n", [.shift, .command]), say(search: "incognito secret open"))
        case .closeWindow: (say("Close Window"), "xmark.rectangle", Shortcut("w", [.shift, .command]), "")
        case .toggleFullScreen:
            (
                say("Full Screen"), "arrow.up.left.and.arrow.down.right", Shortcut("f", [.control, .command]),
                say(search: "enter exit leave")
            )
        case .toggleBookmark:
            (say("Bookmark Page or Remove Bookmark"), "bookmark", Shortcut("d"), say(search: "save favorite remove star"))
        case .showBookmarks:
            (
                say("Show Bookmarks"), "books.vertical", Shortcut("b", [.option, .command]),
                say(search: "library favorites folders")
            )
        case .showHistory: (say("Show History"), "clock", Shortcut("y"), say(search: "library visited pages"))
        case .showDownloads:
            (say("Show Downloads"), "arrow.down.circle", Shortcut("j", [.shift, .command]), say(search: "library files"))
        case .find: (say("Find in Page…"), "doc.text.magnifyingglass", Shortcut("f"), say(search: "search text"))
        case .readerView:
            (
                say("Reader View"), "text.page", Shortcut("r", [.shift, .command]),
                say(search: "article read text only distraction calm serif")
            )
        case .translatePage:
            (
                say("Translate Page or Show Original"), "character.bubble", nil,
                say(search: "language foreign translation german english indonesian")
            )
        case .findNext: (say("Find Next"), "chevron.down", Shortcut("g"), say(search: "search again"))
        case .showPlayer:
            (say("Show Media Player"), "play.circle", nil, say(search: "music video call song pause play sound what plays"))
        case .findPrevious:
            (say("Find Previous"), "chevron.up", Shortcut("g", [.shift, .command]), say(search: "search again back"))
        case .zoomIn: (say("Zoom In"), "plus.magnifyingglass", Shortcut("="), say(search: "larger bigger text size"))
        case .zoomOut: (say("Zoom Out"), "minus.magnifyingglass", Shortcut("-"), say(search: "smaller text size"))
        case .actualSize: (say("Actual Size"), "1.magnifyingglass", Shortcut("0"), say(search: "zoom reset normal 100"))
        case .printPage: (say("Print…"), "printer", Shortcut("p"), say(search: "pdf paper"))
        case .sharePage: (say("Share…"), "square.and.arrow.up", nil, say(search: "send airdrop messages mail link"))
        case .takePicture:
            (
                say("Take a Picture of the Page…"), "camera.viewfinder", nil,
                say(search: "screenshot capture image part whole full")
            )
        case .developerTools:
            (
                say("Developer Tools"), "hammer", Shortcut("i", [.option, .command]),
                say(search: "inspect element console network debug")
            )
        case .openConsole:
            (
                say("Developer Tools: Console"), "terminal", Shortcut("j", [.option, .command]),
                say(search: "javascript log errors debug")
            )
        case .chooseElement:
            (
                say("Developer Tools: Choose an Element"), "cursorarrow.rays", Shortcut("c", [.option, .command]),
                say(search: "inspect html css pick")
            )
        case .toolsRight:
            (say("Developer Tools on the Right"), "rectangle.righthalf.inset.filled", nil, say(search: "dock inspect side"))
        case .toolsBottom:
            (say("Developer Tools at the Bottom"), "rectangle.bottomhalf.inset.filled", nil, say(search: "dock inspect side"))
        case .toolsLeft:
            (say("Developer Tools on the Left"), "rectangle.lefthalf.inset.filled", nil, say(search: "dock inspect side"))
        case .toolsWindow:
            (say("Developer Tools in Their Own Window"), "macwindow", nil, say(search: "undock inspect separate"))
        case .pageSource:
            (
                say("Page Source"), "chevron.left.forwardslash.chevron.right", Shortcut("u", [.option, .command]),
                say(search: "html code view")
            )
        case .moveToNewWindow: (say("Move Tab to New Window"), "macwindow.on.rectangle", nil, say(search: "detach separate"))
        case .sleepTab: (say("Sleep Tab"), "moon", nil, say(search: "memory unload suspend"))
        case .sleepOtherTabs: (say("Sleep Other Tabs"), "moon.zzz", nil, say(search: "memory unload suspend free"))
        case .pageProblems:
            (
                say("What Is Wrong with This Page…"), "stethoscope", nil,
                say(search: "error broken problem fix not working load console network")
            )
        case .showSite:
            (
                say("About This Site"), "info.circle", nil,
                say(search: "secure connection lock permissions camera microphone location cookies")
            )
        case .clearSiteData: (say("Clear Data of This Site"), "eraser", nil, say(search: "cookies storage delete sign out"))
        case .clearData:
            (
                say("Clear Browsing Data…"), "trash", Shortcut("delete", [.shift, .command]),
                say(search: "history cookies delete privacy")
            )
        case .importData:
            (
                say("Import from Another Browser…"), "square.and.arrow.down", nil,
                say(search: "chrome safari firefox arc dia edge brave vivaldi opera zen bookmarks")
            )
        case .checkUpdates: (say("Check for Updates…"), "arrow.down.app", nil, say(search: "new version upgrade latest"))
        case .settings: (say("Settings"), "gearshape", Shortcut(","), say(search: "preferences options"))
        case .customize:
            (
                say("Customize Theme and New Tab…"), "paintpalette", nil,
                say(
                    search:
                        "color background picture wallpaper look appearance dark light graphite teal forest sand copper rose violet"
                )
            )
        case .standardLook:
            (say("Standard Look"), "arrow.counterclockwise", nil, say(search: "theme original reset normal colors font icons"))
        case .setup: (say("Show Setup Again"), "slider.horizontal.3", nil, say(search: "welcome import"))
        case .toggleAssistant: (say("Open or Close AI Panel"), "sidebar.right", Shortcut("e"), say(search: "chat assistant"))
        case .showTasks:
            (
                say("Show All AI Tasks"), "list.bullet.rectangle", Shortcut("e", [.option, .command]),
                say(search: "ai chats history running list panel")
            )
        case .widenPanel: (say("Make AI Panel Wider"), "arrow.left.to.line.compact", nil, say(search: "resize bigger width chat"))
        case .narrowPanel:
            (say("Make AI Panel Narrower"), "arrow.right.to.line.compact", nil, say(search: "resize smaller width chat"))
        case .toggleFullChat:
            (say("Switch Between Chat and Page"), "arrow.left.arrow.right", Shortcut("e", [.shift, .command]), "")
        case .newChat: (say("New Chat"), "square.and.pencil", Shortcut("n", [.option, .command]), "")
        case .stopAnswer: (say("Stop AI"), "stop.circle", Shortcut("."), "")
        case .explainSelection:
            (say("Explain Selection with AI"), "text.magnifyingglass", nil, say(search: "ai selection meaning"))
        case .rewriteSelection:
            (say("Rewrite Selection with AI"), "pencil.line", nil, say(search: "ai selection improve writing"))
        case .showRoutines:
            (say("Show Routines"), "clock.arrow.circlepath", nil, say(search: "ai schedule automation repeat past runs"))
        case .newRoutine:
            (say("New Routine…"), "clock.badge.checkmark", nil, say(search: "ai schedule automation repeat every day watch page"))
        case .routineFromChat:
            (say("Make a Routine of This Chat…"), "calendar.badge.clock", nil, say(search: "ai schedule automation repeat task"))
        case .showSkills: (say("Show Skills"), "text.book.closed", nil, say(search: "ai prompts instructions saved actions"))
        case .newSkill: (say("New Skill…"), "text.badge.plus", nil, say(search: "ai prompt instructions add"))
        case .skillFromChat: (say("Make a Skill of This Chat…"), "text.append", nil, say(search: "ai prompt instructions save"))
        case .showGallery:
            (say("Show Gallery"), "square.grid.2x2", nil, say(search: "skills macros apps connectors themes add find store"))
        case .profile1, .profile2, .profile3, .profile4, .profile5, .profile6, .profile7, .profile8, .profile9:
            (
                say("Switch to Profile \(profileNumber! + 1)"), "\(profileNumber! + 1).circle",
                Shortcut("\(profileNumber! + 1)", .control),
                say(search: "work personal account")
            )
        }
    }

    public var title: String { facts.title }
    /// Its icon, from SF Symbols.
    public var symbol: String { facts.symbol }
    public var defaultShortcut: Shortcut? { facts.shortcut }
    /// Other words people type for it.
    public var words: String { facts.words }
    /// Its name in every language of the app, because people mix them.
    public var names: [String] { Languages.names(of: title) }

    /// The AI it belongs to. With that turned off, the command does not exist.
    public var feature: AIFeature? {
        switch self {
        case .toggleAssistant, .showTasks, .widenPanel, .narrowPanel, .toggleFullChat, .newChat, .stopAnswer, .showSkills,
            .newSkill,
            .skillFromChat:
            .chat
        case .explainSelection, .rewriteSelection: .writing
        case .tidyTabs: .tidy
        case .showRoutines, .newRoutine, .routineFromChat: .routines
        default: nil
        }
    }

    /// For the list of shortcuts in Settings.
    public enum Section: String, CaseIterable, Sendable {
        case tabs, groups, split, page, library, window, chat

        public var title: String {
            switch self {
            case .tabs: say("Tabs")
            case .groups: say("Groups")
            case .split: say("Split view")
            case .page: say("Page")
            case .library: say("Library")
            case .window: say("Window")
            case .chat: say("Chat")
            }
        }
    }

    public var section: Section {
        switch self {
        case .newTab, .closeTab, .closeOtherTabs, .reopenTab, .nextTab, .previousTab, .focusTabs, .togglePin, .toggleApp,
            .moveTabUp,
            .moveTabDown, .moveToNewWindow, .sleepTab, .sleepOtherTabs:
            .tabs
        case .groupTabs, .ungroupTabs, .nameGroup, .foldGroup, .tidyTabs: .groups
        case .splitView, .separatePages, .movePageLeft, .movePageRight, .movePageUp, .movePageDown, .widenPage, .narrowPage,
            .equalPages, .foldPage, .unfoldPages:
            .split
        case .openAddress, .back, .forward, .reload, .copyAddress, .makeQuickLink, .showMacros, .recordMacro, .newMacro,
            .toggleBookmark, .readerView, .translatePage,
            .showPlayer,
            .find, .findNext,
            .findPrevious, .zoomIn,
            .zoomOut,
            .actualSize, .printPage, .sharePage, .takePicture, .developerTools, .openConsole, .chooseElement, .toolsRight,
            .toolsBottom,
            .toolsLeft, .toolsWindow, .pageSource, .showSite, .clearSiteData,
            .pageProblems:
            .page
        case .showBookmarks, .showHistory, .showDownloads, .clearData, .importData: .library
        case .newWindow, .newPrivateWindow, .closeWindow, .toggleFullScreen, .openCommands, .toggleSidebar, .switchSidebarSide,
            .widenSidebar, .narrowSidebar,
            .toggleTabLayout, .toggleTabSize, .settings, .customize, .standardLook, .setup, .checkUpdates, .profile1, .profile2,
            .profile3,
            .profile4,
            .profile5, .profile6, .profile7, .profile8, .profile9:
            .window
        case .toggleAssistant, .showTasks, .widenPanel, .narrowPanel, .toggleFullChat, .newChat, .stopAnswer,
            .explainSelection, .rewriteSelection,
            .showRoutines, .newRoutine, .routineFromChat, .showSkills, .newSkill, .skillFromChat, .showGallery:
            .chat
        }
    }
}

/// The buttons before the address bar. The person chooses which ones show.
public enum ToolbarButton: String, CaseIterable, Sendable, Identifiable {
    case sidebar, back, forward, reload, newTab, splitView, copyAddress
    public var id: Self { self }

    public var title: String {
        switch self {
        case .sidebar: say("Sidebar")
        case .back: say("Back")
        case .forward: say("Forward")
        case .reload: say("Reload")
        case .newTab: say("New Tab")
        case .splitView: say("Side by Side")
        case .copyAddress: say("Copy Address")
        }
    }

    public static let defaults: Set<ToolbarButton> = [.sidebar, .back, .forward, .reload]

    public var command: BrowserCommand {
        switch self {
        case .sidebar: .toggleSidebar
        case .back: .back
        case .forward: .forward
        case .reload: .reload
        case .newTab: .newTab
        case .splitView: .splitView
        case .copyAddress: .copyAddress
        }
    }
}

/// A place in Settings that the command bar can open.
public enum SettingsPlace: String, CaseIterable, Sendable {
    case search, quickLinks, macros, translation, tabUse, defaultBrowser, tabs, sidebar, earlier, glance, sleep, privacy,
        permissions,
        passwords,
        extensions,
        profiles, start,
        downloads,
        importing,
        appearance,
        toolbar,
        shortcuts, motion, updates, language, ai, otherApps, replay

    public var title: String {
        switch self {
        case .search: say("Search Engine")
        case .quickLinks: say("Quick Links")
        case .macros: say("Macros")
        case .translation: say("Translation")
        case .tabs: say("Tabs")
        case .sidebar: say("Sidebar")
        case .earlier: say("Earlier Tabs")
        case .glance: say("At a Glance")
        case .sleep: say("Memory Saving")
        case .tabUse: say("Tabs by Memory and Power")
        case .defaultBrowser: say("Default Browser")
        case .privacy: say("Clear Browsing Data")
        case .permissions: say("Site Permissions")
        case .passwords: say("Passwords")
        case .extensions: say("Extensions")
        case .profiles: say("Profiles")
        case .start: say("When Selancar Starts")
        case .downloads: say("Downloads Folder")
        case .importing: say("Import and Updates from Chrome")
        case .appearance: say("Light and Dark")
        case .toolbar: say("Toolbar Buttons")
        case .shortcuts: say("Shortcuts")
        case .motion: say("Motion")
        case .updates: say("Updates")
        case .language: say("Language")
        case .ai: say("AI Features")
        case .otherApps: say("Other AI Apps")
        case .replay: say("Replay")
        }
    }

    /// Its name in every language of the app, because people mix them.
    public var names: [String] { Languages.names(of: title) }

    public var words: String {
        switch self {
        case .translation: say(search: "language languages translate foreign read always never")
        case .quickLinks: say(search: "code ticket number short word address")
        case .macros: say(search: "repeat clicks automatic record steps skip cookies newsletter")
        case .search: say(search: "default google duckduckgo bing brave ecosia startpage web")
        case .tabs: say(search: "layout horizontal vertical size compact groups")
        case .sidebar: say(search: "left right hide width")
        case .earlier: say(search: "unused days tidy")
        case .glance: say(search: "calendar events next meeting join")
        case .tabUse: say(search: "task manager slow battery energy ram cpu greedy")
        case .defaultBrowser: say(search: "make standard links other apps")
        case .sleep: say(search: "sleeping tabs ram awake unload")
        case .privacy: say(search: "history cookies delete site data")
        case .permissions: say(search: "camera microphone location notifications allow block")
        case .extensions: say(search: "add-ons plugins chrome web store bitwarden side panel")
        case .passwords: say(search: "keychain apple bitwarden login sign in autofill touch id import")
        case .profiles: say(search: "work personal account")
        case .start: say(search: "launch restore session last tabs")
        case .downloads: say(search: "save files ask where")
        case .importing: say(search: "bookmarks history safari firefox arc dia edge brave sync")
        case .appearance: say(search: "theme color appearance")
        case .toolbar: say(search: "customize")
        case .shortcuts: say(search: "keyboard keys hotkeys")
        case .motion: say(search: "animation effects reduce")
        case .updates: say(search: "new version automatic latest")
        case .language: say(search: "language english indonesian translation app words")
        case .ai: say(search: "chat assistant turn off")
        case .replay: say(search: "pictures screenshots recording history of ai steps")
        case .otherApps: say(search: "mcp server claude code codex terminal agent connect control")
        }
    }
}
