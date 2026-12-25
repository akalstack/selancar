import SelancarCore
import SwiftUI

/// The reader view of the page in view.
extension ShellModel {
    private var readerPage: PageModel? { barPage(nil) }
    var isReading: Bool { isReading(nil) }
    func isReading(_ tab: TabID?) -> Bool { barPage(tab)?.origin != nil }
    /// The page is an article, or its article is shown.
    var canRead: Bool { canRead(nil) }
    func canRead(_ tab: TabID?) -> Bool { barPage(tab).map { $0.origin != nil || $0.isArticle == true } ?? false }

    func toggleReader() {
        guard let id = store.activeID, canRead else { return }
        closeFind(returnsKeyboard: false)
        if isReading {
            isReaderPanelOpen = false
            store.closeReader(id, byHand: true)
        } else {
            Task { [weak self] in
                guard let self, await !store.openReader(id) else { return }
                notify(Notice(text: say("The article on this page could not be found"), kind: "reader"))
            }
        }
    }

    func toggleReaderPanel() { withAnimation(motion.fade) { isReaderPanelOpen.toggle() } }
    var showsReaderPanel: Bool { isReaderPanelOpen && isReading }

    /// The same for all articles.
    var readerLook: ReaderLook {
        get { readerChoice }
        set {
            readerChoice = newValue
            Preferences.reader = newValue
            store.restyleReaders()
        }
    }

    var alwaysReadsHere: Bool { space.sites.rules.alwaysReads(readerPage?.url) }
    func setAlwaysReadsHere(_ reads: Bool) {
        guard let url = readerPage?.url else { return }
        space.sites.change { $0.setAlwaysReads(reads, url) }
    }
}

/// At the end of the address bar. Only an article has them, so everywhere else nothing stands there.
struct ReaderButtons: View {
    let shell: ShellModel
    /// One of several pages side by side. Nil for the page in view.
    var pane: PaneModel?
    static func width(_ shell: ShellModel, _ tab: TabID? = nil) -> CGFloat {
        (shell.proxyMark(tab) == nil ? 0 : 28) + TranslateButtons.width(shell, tab) + MacroMark.width(shell, tab)
            + (shell.canRead(tab) ? shell.isReading(tab) ? 56 : 28 : 0)
    }

    var body: some View {
        let tab = pane?.tab
        HStack(spacing: 0) {
            if let mark = shell.proxyMark(tab) {
                IconButton(symbol: "network", label: mark, size: 28, iconSize: 12) { shell.openSettings(.profiles) }
            }
            MacroMark(shell: shell, tab: tab)
            TranslateButtons(shell: shell, tab: tab)
            if shell.isReading(tab) {
                IconButton(symbol: "textformat.size", label: say("How Articles Look"), size: 28, iconSize: 12) {
                    shell.act(on: tab) { shell.toggleReaderPanel() }
                }
            }
            if shell.canRead(tab) {
                IconButton(
                    symbol: shell.isReading(tab) ? "text.page.fill" : "text.page",
                    label: shell.isReading(tab) ? say("Show the Whole Page") : say("Show Only the Article"),
                    keys: shell.keys(.readerView), size: 28, iconSize: 12
                ) { shell.act(on: tab) { shell.toggleReader() } }
                .accessibilityAddTraits(shell.isReading(tab) ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
    }
}

/// How articles look: size, width, letters and colors.
struct ReaderCard: View {
    let shell: ShellModel
    static let height: CGFloat = 238
    private static let row: CGFloat = 38

    var body: some View {
        let look = Binding {
            shell.readerLook
        } set: {
            shell.readerLook = $0
        }
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(say("How articles look")).words(13, .semibold).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                IconButton(symbol: "xmark", label: say("Close"), iconSize: 11) { shell.toggleReaderPanel() }
            }
            .frame(height: Self.row)
            row(say("Text size")) {
                IconButton(symbol: "minus", label: say("Smaller Text"), iconSize: 11) { look.wrappedValue.change(by: -1) }
                    .disabled(!look.wrappedValue.canShrink)
                Text("\(ReaderLook.sizes[look.wrappedValue.size])").words(12).monospacedDigit().foregroundStyle(Theme.quiet)
                    .frame(width: 22)
                IconButton(symbol: "plus", label: say("Larger Text"), iconSize: 11) { look.wrappedValue.change(by: 1) }
                    .disabled(!look.wrappedValue.canGrow)
            }
            row(say("Lines")) {
                ChoiceBar(say("Width of the lines"), selection: look.width) {
                    ForEach(ReaderLook.Width.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            row(say("Letters")) {
                ChoiceBar(say("Letters"), selection: look.font) {
                    Text(say("Sans")).tag(ReaderLook.Font.sans)
                    Text(say("Serif")).tag(ReaderLook.Font.serif)
                }
            }
            row(say("Colors")) {
                ChoiceBar(say("Colors"), selection: look.colors) {
                    Text(say("Theme")).tag(ReaderLook.Colors.theme)
                    Text(say("Warm paper")).tag(ReaderLook.Colors.paper)
                }
            }
            SwitchRow(title: say("Always use it here"), detail: "", isOn: shell.alwaysReadsHere) { shell.setAlwaysReadsHere($0) }
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(FloatingPanel(shape: Rounded(Theme.sheetRadius)))
        .onExitCommand { shell.toggleReaderPanel() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("How articles look"))
    }

    private func row(_ title: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack(spacing: 4) {
            Text(title).words(13).foregroundStyle(Theme.ink)
            Spacer(minLength: 8)
            control()
        }
        .frame(height: Self.row)
    }
}
