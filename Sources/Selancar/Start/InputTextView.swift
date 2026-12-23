import AppKit
import SwiftUI

/// The text of the one input. AppKit, so it has the keyboard in the same moment it is asked to, and keeps it
/// while the input travels.
final class InputTextView: NSTextView {
    var placeholder = "" { didSet { if placeholder != oldValue { needsDisplay = true } } }
    var changed: () -> Void = {}
    /// Also after every letter.
    var cursorMoved: () -> Void = {}
    var focusChanged: (Bool) -> Void = { _ in }
    /// Returns true when it used the key.
    var command: (Selector) -> Bool = { _ in false }

    /// Whether files and long texts are taken as cards.
    var takesFiles: () -> Bool = { false }
    var tookFiles: ([Draft]) -> Void = { _ in }

    static let lineHeight: CGFloat = 20

    static func make() -> InputTextView {
        // The older text system measures a few lines faster than a frame.
        let view = InputTextView(usingTextLayoutManager: false)
        view.isRichText = false
        view.setAccessibilityEnabled(true)
        view.importsGraphics = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.font = .systemFont(ofSize: 16)
        view.textColor = NSColor(Theme.ink)
        view.insertionPointColor = NSColor(Theme.accent)
        view.selectedTextAttributes = [.backgroundColor: NSColor(Theme.selection)]
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        // macOS shows its own hints at the text cursor. They do not travel with the input.
        view.inlinePredictionType = .no
        if #available(macOS 15, *) { view.writingToolsBehavior = .none }
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.minSize = .zero
        view.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        return view
    }

    var textHeight: CGFloat {
        guard let layoutManager, let textContainer else { return Self.lineHeight }
        layoutManager.ensureLayout(for: textContainer)
        return max(Self.lineHeight, ceil(layoutManager.usedRect(for: textContainer).height))
    }

    // MARK: Text cursor

    private var cursorRest: Task<Void, Never>?
    /// macOS fades the blinking cursor on every refresh, which is most of what an idle new tab costs. So it stands
    /// still when nobody has typed for a while, and blinks again with the next key or click.
    private func wakeCursor(isFocused: Bool = true) {
        cursorRest?.cancel()
        let indicator = subviews.lazy.compactMap { $0 as? NSTextInsertionIndicator }.first
        if indicator?.displayMode == .visible { indicator?.displayMode = .automatic }
        guard isFocused else { return }
        cursorRest = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled, let self, window?.firstResponder === self, window?.isKeyWindow == true else { return }
            for case let indicator as NSTextInsertionIndicator in subviews where indicator.displayMode == .automatic {
                indicator.displayMode = .visible
            }
        }
    }

    override func updateInsertionPointStateAndRestartTimer(_ restartFlag: Bool) {
        super.updateInsertionPointStateAndRestartTimer(restartFlag)
        wakeCursor(isFocused: window?.isKeyWindow == true)
    }

    override func didChangeText() {
        super.didChangeText()
        wakeCursor()
        needsDisplay = true
        changed()
        cursorMoved()
    }

    override func setSelectedRange(_ range: NSRange, affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRange(range, affinity: affinity, stillSelecting: stillSelecting)
        if !stillSelecting { cursorMoved() }
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became {
            focusChanged(true)
            wakeCursor()
        }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            focusChanged(false)
            wakeCursor(isFocused: false)
        }
        return resigned
    }

    override func doCommand(by selector: Selector) {
        if !command(selector) { super.doCommand(by: selector) }
    }

    // MARK: Files, pictures and long texts

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        super.readablePasteboardTypes + (takesFiles() ? [.fileURL, .png, .tiff] : [])
    }

    override func paste(_ sender: Any?) {
        let board = NSPasteboard.general
        guard takesFiles() else { return pasteAsPlainText(sender) }
        if Attachments.hasFiles(board) {
            Task { tookFiles(await Attachments.drafts(from: board)) }
        } else if let text = board.string(forType: .string), Attachments.isLong(text) {
            tookFiles([Attachments.draft(ofText: text)])
        } else {
            pasteAsPlainText(sender)
        }
    }

    /// The stage takes what comes from elsewhere, for the whole chat. Only words of this text are moved in it.
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { [.string] }

    private func isOwn(_ sender: (any NSDraggingInfo)?) -> Bool { sender?.draggingSource as? NSView === self }
    private var stage: StageView? {
        sequence(first: superview, next: { $0?.superview }).lazy.compactMap { $0 as? StageView }.first
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        isOwn(sender) ? super.draggingEntered(sender) : stage?.draggingEntered(sender) ?? []
    }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        isOwn(sender) ? super.draggingUpdated(sender) : stage?.draggingUpdated(sender) ?? []
    }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        if isOwn(sender) { super.draggingExited(sender) } else { stage?.draggingExited(sender) }
    }
    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        isOwn(sender) ? super.prepareForDragOperation(sender) : true
    }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        isOwn(sender) ? super.performDragOperation(sender) : stage?.performDragOperation(sender) ?? false
    }
    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        if isOwn(sender) { super.concludeDragOperation(sender) }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, !hasMarkedText() else { return }
        placeholder.draw(
            at: .zero, withAttributes: [.font: font ?? .systemFont(ofSize: 16), .foregroundColor: NSColor(Theme.quiet)])
    }
}
