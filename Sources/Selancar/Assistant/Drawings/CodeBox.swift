import AppKit
import SelancarCore
import SwiftUI

/// Something in an answer that is not words: code, a diagram, a chart. The text keeps room for it, and it lies there.
class AnswerBox: NSView {
    /// What is copied for it.
    var words: String { "" }
    /// It has another height.
    var resized: () -> Void = {}
    /// What it lies on.
    var paper = Theme.surface
    override var isFlipped: Bool { true }

    /// Whether it can show this. Otherwise another box takes its place.
    func takes(_ code: AnswerDocument.Code) -> Bool { false }
    func show(_ code: AnswerDocument.Code) {}
    func height(for width: CGFloat) -> CGFloat { 0 }
    /// What came since the last question, from top to bottom, each with a number that grows.
    func takeNew() -> [(line: Int, rect: CGRect)] { [] }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// The room for a box in the text. It draws nothing itself.
nonisolated final class BoxRoom: NSTextAttachment {
    @MainActor private(set) weak var box: AnswerBox?

    @MainActor static func room(for box: AnswerBox) -> BoxRoom {
        let room = BoxRoom(data: nil, ofType: nil)
        room.box = box
        room.attachmentCell = Cell(box)
        return room
    }

    @MainActor private final class Cell: NSTextAttachmentCell {
        private weak var box: AnswerBox?

        init(_ box: AnswerBox) {
            self.box = box
            super.init(textCell: "")
        }

        required init(coder: NSCoder) { fatalError("Not used") }

        override nonisolated func cellFrame(
            for textContainer: NSTextContainer, proposedLineFragment line: NSRect, glyphPosition position: NSPoint,
            characterIndex index: Int
        ) -> NSRect {
            // Text is only laid out on the main thread.
            MainActor.assumeIsolated { NSRect(x: 0, y: 0, width: line.width, height: box?.height(for: line.width) ?? 0) }
        }

        override nonisolated func cellBaselineOffset() -> NSPoint { .zero }
        override func draw(withFrame frame: NSRect, in view: NSView?) {}
        override func draw(withFrame frame: NSRect, in view: NSView?, characterIndex index: Int) {}
        override func draw(
            withFrame frame: NSRect, in view: NSView?, characterIndex index: Int, layoutManager: NSLayoutManager
        ) {}
        override func wantsToTrackMouse() -> Bool { false }
    }
}

/// Code with its language, colors and a way to copy it. Long lines move sideways or wrap, and long code is folded.
final class CodeBox: AnswerBox {
    /// Longer code shows this many lines until somebody wants all.
    static let folded = 25
    static let lineHeight: CGFloat = 17
    private static let header: CGFloat = 32, footer: CGFloat = 34, end: CGFloat = 12, side: CGFloat = 12
    /// Longer lines are cut for the eye. A copy has all of it.
    private static let longestLine = 5_000
    /// So many lines get their colors at once. The colors of more come a moment later.
    private static let colorsNow = 200

    /// Its open state changed: "code" or "wrap". The chat remembers it.
    var keep: (String) -> Void = { _ in }
    private var code = AnswerDocument.Code(id: 0, language: "")
    private let model = CodeBoxModel()
    private let scroll = SidewaysScroll()
    let text: CodeText
    private let head: HostView<AnyView>
    private var foot: HostView<AnyView>?
    private let motion: MotionSettings
    private let look: ProfileLook?
    private var reader = CodeReader(language: "")
    private var isOpen: Bool
    /// How many lines are in the text view.
    private var drawn = 0
    /// How many lines were shown to whoever covers new ones.
    private var seen = 0
    private var widest: CGFloat = 0
    private var wrapped: [CGFloat: CGFloat] = [:]
    private var coloring: Task<Void, Never>?

