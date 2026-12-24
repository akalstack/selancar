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
    /// Command-Return, with Shift or without. Returns true when it used it.
    var commandReturn: (_ hasShift: Bool) -> Bool = { _ in false }

    /// Whether files and long texts are taken as cards.
    var takesFiles: () -> Bool = { false }
    var tookFiles: ([Draft]) -> Void = { _ in }

    static let lineHeight: CGFloat = 20
    /// Beside the text, so the cursor in front of the first letter is not cut in half.
    static let side: CGFloat = 4
    /// Where more text follows, it fades out over this height.
    static let softEdge: CGFloat = 14

    static func make(_ colors: LiveColors) -> InputTextView {
        // The older text system measures a few lines faster than a frame.
        let view = InputTextView(usingTextLayoutManager: false)
        view.isRichText = false
        view.setAccessibilityEnabled(true)
        view.importsGraphics = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.font = Typeface.font(16, in: colors.style.font)
        view.textColor = Theme.ink.ns(colors)
        view.insertionPointColor = Theme.accent.ns(colors)
        view.selectedTextAttributes = [.backgroundColor: Theme.selection.ns(colors)]
        view.textContainerInset = CGSize(width: side, height: 0)
        view.textContainer?.lineFragmentPadding = 0
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        // As the person set it for the Mac.
        view.isAutomaticTextReplacementEnabled = NSSpellChecker.isAutomaticTextReplacementEnabled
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

    /// The placeholder comes and goes with it.
    private var hasText = false

    /// Set by the app, such as when a message is sent or a draft comes back.
    override var string: String {
        didSet {
            hasText = !string.isEmpty
            needsDisplay = true
        }
    }

    override func didChangeText() {
        super.didChangeText()
        wakeCursor()
        // AppKit draws the lines that changed. All of a long text would take longer than a frame.
        if string.isEmpty == hasText { needsDisplay = true }
        hasText = !string.isEmpty
        changed()
        cursorMoved()
        showCursor()
    }

    /// Every change of the selection comes through here, also that of undo.
    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        let old = selectedRange()
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        guard !stillSelecting else { return }
        cursorMoved()
        guard !selectsAll else { return }
        let range = selectedRange()
        // Undo puts the cursor behind the text that is back, and then selects that text. Its end is what counts.
        let startMoved = !isUndoing && range.length > 0 && range.upperBound == old.upperBound
        showCursor(at: startMoved ? range.lowerBound : range.upperBound)
    }

    private var isUndoing: Bool { undoManager?.isUndoing == true || undoManager?.isRedoing == true }

    /// Undo shows what is back, but only the first 3000 letters of it. The end is where somebody goes on.
    override func scrollRangeToVisible(_ range: NSRange) {
        if isUndoing { showCursor() } else { super.scrollRangeToVisible(range) }
    }

    /// This selects without going anywhere.
    private var selectsAll = false
    override func selectAll(_ sender: Any?) {
        selectsAll = true
        super.selectAll(sender)
        selectsAll = false
    }

    /// AppKit scrolls when the cursor is outside. A line in the soft edge is hard to read too, so this keeps clear of it.
    /// - Parameter place: The end of the selection that moves. Without one, the cursor.
    func showCursor(at place: Int? = nil) {
        guard let layoutManager, let textContainer, let clip = enclosingScrollView?.contentView,
            frame.height > clip.bounds.height + 0.5 || layoutManager.extraLineFragmentRect.maxY > clip.bounds.maxY
        else { return }
        let end = place ?? selectedRange().upperBound, length = (string as NSString).length
        let line =
            end == length && layoutManager.extraLineFragmentTextContainer != nil
            ? layoutManager.extraLineFragmentRect
            : layoutManager.boundingRect(
                forGlyphRange: layoutManager.glyphRange(
                    forCharacterRange: NSRange(location: min(end, max(0, length - 1)), length: length == 0 ? 0 : 1),
                    actualCharacterRange: nil),
                in: textContainer)
        sizeToFit()
        let wanted = CGRect(x: 0, y: line.minY + textContainerOrigin.y, width: 1, height: line.height)
        super.scrollToVisible(wanted.insetBy(dx: 0, dy: -Self.softEdge).intersection(bounds))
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
        // While an input method composes, every key is about the word that is not finished yet.
        if hasMarkedText() {
            if selector == #selector(insertNewline(_:)) { return unmarkText() }
            return super.doCommand(by: selector)
        }
        if !command(selector) { super.doCommand(by: selector) }
    }

    private static func isReturn(_ event: NSEvent) -> Bool { [36, 76].contains(event.keyCode) }

    override func keyDown(with event: NSEvent) {
        // macOS takes Shift-Return for a plain Return.
        guard Self.isReturn(event), !hasMarkedText(), !event.modifierFlags.isDisjoint(with: [.shift, .option]),
            event.modifierFlags.isDisjoint(with: [.command, .control])
        else { return super.keyDown(with: event) }
        insertNewlineIgnoringFieldEditor(nil)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let used = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard Self.isReturn(event), used == .command || used == [.command, .shift],
            window?.firstResponder === self, !hasMarkedText(), commandReturn(used.contains(.shift))
        else {
            return super.performKeyEquivalent(with: event)
        }
        return true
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
        WorkCount.drewText(dirtyRect.height)
        guard string.isEmpty, !hasMarkedText() else { return }
        placeholder.draw(
            at: CGPoint(x: Self.side, y: 0),
            withAttributes: [.font: font ?? .systemFont(ofSize: 16), .foregroundColor: Theme.quiet.ns(in: self)])
    }
}

/// Keeps the text in its box. What does not fit is scrolled to, and fades out where it goes on.
final class InputScrollView: NSScrollView {
    init(_ text: InputTextView) {
        super.init(frame: .zero)
        wantsLayer = true
        drawsBackground = false
        hasVerticalScroller = true
        scrollerStyle = .overlay
        autohidesScrollers = true
        verticalScrollElasticity = .none
        automaticallyAdjustsContentInsets = false
        // To VoiceOver it is one field.
        setAccessibilityElement(false)
        documentView = text
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    private var isLonger: Bool { (documentView?.frame.height ?? 0) > contentView.bounds.height + 0.5 }

    override func scrollWheel(with event: NSEvent) {
        if isLonger { super.scrollWheel(with: event) } else { nextResponder?.scrollWheel(with: event) }
    }

    override func reflectScrolledClipView(_ clip: NSClipView) {
        super.reflectScrolledClipView(clip)
        showEdges()
    }

    override func layout() {
        super.layout()
        showEdges()
    }

    /// Core Animation fades the edges, so scrolling draws nothing again.
    private func showEdges() {
        let seen = contentView.bounds, full = documentView?.frame.height ?? 0
        let above = isLonger && seen.minY > 0.5, below = isLonger && full - seen.maxY > 0.5
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard above || below else {
            layer?.mask = nil
            return
        }
        let mask = layer?.mask as? CAGradientLayer ?? CAGradientLayer()
        let edge = Double(InputTextView.softEdge / max(bounds.height, 1))
        mask.frame = bounds
        mask.locations = [0, edge, 1 - edge, 1].map { NSNumber(value: $0) }
        let ends = [above, false, false, below].map { $0 ? NSColor.clear.cgColor : NSColor.black.cgColor }
        mask.colors = ends
        if layer?.mask !== mask { layer?.mask = mask }
    }
}
