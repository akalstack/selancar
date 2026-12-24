import SelancarCore
import SwiftUI

/// Something that is filled in, over a window: what it is about, cards with rows as in Settings, and the buttons below.
struct SheetForm<Content: View, Buttons: View>: View {
    let title: String
    let width: CGFloat
    /// Nil is as high as its rows. With a height it scrolls.
    var height: CGFloat?
    @ViewBuilder let content: Content
    @ViewBuilder let buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).words(17, .semibold).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                .padding(.horizontal, Theme.formEdge + 14).padding(.top, 22)
            if height == nil { form } else { FadingScroll { form } }
            HStack(spacing: 8) { buttons }
                .padding(.horizontal, Theme.formEdge).padding(.vertical, 16)
        }
        .frame(width: width, height: height)
        .background(Theme.surface)
        .asSheet()
        .buttonStyle(.quiet).tint(Theme.accent)
    }

    private var form: some View {
        CardForm { content }.padding(.horizontal, Theme.formEdge).padding(.bottom, 8)
    }
}

/// Words on the left, and a field to type in at the right edge.
struct SettingField: View {
    let title: String
    @Binding var text: String
    let prompt: String
    var isSecret = false
    var width: CGFloat = 250
    /// More than one line grows with the text.
    var lines = 1...1

    init(
        _ title: String, text: Binding<String>, prompt: String = "", isSecret: Bool = false, width: CGFloat = 250,
        lines: ClosedRange<Int> = 1...1
    ) {
        self.title = title
        _text = text
        (self.prompt, self.isSecret, self.width, self.lines) = (prompt, isSecret, width, lines)
    }

    var body: some View {
        LabeledContent(title) {
            Group {
                if lines.upperBound == 1 {
                    PromptField(title, text: $text, prompt: prompt, isSecret: isSecret).quietField()
                } else {
                    PromptField(title, text: $text, prompt: prompt, axis: .vertical, at: .topLeading).quietArea(lines)
                }
            }
            .frame(width: width)
        }
    }
}

extension View {
    /// A field of several lines, in a row.
    func quietArea(_ lines: ClosedRange<Int>) -> some View {
        textFieldStyle(.plain).labelsHidden().multilineTextAlignment(.leading).lineLimit(lines)
            .words(13).foregroundStyle(Theme.ink).padding(.horizontal, 10).padding(.vertical, 6)
            .background { QuietField() }
    }
}

/// A window beside the browser: a list on its ground, and a sheet with what is chosen there.
struct PanelSheet<List: View, Content: View>: View {
    var listWidth: CGFloat = 196
    @ViewBuilder let list: List
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) { list }
                .environment(\.isOnCard, true)
                // Below the buttons of the window.
                .padding(.horizontal, 8).padding(.top, 44).padding(.bottom, 10)
                .frame(width: listWidth, alignment: .topLeading).frame(maxHeight: .infinity, alignment: .top)
            VStack(spacing: 0) { content }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .clipShape(Rounded(Theme.sheetRadius))
                .background(
                    Rounded(Theme.sheetRadius).fill(Theme.pageLayer).shadow(color: Theme.shadow.opacity(0.08), radius: 6, y: 1)
                )
                .padding([.vertical, .trailing], ShellLayout.margin)
        }
        .background { FrameGround() }
        .ignoresSafeArea()
        .buttonStyle(.quiet).tint(Theme.accent)
    }
}

/// The title of such a sheet, and what can be done with all of it.
struct PanelHead<Buttons: View>: View {
    let title: String
    @ViewBuilder let buttons: Buttons

    var body: some View {
        HStack(spacing: 8) {
            Text(title).words(20, .semibold).foregroundStyle(Theme.ink).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            buttons
        }
        .frame(height: 32).padding(.leading, 16).padding(.trailing, 14).padding(.top, 14).padding(.bottom, 8)
    }
}

/// Nothing is there yet: what would be, and how to begin.
struct EmptyState<Buttons: View>: View {
    let symbol: String
    var title = ""
    let text: String
    /// Something the person should not overlook.
    var isWarning = false
    /// A name for whoever looks for more.
    var note: String?
    @ViewBuilder let buttons: Buttons

    var body: some View {
        VStack(spacing: 6) {
            Sign(symbol).font(.system(size: 24, weight: .light)).foregroundStyle(isWarning ? Theme.warning : Theme.symbol)
                .frame(width: 56, height: 56).background(Rounded(Theme.sheetRadius).fill(Theme.field))
                .padding(.bottom, 10).accessibilityHidden(true)
            if !title.isEmpty { Text(title).words(15, .semibold).foregroundStyle(Theme.ink) }
            Text(text).words(13).foregroundStyle(Theme.quiet).lineSpacing(2).multilineTextAlignment(.center)
                .frame(maxWidth: 360).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) { buttons }.padding(.top, 12)
            if let note {
                Text(note).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.quiet).textSelection(.enabled)
                    .padding(.top, 10)
            }
        }
        .padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension EmptyState where Buttons == EmptyView {
    init(symbol: String, title: String = "", text: String) { self.init(symbol: symbol, title: title, text: text) { EmptyView() } }
}
