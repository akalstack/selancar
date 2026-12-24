import SwiftUI

/// A field that says what goes in it while it is empty, in a color that can be read.
///
/// SwiftUI draws a `prompt` in a faint grey of the system and drops any other color, because the app is linked for the
/// SDK of macOS 14. So these words are ours, and the field itself has none.
struct PromptField: View {
    let title: String
    @Binding var text: String
    let prompt: String
    var axis = Axis.horizontal
    var isSecret = false
    /// Where the text of the field begins: at the end of the row in a form.
    var alignment = Alignment.leading
    /// Between the edge of the field and its text, for a field with a border.
    var inset: CGFloat = 0

    init(
        _ title: String, text: Binding<String>, prompt: String, axis: Axis = .horizontal, isSecret: Bool = false,
        at alignment: Alignment = .leading, inset: CGFloat = 0
    ) {
        self.title = title
        _text = text
        self.prompt = prompt
        self.axis = axis
        self.isSecret = isSecret
        self.alignment = alignment
        self.inset = inset
    }

    var body: some View {
        Group {
            if isSecret {
                SecureField(title, text: $text, prompt: Text(verbatim: ""))
            } else if axis == .vertical {
                TextField(title, text: $text, prompt: Text(verbatim: ""), axis: .vertical).makesNewLines()
            } else {
                TextField(title, text: $text, prompt: Text(verbatim: ""))
            }
        }
        // A plain field outside a form drops its title when the label is hidden.
        .accessibilityLabel(title)
        .overlay(alignment: alignment) {
            if text.isEmpty {
                Text(prompt).foregroundStyle(Theme.quiet).lineLimit(1).padding(.horizontal, inset)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

/// A word that an input method has not finished, such as one in Japanese. All keys are for it then.
enum Composing {
    static var isActive: Bool { (NSApp.currentEvent?.window?.firstResponder as? NSTextView)?.hasMarkedText() == true }
}

extension View {
    /// Shift-Return and Option-Return make a new line in a field of several lines, as in the input of a chat.
    func makesNewLines() -> some View {
        onKeyPress(keys: [.return], phases: .down) { press in
            guard !press.modifiers.isDisjoint(with: [.shift, .option]), press.modifiers.isDisjoint(with: [.command, .control]),
                let editor = NSApp.currentEvent?.window?.firstResponder as? NSTextView, !editor.hasMarkedText()
            else { return .ignored }
            editor.insertNewlineIgnoringFieldEditor(nil)
            return .handled
        }
    }
}
