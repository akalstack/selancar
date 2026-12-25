/// Everything Selancar can do on request: from the menus, the command bar, a shortcut or a button.
public enum BrowserCommand: String, CaseIterable, Sendable {
    case newTab, closeTab, closeOtherTabs, reopenTab, openAddress, openCommands
    case back, forward, reload, copyAddress, makeQuickLink
    case showMacros, recordMacro, newMacro
    case nextTab, previousTab, focusTabs, togglePin, toggleApp, moveTabUp, moveTabDown
    case groupTabs, ungroupTabs, nameGroup, foldGroup, tidyTabs
    case splitView, separatePages, movePageLeft, movePageRight, movePageUp, movePageDown, widenPage, narrowPage, equalPages
    case toggleSidebar, switchSidebarSide, widenSidebar, narrowSidebar, toggleTabLayout, toggleTabSize
    case newWindow, newPrivateWindow, closeWindow, toggleFullScreen
    case toggleBookmark, showBookmarks, showHistory, showDownloads
    case find, findNext, findPrevious, readerView, translatePage, showPlayer, zoomIn, zoomOut, actualSize, printPage, sharePage,
        takePicture,
        developerTools, pageSource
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
        case .newTab: ("New Tab", "plus", Shortcut("t"), "")
        case .closeTab: ("Close Tab", "xmark", Shortcut("w"), "")
        case .closeOtherTabs: ("Close Other Tabs", "xmark.square", Shortcut("w", [.option, .command]), "")
        case .reopenTab: ("Reopen Closed Tabs", "arrow.uturn.backward", Shortcut("t", [.shift, .command]), "undo restore")
        case .openAddress: ("Open Address…", "character.cursor.ibeam", Shortcut("l"), "url search go")
        case .openCommands: ("Commands…", "command", Shortcut("p", [.shift, .command]), "palette")
        case .back: ("Back", "chevron.left", Shortcut("["), "")
        case .forward: ("Forward", "chevron.right", Shortcut("]"), "")
        case .reload: ("Reload Page", "arrow.clockwise", Shortcut("r"), "refresh")
        case .copyAddress: ("Copy Address", "link", Shortcut("c", [.shift, .command]), "url link")
        case .makeQuickLink: ("Make a Quick Link…", "link.badge.plus", nil, "shortcut code ticket number address")
        case .showMacros: ("Macros on This Page", "repeat", nil, "automatic clicks repeat skip run steps")
        case .recordMacro: ("Record a Macro", "record.circle", nil, "repeat clicks steps automatic")
        case .newMacro: ("New Macro…", "plus.circle", nil, "repeat clicks steps automatic")
        case .nextTab: ("Next Tab", "arrow.down.square", Shortcut("tab", .control), "")
        case .previousTab: ("Previous Tab", "arrow.up.square", Shortcut("tab", [.control, .shift]), "")
        case .focusTabs: ("Go to Tab List", "list.bullet", Shortcut("t", [.option, .command]), "select keyboard focus")
        case .togglePin: ("Pin or Unpin Tab", "pin", Shortcut("d", [.shift, .command]), "")
        case .toggleApp: ("Keep Site as App", "app.badge", nil, "pin remove app")
        case .moveTabUp: ("Move Tab Up", "arrow.up", Shortcut("up", [.control, .command]), "left")
        case .moveTabDown: ("Move Tab Down", "arrow.down", Shortcut("down", [.control, .command]), "right")
        case .groupTabs: ("New Group with Tab", "folder.badge.plus", Shortcut("g", [.control, .command]), "group tabs selected")
        case .ungroupTabs: ("Ungroup", "folder.badge.minus", Shortcut("g", [.control, .shift, .command]), "group remove")
        case .nameGroup: ("Rename Group", "pencil", nil, "name")
        case .foldGroup:
            ("Fold or Open Group", "chevron.down.square", Shortcut("f", [.control, .shift, .command]), "collapse expand")
        case .tidyTabs: ("Tidy Tabs with AI", "rectangle.3.group", nil, "ai group topic sort organize clean")
        case .splitView: ("Open Side by Side", "rectangle.split.2x1", Shortcut("\\", [.option, .command]), "split view tile")
        case .separatePages:
            ("Separate Pages", "rectangle.on.rectangle", Shortcut("\\", [.option, .shift, .command]), "split view close end")
        case .movePageLeft:
            ("Move Page Left", "arrow.left.square", Shortcut("left", [.control, .option, .command]), "split swap")
        case .movePageRight:
            ("Move Page Right", "arrow.right.square", Shortcut("right", [.control, .option, .command]), "split swap")
        case .movePageUp: ("Move Page Up", "arrow.up.to.line", Shortcut("up", [.control, .option, .command]), "split swap")
        case .movePageDown:
            ("Move Page Down", "arrow.down.to.line", Shortcut("down", [.control, .option, .command]), "split swap")
        case .widenPage: ("Make Page Wider", "arrow.left.and.right", Shortcut("=", [.control, .command]), "split resize bigger")
        case .narrowPage:
            (
                "Make Page Narrower", "arrow.right.and.line.vertical.and.arrow.left", Shortcut("-", [.control, .command]),
                "split resize smaller"
            )
        case .equalPages: ("Make Pages Equal", "equal.square", Shortcut("0", [.control, .command]), "split resize same size")
        case .toggleSidebar: ("Show or Hide Sidebar", "sidebar.left", Shortcut("s"), "")
        case .switchSidebarSide: ("Move Sidebar to Other Side", "arrow.left.arrow.right.square", nil, "left right")
        case .toggleTabLayout: ("Tabs on Top or in Sidebar", "menubar.rectangle", nil, "horizontal vertical layout")
        case .widenSidebar: ("Make Sidebar Wider", "rectangle.righthalf.inset.filled.arrow.right", nil, "resize bigger width")
        case .narrowSidebar:
            ("Make Sidebar Narrower", "rectangle.lefthalf.inset.filled.arrow.left", nil, "resize smaller width")
        case .toggleTabSize: ("Compact or Comfortable Tabs", "arrow.up.and.down.text.horizontal", nil, "size small dense")
        case .newWindow: ("New Window", "macwindow.badge.plus", Shortcut("n"), "open")
        case .newPrivateWindow: ("New Private Window", "eyeglasses", Shortcut("n", [.shift, .command]), "incognito secret open")
        case .closeWindow: ("Close Window", "xmark.rectangle", Shortcut("w", [.shift, .command]), "")
        case .toggleFullScreen:
            ("Full Screen", "arrow.up.left.and.arrow.down.right", Shortcut("f", [.control, .command]), "enter exit leave")
        case .toggleBookmark: ("Bookmark Page or Remove Bookmark", "bookmark", Shortcut("d"), "save favorite remove star")
        case .showBookmarks:
            ("Show Bookmarks", "books.vertical", Shortcut("b", [.option, .command]), "library favorites folders")
        case .showHistory: ("Show History", "clock", Shortcut("y"), "library visited pages")
        case .showDownloads: ("Show Downloads", "arrow.down.circle", Shortcut("j", [.shift, .command]), "library files")
        case .find: ("Find in Page…", "doc.text.magnifyingglass", Shortcut("f"), "search text")
        case .readerView:
            ("Reader View", "text.page", Shortcut("r", [.shift, .command]), "article read text only distraction calm serif")
        case .translatePage:
            ("Translate Page or Show Original", "character.bubble", nil, "language foreign translation german english indonesian")
        case .findNext: ("Find Next", "chevron.down", Shortcut("g"), "search again")
        case .showPlayer: ("Show Media Player", "play.circle", nil, "music video call song pause play sound what plays")
        case .findPrevious: ("Find Previous", "chevron.up", Shortcut("g", [.shift, .command]), "search again back")
        case .zoomIn: ("Zoom In", "plus.magnifyingglass", Shortcut("="), "larger bigger text size")
        case .zoomOut: ("Zoom Out", "minus.magnifyingglass", Shortcut("-"), "smaller text size")
        case .actualSize: ("Actual Size", "1.magnifyingglass", Shortcut("0"), "zoom reset normal 100")
        case .printPage: ("Print…", "printer", Shortcut("p"), "pdf paper")
        case .sharePage: ("Share…", "square.and.arrow.up", nil, "send airdrop messages mail link")
        case .takePicture: ("Take a Picture of the Page…", "camera.viewfinder", nil, "screenshot capture image part whole full")
        case .developerTools:
            ("Developer Tools", "hammer", Shortcut("i", [.option, .command]), "inspect element console network debug")
        case .pageSource:
            ("Page Source", "chevron.left.forwardslash.chevron.right", Shortcut("u", [.option, .command]), "html code view")
        case .moveToNewWindow: ("Move Tab to New Window", "macwindow.on.rectangle", nil, "detach separate")
        case .sleepTab: ("Sleep Tab", "moon", nil, "memory unload suspend")
        case .sleepOtherTabs: ("Sleep Other Tabs", "moon.zzz", nil, "memory unload suspend free")
        case .pageProblems:
            ("What Is Wrong with This Page…", "stethoscope", nil, "error broken problem fix not working load console network")
        case .showSite:
            ("About This Site", "info.circle", nil, "secure connection lock permissions camera microphone location cookies")
        case .clearSiteData: ("Clear Data of This Site", "eraser", nil, "cookies storage delete sign out")
        case .clearData:
            ("Clear Browsing Data…", "trash", Shortcut("delete", [.shift, .command]), "history cookies delete privacy")
        case .importData:
            (
                "Import from Another Browser…", "square.and.arrow.down", nil,
                "chrome safari firefox arc dia edge brave vivaldi opera zen bookmarks"
            )
        case .checkUpdates: ("Check for Updates…", "arrow.down.app", nil, "new version upgrade latest")
        case .settings: ("Settings", "gearshape", Shortcut(","), "preferences options")
        case .customize:
            (
                "Customize Theme and New Tab…", "paintpalette", nil,
                "color background picture wallpaper look appearance dark light graphite teal forest sand copper rose violet"
            )
        case .standardLook: ("Standard Look", "arrow.counterclockwise", nil, "theme original reset normal colors font icons")
        case .setup: ("Show Setup Again", "slider.horizontal.3", nil, "welcome import")
        case .toggleAssistant: ("Open or Close AI Panel", "sidebar.right", Shortcut("e"), "chat assistant")
        case .showTasks:
            (
                "Show All AI Tasks", "list.bullet.rectangle", Shortcut("e", [.option, .command]),
                "ai chats history running list panel"
            )
        case .widenPanel: ("Make AI Panel Wider", "arrow.left.to.line.compact", nil, "resize bigger width chat")
        case .narrowPanel:
            ("Make AI Panel Narrower", "arrow.right.to.line.compact", nil, "resize smaller width chat")
        case .toggleFullChat: ("Switch Between Chat and Page", "arrow.left.arrow.right", Shortcut("e", [.shift, .command]), "")
        case .newChat: ("New Chat", "square.and.pencil", Shortcut("n", [.option, .command]), "")
        case .stopAnswer: ("Stop AI", "stop.circle", Shortcut("."), "")
        case .explainSelection: ("Explain Selection with AI", "text.magnifyingglass", nil, "ai selection meaning")
        case .rewriteSelection: ("Rewrite Selection with AI", "pencil.line", nil, "ai selection improve writing")
        case .showRoutines: ("Show Routines", "clock.arrow.circlepath", nil, "ai schedule automation repeat past runs")
        case .newRoutine: ("New Routine…", "clock.badge.checkmark", nil, "ai schedule automation repeat every day watch page")
        case .routineFromChat: ("Make a Routine of This Chat…", "repeat", nil, "ai schedule automation repeat task")
        case .showSkills: ("Show Skills", "text.book.closed", nil, "ai prompts instructions saved actions")
        case .newSkill: ("New Skill…", "text.badge.plus", nil, "ai prompt instructions add")
        case .skillFromChat: ("Make a Skill of This Chat…", "text.append", nil, "ai prompt instructions save")
        case .showGallery: ("Show Gallery", "square.grid.2x2", nil, "skills macros connectors add find store")
        case .profile1, .profile2, .profile3, .profile4, .profile5, .profile6, .profile7, .profile8, .profile9:
            (
                "Switch to Profile \(profileNumber! + 1)", "\(profileNumber! + 1).circle",
                Shortcut("\(profileNumber! + 1)", .control),
                "work personal account"
            )
        }
    }

    public var title: String { facts.title }
    /// Its icon, from SF Symbols.
    public var symbol: String { facts.symbol }
    public var defaultShortcut: Shortcut? { facts.shortcut }
    /// Other words people type for it.
    public var words: String { facts.words }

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
        case tabs = "Tabs", groups = "Groups", split = "Split view", page = "Page", library = "Library", window = "Window", chat =
            "Chat"
    }

    public var section: Section {
        switch self {
        case .newTab, .closeTab, .closeOtherTabs, .reopenTab, .nextTab, .previousTab, .focusTabs, .togglePin, .toggleApp,
            .moveTabUp,
            .moveTabDown, .moveToNewWindow, .sleepTab, .sleepOtherTabs:
            .tabs
        case .groupTabs, .ungroupTabs, .nameGroup, .foldGroup, .tidyTabs: .groups
        case .splitView, .separatePages, .movePageLeft, .movePageRight, .movePageUp, .movePageDown, .widenPage, .narrowPage,
            .equalPages:
            .split
        case .openAddress, .back, .forward, .reload, .copyAddress, .makeQuickLink, .showMacros, .recordMacro, .newMacro,
            .toggleBookmark, .readerView, .translatePage,
            .showPlayer,
            .find, .findNext,
            .findPrevious, .zoomIn,
            .zoomOut,
            .actualSize, .printPage, .sharePage, .takePicture, .developerTools, .pageSource, .showSite, .clearSiteData,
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
        case .sidebar: "Sidebar"
        case .back: "Back"
        case .forward: "Forward"
        case .reload: "Reload"
        case .newTab: "New Tab"
        case .splitView: "Side by Side"
        case .copyAddress: "Copy Address"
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
    case search, quickLinks, macros, translation, tabUse, defaultBrowser, tabs, sidebar, earlier, sleep, privacy, permissions,
        passwords,
        extensions,
        profiles, start,
        downloads,
        importing,
        appearance,
        toolbar,
        shortcuts, motion, updates, ai

    public var title: String {
        switch self {
        case .search: "Search Engine"
        case .quickLinks: "Quick Links"
        case .macros: "Macros"
        case .translation: "Translation"
        case .tabs: "Tabs"
        case .sidebar: "Sidebar"
        case .earlier: "Earlier Tabs"
        case .sleep: "Memory Saving"
        case .tabUse: "Tabs by Memory and Power"
        case .defaultBrowser: "Default Browser"
        case .privacy: "Clear Browsing Data"
        case .permissions: "Site Permissions"
        case .passwords: "Passwords"
        case .extensions: "Extensions"
        case .profiles: "Profiles"
        case .start: "When Selancar Starts"
        case .downloads: "Downloads Folder"
        case .importing: "Import and Updates from Chrome"
        case .appearance: "Light and Dark"
        case .toolbar: "Toolbar Buttons"
        case .shortcuts: "Shortcuts"
        case .motion: "Motion"
        case .updates: "Updates"
        case .ai: "AI Features"
        }
    }

    public var words: String {
        switch self {
        case .translation: "language languages translate foreign read always never"
        case .quickLinks: "code ticket number short word address"
        case .macros: "repeat clicks automatic record steps skip cookies newsletter"
        case .search: "default google duckduckgo bing brave ecosia startpage web"
        case .tabs: "layout horizontal vertical size compact groups"
        case .sidebar: "left right hide width"
        case .earlier: "unused days tidy"
        case .tabUse: "task manager slow battery energy ram cpu greedy"
        case .defaultBrowser: "make standard links other apps"
        case .sleep: "sleeping tabs ram awake unload"
        case .privacy: "history cookies delete site data"
        case .permissions: "camera microphone location notifications allow block"
        case .extensions: "add-ons plugins chrome web store bitwarden side panel"
        case .passwords: "keychain apple bitwarden login sign in autofill touch id import"
        case .profiles: "work personal account"
        case .start: "launch restore session last tabs"
        case .downloads: "save files ask where"
        case .importing: "bookmarks history safari firefox arc dia edge brave sync"
        case .appearance: "theme color appearance"
        case .toolbar: "customize"
        case .shortcuts: "keyboard keys hotkeys"
        case .motion: "animation effects reduce"
        case .updates: "new version automatic latest"
        case .ai: "chat assistant turn off"
        }
    }
}