    init(motion: MotionSettings, look: ProfileLook?, isOpen: Bool, wraps: Bool) {
        (self.motion, self.look) = (motion, look)
        text = CodeText.make(look?.live ?? .standard)
        self.isOpen = isOpen
        head = HostView(rootView: AnyView(EmptyView()))
        super.init(frame: .zero)
        wantsLayer = true
        model.wraps = wraps
        text.wraps = wraps
        head.name = "Code"
        head.rootView = AnyView(
            CodeHeader(model: model, copy: { [weak self] in self?.copyAll() }, wrap: { [weak self] in self?.toggleWrap() })
                .stageEnvironment(motion, look))
        scroll.documentView = text
        addSubview(scroll)
        addSubview(head)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var words: String { code.lines.joined(separator: "\n") }
    override func takes(_ code: AnswerDocument.Code) -> Bool { code.language == self.code.language }

    // MARK: Lines

    private var canFold: Bool { code.lines.count > Self.folded }
    private var shownLines: Int { canFold && !isOpen ? Self.folded : code.lines.count }

    override func show(_ code: AnswerDocument.Code) {
        let isSame = code.lines.count >= drawn && code.lines.prefix(drawn).elementsEqual(self.code.lines.prefix(drawn))
        if code.language != self.code.language || !isSame || drawn == 0 { restart(code.language) }
        self.code = code
        draw()
        if model.count != code.lines.count { model.count = code.lines.count }
        setAccessibilityLabel(
            "Code, \(model.language), \(code.lines.count) \(code.lines.count == 1 ? "line" : "lines")")
    }

    private func restart(_ language: String) {
        coloring?.cancel()
        reader = CodeReader(language: language)
        model.language = CodeReader.name(of: language)
        text.textStorage?.setAttributedString(NSAttributedString())
        text.marks = [:]
        (drawn, seen, widest, wrapped) = (0, 0, 0, [:])
    }

    /// Writes the lines that are shown and are not there yet.
    private func draw() {
        let count = shownLines
        guard count > drawn, let storage = text.textStorage else { return }
        let new = code.lines[drawn..<count].map { $0.utf16.count > Self.longestLine ? $0.prefix(Self.longestLine) + "…" : $0 }
        let isMany = new.count > Self.colorsNow
        let start = storage.length
        let part = NSMutableAttributedString(
            string: (drawn > 0 ? "\n" : "") + new.joined(separator: "\n"), attributes: text.plain)
        if !isMany {
            var place = drawn > 0 ? 1 : 0
            for (index, line) in new.enumerated() {
                color(part, at: place, line: drawn + index, reader.read(line))
                place += line.utf16.count + 1
            }
        }
        storage.append(part)
        for line in new { widest = max(widest, CodeText.width(of: line)) }
        let from = drawn
        drawn = count
        wrapped = [:]
        if isMany { colorLater(new, from: from, at: start + (from > 0 ? 1 : 0)) }
        needsLayout = true
    }

    private func color(_ part: NSMutableAttributedString, at place: Int, line: Int, _ parts: [CodeReader.Part]) {
        for found in parts {
            let range = NSRange(location: place + found.range.lowerBound, length: found.range.count)
            guard NSMaxRange(range) <= part.length else { continue }
            part.addAttribute(.foregroundColor, value: Theme.code(found.tint).ns(text.colors), range: range)
            if found.tint == .added || found.tint == .removed { text.marks[line] = found.tint }
        }
    }

    /// Hundreds of lines are read beside the main thread. They are there already, only without colors.
    private func colorLater(_ lines: [String], from first: Int, at start: Int) {
        let reader = reader
        coloring = Task { [weak self] in
            let (found, after) = await Self.read(lines, with: reader)
            guard !Task.isCancelled, let self, let storage = text.textStorage else { return }
            self.reader = after
            storage.beginEditing()
            var place = start
            for (index, line) in lines.enumerated() {
                color(storage, at: place, line: first + index, found[index])
                place += line.utf16.count + 1
            }
            storage.endEditing()
            text.needsDisplay = true
        }
    }

    @concurrent private nonisolated static func read(
        _ lines: [String], with reader: CodeReader
    ) async -> ([[CodeReader.Part]], CodeReader) {
        var reader = reader
        return (lines.map { reader.read($0) }, reader)
    }

    // MARK: Size

    private func textHeight(for width: CGFloat) -> CGFloat {
        guard model.wraps else { return CGFloat(drawn) * Self.lineHeight }
        let width = max(40, width - Self.side * 2)
        if let known = wrapped[width] { return known }
        let height = text.height(for: width)
        if wrapped.count > 24 { wrapped = [:] }
        wrapped[width] = height
        return height
    }

    override func height(for width: CGFloat) -> CGFloat {
        ceil(Self.header + textHeight(for: width) + (canFold ? Self.footer : Self.end))
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let width = bounds.width, lines = textHeight(for: width)
        head.frame = CGRect(x: 0, y: 0, width: width, height: Self.header)
        scroll.frame = CGRect(x: 0, y: Self.header, width: width, height: lines)
        let room = width - Self.side * 2
        text.wrap(to: model.wraps ? room : nil)
        text.frame = CGRect(x: 0, y: 0, width: model.wraps ? width : max(width, ceil(widest) + Self.side * 2), height: lines)
        let isLong = widest > room
        if model.isLong != isLong { model.isLong = isLong }
        if canFold, foot == nil {
            let new = HostView(
                rootView: AnyView(
                    CodeFooter(model: model) { [weak self] in self?.toggleFold() }
                        .stageEnvironment(motion, look)))
            model.isOpen = isOpen
            foot = new
            addSubview(new)
        }
        foot?.isHidden = !canFold
        foot?.frame = CGRect(x: 0, y: Self.header + lines, width: width, height: Self.footer)
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.field.ns(in: self).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
    }

    override func takeNew() -> [(line: Int, rect: CGRect)] {
        let count = drawn
        guard count > seen || seen == 0 else { return [] }
        let first = seen
        seen = max(count, 1)
        // The lines have one height, except where they wrap. Then what is new comes as one.
        guard !model.wraps, count - first <= 60, count > 0 else { return [(first, bounds)] }
        return (first..<count).map { line in
            let top = line == 0 ? 0 : Self.header + CGFloat(line) * Self.lineHeight
            let bottom = line == count - 1 ? bounds.height : Self.header + CGFloat(line + 1) * Self.lineHeight
            return (line, CGRect(x: 0, y: top, width: bounds.width, height: bottom - top))
        }
    }

    // MARK: Buttons

    private func copyAll() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(words, forType: .string)
        model.wasCopied()
    }

