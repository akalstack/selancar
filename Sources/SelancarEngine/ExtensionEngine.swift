import AppKit

/// An extension's button in the toolbar.
public struct ExtensionButton: Identifiable {
    public let id: String
    public var name: String
    public var tooltip: String
    /// On the page that is shown.
    public var isEnabled: Bool
    /// With its badge.
    public var icon: NSImage?

    public init(id: String, name: String, tooltip: String, isEnabled: Bool, icon: NSImage?) {
        self.id = id
        self.name = name
        self.tooltip = tooltip
        self.isEnabled = isEnabled
        self.icon = icon
    }
}

/// What an extension may do, in the engine's words.
public struct ExtensionPermission: Decodable, Equatable, Sendable {
    public let text: String
    public let details: [String]

    public init(text: String, details: [String] = []) { (self.text, self.details) = (text, details) }
}

public struct ExtensionShortcut: Decodable, Equatable, Identifiable, Sendable {
    /// Its name in the extension.
    public let command: String
    public let title: String
    /// As macOS writes them. Empty when it has none.
    public let keys: String
    public var id: String { command }

    public init(command: String, title: String, keys: String) {
        (self.command, self.title, self.keys) = (command, title, keys)
    }
}

public struct InstalledExtension: Decodable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let version: String
    public let about: String
    /// The path of a picture.
    public let icon: String
    public var isOn: Bool
    /// False when the owner of the Mac decides.
    public let canChange: Bool
    public var isPrivateAllowed: Bool
    /// From the Chrome Web Store, which also updates it.
    public let isFromStore: Bool
    /// The address of its own settings. Empty when it has none.
    public let options: String
    public let permissions: [ExtensionPermission]
    public let shortcuts: [ExtensionShortcut]

    public init(
        id: String, name: String, version: String = "1", about: String = "", icon: String = "", isOn: Bool = true,
        canChange: Bool = true, isPrivateAllowed: Bool = false, isFromStore: Bool = true, options: String = "",
        permissions: [ExtensionPermission] = [], shortcuts: [ExtensionShortcut] = []
    ) {
        (self.id, self.name, self.version, self.about, self.icon) = (id, name, version, about, icon)
        (self.isOn, self.canChange, self.isPrivateAllowed) = (isOn, canChange, isPrivateAllowed)
        (self.isFromStore, self.options, self.permissions, self.shortcuts) = (isFromStore, options, permissions, shortcuts)
    }
}

/// Only the person answers it, never AI.
public struct ExtensionQuestion: Identifiable {
    public enum Kind: Sendable {
        case install
        /// It is off, because a new version wants to do more.
        case turnOn
        /// It asks for something it left out before.
        case allowMore
    }

    public let id: UInt64
    public let kind: Kind
    public let name: String
    public let permissions: [ExtensionPermission]
    public let icon: NSImage?
    /// Nil when no page asks: the list in Settings does, or the extension itself.
    public weak var page: (any PageEngine)?

    public init(
        id: UInt64, kind: Kind, name: String, permissions: [ExtensionPermission], icon: NSImage? = nil,
        page: (any PageEngine)? = nil
    ) {
        (self.id, self.kind, self.name, self.permissions) = (id, kind, name, permissions)
        (self.icon, self.page) = (icon, page)
    }
}

public enum ExtensionEvent {
    case asks(ExtensionQuestion)
    /// Its page went away. The answer was no.
    case questionEnded(ExtensionQuestion.ID)
    case installed(id: String, name: String)
    case failed(String)
    /// Something about an installed one is different.
    case listChanged
}

public protocol ExtensionEngine: AnyObject {
    /// What happens to the extensions of the profile. Each window has a delegate besides.
    var extensionEvent: (ExtensionEvent) -> Void { get set }
    func reply(to question: ExtensionQuestion.ID, _ isAllowed: Bool)

    func installedExtensions() async throws(PageControlError) -> [InstalledExtension]
    /// Turning one on can lead to a question.
    func setExtension(_ id: String, isOn: Bool)
    func setExtension(_ id: String, isPrivateAllowed: Bool)
    /// - Parameter keys: As in a manifest, "Command+Shift+Y". Empty takes them away.
    func setExtension(_ id: String, keys: String, for command: String)
    func removeExtension(_ id: String)

    /// Keys that Selancar has no use for.
    /// - Returns: Whether an extension took them.
    func pressKeys(_ event: NSEvent, in window: NSWindow) -> Bool
    func closeSidePanel(in window: NSWindow)

    /// Each window has its own buttons, because they are about the page in it.
    func setExtensionDelegate(_ delegate: any ExtensionEngineDelegate, in window: NSWindow)
    func extensionButtons(in window: NSWindow) -> [ExtensionButton]

    func pressExtension(_ id: String, in window: NSWindow)
    /// Loads an unpacked extension. Returns what went wrong, or nil.
    func loadExtension(at folder: URL) async -> String?
    func closeExtensionPopup(in window: NSWindow)
}

public protocol ExtensionEngineDelegate: AnyObject {
    func extensionButtonsDidChange()
    func extensionDidOpenPopup(_ id: String, view: NSView, size: CGSize)
    func extensionPopupDidResize(to size: CGSize)
    func extensionPopupDidClose()
    /// Also when another one takes the place of the one that is open.
    func extensionDidOpenSidePanel(_ id: String, name: String, view: NSView)
    func extensionSidePanelDidClose()
}

/// Reading and using a page the way a person would. The base for the AI tools, without any AI.
public protocol PageControl: PageEngine {
    /// While controlled, a page that is not shown runs at full speed and believes it has the keyboard.
    /// The window, the real keyboard focus and the pointer stay as they are.
    var isControlled: Bool { get set }
    /// Address, title, text and usable elements as JSON.
    func read() async throws -> String
    func scroll(by offset: CGVector) async throws
    /// Types into the element that has the focus inside the page.
    func type(_ text: String) async throws
    /// Clicks an element from the last read.
    func click(element: Int) async throws
}

public struct PageControlError: Error {
    public let reason: String
    public init(reason: String) { self.reason = reason }
}
