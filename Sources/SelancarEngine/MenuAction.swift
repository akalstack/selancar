import AppKit

/// What a menu item does. The item keeps it.
public final class MenuAction: NSObject {
    private let run: () -> Void
    private init(_ run: @escaping () -> Void) { self.run = run }
    @objc private func choose() { run() }

    public static func item(_ title: String, _ run: @escaping () -> Void) -> NSMenuItem {
        let action = MenuAction(run), item = NSMenuItem(title: title, action: #selector(choose), keyEquivalent: "")
        item.target = action
        item.representedObject = action
        return item
    }
}