    func toggleWrap() {
        model.wraps.toggle()
        text.wraps = model.wraps
        wrapped = [:]
        keep("wrap")
        change()
    }

    func toggleFold() {
        isOpen.toggle()
        model.isOpen = isOpen
        keep("code")
        if isOpen {
            draw()
        } else if let storage = text.textStorage {
            // The first lines stay as they are.
            coloring?.cancel()
            storage.setAttributedString(NSAttributedString())
            restart(code.language)
            draw()
            seen = drawn
        }
        change()
    }

    private func change() {
        needsLayout = true
        resized()
        if let scroll = scroll.contentView as NSClipView? { scroll.scroll(to: .zero) }
    }
}

@Observable
private final class CodeBoxModel {
    var language = ""
    var count = 0
    var isOpen = false
    var wraps = false
    /// A line does not fit.
    var isLong = false
    private(set) var isCopied = false
    @ObservationIgnored private var forgetting: Task<Void, Never>?

    func wasCopied() {
        isCopied = true
        forgetting?.cancel()
        forgetting = Task {
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { isCopied = false }
        }
    }
}

private struct CodeHeader: View {
    let model: CodeBoxModel
    let copy: () -> Void
    let wrap: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Text(model.language).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.quiet).lineLimit(1)
            Spacer(minLength: 8)
            if model.isLong || model.wraps {
                IconButton(
                    symbol: model.wraps ? "arrow.left.and.right" : "arrow.turn.down.left",
                    label: model.wraps ? "Keep each line in one row" : "Wrap long lines", size: 24, iconSize: 11, reach: 0,
                    action: wrap)
            }
            IconButton(
                symbol: model.isCopied ? "checkmark" : "square.on.square", label: model.isCopied ? "Copied" : "Copy the code",
                size: 24, iconSize: 11, reach: 0, action: copy)
        }
        .padding(.leading, 12).padding(.trailing, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct CodeFooter: View {
    let model: CodeBoxModel
    let toggle: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                Text(model.isOpen ? "Show less" : "Show all \(model.count) lines").monospacedDigit()
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                    .rotationEffect(.degrees(model.isOpen ? 180 : 0))
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(isHovering ? Theme.ink : Theme.quiet)
            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.985)).onHover { isHovering = $0 }
    }
}

