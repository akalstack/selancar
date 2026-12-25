import AppKit

/// What an assistive app finds in a window: the same tree VoiceOver walks through.
struct AccessibilityTree {
    struct Item {
        var role: String
        var name: String
        var value: String
        var frame: CGRect
        var depth: Int
        var isEnabled: Bool
        var object: NSObject
    }

    private(set) var items: [Item] = []

    init(_ view: NSView) {
        var seen: Set<ObjectIdentifier> = []
        visit(view, 0, &seen)
    }

    private mutating func visit(_ element: Any, _ depth: Int, _ seen: inout Set<ObjectIdentifier>) {
        guard depth < 80, let object = element as? NSObject, seen.insert(ObjectIdentifier(object)).inserted else { return }
        if let view = object as? NSView, view.isHidden || view.alphaValue == 0 { return }
        // SwiftUI's elements answer these without saying that they follow the protocol.
        func ask(_ name: String) -> Any? {
            object.responds(to: Selector(name)) ? object.perform(Selector(name))?.takeUnretainedValue() : nil
        }
        func flag(_ name: String, _ usual: Bool) -> Bool {
            guard object.responds(to: Selector(name)), let method = object.method(for: Selector(name)) else { return usual }
            typealias Getter = @convention(c) (NSObject, Selector) -> Bool
            return unsafeBitCast(method, to: Getter.self)(object, Selector(name))
        }
        let isItem = flag("isAccessibilityElement", !(object is NSView))
        if flag("isAccessibilityHidden", false) { return }
        if isItem, !(object is NSWindow) {
            // A form of macOS names its menus by the words beside them.
            let title = (ask("accessibilityTitleUIElement") as? NSObject).flatMap { title in
                ["accessibilityValue", "accessibilityLabel", "accessibilityTitle"].lazy
                    .compactMap { title.perform(Selector($0))?.takeUnretainedValue() as? String }.first { !$0.isEmpty }
            }
            let words = [ask("accessibilityLabel"), ask("accessibilityTitle"), title].compactMap {
                ($0 as? NSAttributedString)?.string ?? $0 as? String
            }
            .first { !$0.isEmpty }
            let value = ask("accessibilityValue")
            var frame = CGRect.zero
            let selector = Selector(("accessibilityFrame"))
            if object.responds(to: selector), let method = object.method(for: selector) {
                typealias Getter = @convention(c) (NSObject, Selector) -> CGRect
                frame = unsafeBitCast(method, to: Getter.self)(object, selector)
            }
            items.append(
                Item(
                    role: (ask("accessibilityRole") as? String ?? "").replacingOccurrences(of: "AX", with: ""),
                    name: words ?? "",
                    value: (value as? String) ?? (value as? NSAttributedString)?.string ?? value.map { "\($0)" } ?? "",
                    frame: frame, depth: depth, isEnabled: flag("isAccessibilityEnabled", true), object: object))
        }
        // The parts of a scroll bar and of the arrows beside a time are Apple's.
        if object is NSScroller || ask("accessibilityRole") as? String == "AXIncrementor" { return }
        // A list has stand-ins for its rows until somebody asks for one.
        if let table = object as? NSTableView {
            for row in 0..<table.numberOfRows {
                if let view = table.view(atColumn: 0, row: row, makeIfNecessary: true) { visit(view, depth + 1, &seen) }
            }
            return
        }
        for child in ask("accessibilityChildren") as? [Any] ?? [] { visit(child, depth + (isItem ? 1 : 0), &seen) }
    }

    static let controls: Set<String> = [
        "Button", "CheckBox", "PopUpButton", "MenuButton", "TextField", "TextArea", "Slider", "RadioButton", "Link", "Image",
        "ComboBox", "SearchField", "Switch",
    ]

    var controls: [Item] { items.filter { Self.controls.contains($0.role) } }

    func names(_ role: String) -> [String] { items.filter { $0.role == role }.map(\.name) }

    func has(_ role: String, _ name: String) -> Bool { items.contains { $0.role == role && $0.name.hasPrefix(name) } }

    var description: String {
        items.map {
            "\(String(repeating: "  ", count: $0.depth))\($0.role) “\($0.name)”\($0.value.isEmpty ? "" : " = \($0.value.prefix(60))")"
                + "\($0.isEnabled ? "" : " (off)") \(Int($0.frame.width))×\(Int($0.frame.height))"
        }.joined(separator: "\n")
    }
}

extension AccessibilityTree {
    /// SwiftUI makes the tree only once somebody asks for it, as VoiceOver does.
    static func listen() {
        NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
    }
}
