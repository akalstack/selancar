import AppKit
import ObjectiveC

/// The address in the open bar begins with the name of the site. Copied, cut or dragged with its beginning, it is the
/// whole address, so that it works everywhere else.
///
/// SwiftUI accepts only its own editor behind a text field, so that one learns it, once.
enum AddressCopy {
    private static var taught: Set<ObjectIdentifier> = []

    static func teach(_ editor: NSTextView) {
        guard let kind = object_getClass(editor), taught.insert(ObjectIdentifier(kind)).inserted else { return }
        let name = #selector(NSTextView.writeSelection(to:types:))
        guard let method = class_getInstanceMethod(kind, name), let usual = class_getMethodImplementation(kind, name)
        else { return }
        typealias Write = @convention(c) (NSTextView, Selector, NSPasteboard, NSArray) -> Bool
        let write = unsafeBitCast(usual, to: Write.self)
        let block: @convention(block) (NSTextView, NSPasteboard, NSArray) -> Bool = { editor, board, types in
            guard let address = address(in: editor) else { return write(editor, name, board, types) }
            board.declareTypes([.string], owner: nil)
            return board.setString(address, forType: .string)
        }
        class_replaceMethod(kind, name, imp_implementationWithBlock(block), method_getTypeEncoding(method))
    }

    /// Nil when what is selected is no address with something hidden.
    private static func address(in editor: NSTextView) -> String? {
        let range = editor.selectedRange()
        guard range.location == 0, range.length > 0, let shell = (editor.window as? BrowserWindow)?.shell,
            (shell.stage as? StageView)?.isInBar(editor) == true
        else { return nil }
        let part = (editor.string as NSString).substring(with: range), whole = shell.bar.whole(of: part)
        return whole == part ? nil : whole
    }
}