/// Moves only sideways. Up and down belongs to the chat around it.
final class SidewaysScroll: NSScrollView {
    private var isSideways = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        drawsBackground = false
        hasHorizontalScroller = true
        scrollerStyle = .overlay
        autohidesScrollers = true
        verticalScrollElasticity = .none
        automaticallyAdjustsContentInsets = false
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func scrollWheel(with event: NSEvent) {
        // The fingers decide once, at the start. A wheel has no start.
        if event.phase == .began || event.phase == .mayBegin || (event.phase == [] && event.momentumPhase == []) {
            isSideways = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
        } else if event.phase == .changed, !isSideways, event.scrollingDeltaY == 0, event.scrollingDeltaX != 0 {
            isSideways = true
        }
        if isSideways, (documentView?.frame.width ?? 0) > frame.width {
            super.scrollWheel(with: event)
        } else {
            nextResponder?.scrollWheel(with: event)
        }
    }
}

/// The lines of code. Each has the same height, with or without colors.
final class CodeText: NSTextView {
    /// Lines that were added or taken away, by their number.
    var marks: [Int: CodeReader.Tint] = [:]
    var wraps = false

    private static let font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    private static let letter = font.maximumAdvancement.width
    private static let tab = 4

    fileprivate private(set) var colors = LiveColors.standard
    var plain: [NSAttributedString.Key: Any] {
        [.font: Self.font, .foregroundColor: Theme.ink.ns(colors), .paragraphStyle: Self.style]
    }

    private static let style = {
        let style = NSMutableParagraphStyle()
        (style.minimumLineHeight, style.maximumLineHeight) = (CodeBox.lineHeight, CodeBox.lineHeight)
        style.tabStops = []
        style.defaultTabInterval = letter * CGFloat(tab)
        style.baseWritingDirection = .leftToRight
        return style
    }()

    static func make(_ colors: LiveColors) -> CodeText {
        let view = CodeText(usingTextLayoutManager: false)
        view.colors = colors
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: 12, height: 0)
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = false
        view.textContainer?.size = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.layoutManager?.allowsNonContiguousLayout = true
        view.selectedTextAttributes = [.backgroundColor: Theme.selection.ns(colors)]
        view.setAccessibilityLabel("Code")
        return view
    }

    /// Letters of code are equally wide. Only others have to be measured.
    static func width(of line: String) -> CGFloat {
        var columns = 0
        for sign in line.utf8 {
            guard sign < 0x80 else { return NSAttributedString(string: line, attributes: [.font: font]).size().width }
            columns += sign == 0x09 ? tab - columns % tab : 1
        }
        return CGFloat(columns) * letter
    }

    func wrap(to width: CGFloat?) {
        let size = CGSize(width: width ?? .greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        if textContainer?.size != size { textContainer?.size = size }
    }

    /// How high its lines are when they wrap at a width.
    func height(for width: CGFloat) -> CGFloat {
        guard let layoutManager, let textContainer else { return 0 }
        wrap(to: width)
        layoutManager.ensureLayout(for: textContainer)
        return ceil(layoutManager.usedRect(for: textContainer).height)
    }

    /// Added and removed lines have a soft ground as well as their sign.
    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard !marks.isEmpty, !wraps else { return }
        let first = max(0, Int(rect.minY / CodeBox.lineHeight)), last = Int(rect.maxY / CodeBox.lineHeight)
        for line in first...max(first, last) {
            guard let tint = marks[line] else { continue }
            Theme.code(tint).opacity(0.1).ns(colors).setFill()
            NSRect(x: 0, y: CGFloat(line) * CodeBox.lineHeight, width: bounds.width, height: CodeBox.lineHeight)
                .fill(using: .sourceOver)
        }
    }
}
