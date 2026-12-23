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

public protocol ExtensionEngine: AnyObject {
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
