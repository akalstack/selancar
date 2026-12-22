import AppKit
import SelancarCore
import SwiftUI

/// The words of one answer. All of it can be selected as one text, also while it is still being written.
struct AnswerView: NSViewRepresentable {
    let text: String
    /// More is coming, so symbols that are not finished stay hidden and new words fade in.
    let isGrowing: Bool
    let background: Color
    let open: (URL) -> Void
    @Environment(MotionSettings.self) private var motion

    func makeNSView(context: Context) -> AnswerTextView {
        let view = AnswerTextView.make()
        view.fades = isGrowing && motion.effects != .reduced
        return view
    }

    func updateNSView(_ view: AnswerTextView, context: Context) {
        view.open = open
        view.paper = background
        view.show(text, isComplete: !isGrowing)
        view.fades = motion.effects != .reduced
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: AnswerTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: nsView.height(for: width))
    }
}

/// Lays text out once, in its final place. New words are only covered for a moment: a layer in the color of the
/// paper lies over them and fades away. Core Animation does that alone, and no line can move.
final class AnswerTextView: NSTextView, NSTextViewDelegate {
    var open: (URL) -> Void = { _ in }
    var paper = Theme.surface
    var fades = false
    private var document = AnswerDocument()
    /// Where each block begins in the text.
    private var starts: [Int] = []
    private var tables: [Int: NSTextTable] = [:]
    private var rowCounts: [Int: Int] = [:]
    private var codeBox: NSTextBlock?
    private var quoteBox: NSTextBlock?
    private var measured: (width: CGFloat, length: Int, height: CGFloat)?
    static let revealTime = 0.24

    static func make() -> AnswerTextView {
        let view = AnswerTextView(usingTextLayoutManager: false)
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = false
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.linkTextAttributes = [.foregroundColor: NSColor(Theme.accent), .cursor: NSCursor.pointingHand]
        view.selectedTextAttributes = [.backgroundColor: NSColor(Theme.accent).withAlphaComponent(0.25)]
        view.wantsLayer = true
        view.delegate = view
        view.setAccessibilityLabel("Answer")
        return view
    }

    // MARK: Text

    func show(_ text: String, isComplete: Bool) {
        let old = document.blocks
        document.update(to: text, isComplete: isComplete)
        let new = document.blocks
        guard new != old, let storage = textStorage else { return }
        var same = 0
        while same < min(old.count, new.count), old[same] == new[same] { same += 1 }

        // Only what follows the last unchanged block is written again, and of that only what differs.
        let start = same == old.count ? storage.length : starts[same]
        starts.removeLast(starts.count - same)
        if same == 0 { (tables, rowCounts, codeBox) = ([:], [:], nil) }
        let tail = NSMutableAttributedString()
        for index in same..<new.count {
            starts.append(start + tail.length)
            tail.append(attributed(new[index], isFirst: index == 0, after: index > 0 ? new[index - 1] : nil))
        }
        let before = storage.string as NSString
        let after = tail.string as NSString
        var common = 0
        while common < min(after.length, storage.length - start),
            before.character(at: start + common) == after.character(at: common)
        {
            common += 1
        }
        let range = NSRange(location: start + common, length: storage.length - start - common)
        storage.replaceCharacters(
            in: range, with: tail.attributedSubstring(from: NSRange(location: common, length: tail.length - common)))
        measured = nil
        invalidateIntrinsicContentSize()
        if fades, common > 0 || same == old.count {
            cover(NSRange(location: start + common, length: tail.length - common))
        }
    }

    func height(for width: CGFloat) -> CGFloat {
        guard let layoutManager, let textContainer, let storage = textStorage else { return 0 }
        if let measured, measured.width == width, measured.length == storage.length { return measured.height }
        if textContainer.size.width != width {
            uncover()
            textContainer.size = CGSize(width: width, height: .greatestFiniteMagnitude)
        }
        layoutManager.ensureLayout(for: textContainer)
        // The text ends with a line break, and the empty line after it does not count.
        let height = ceil(layoutManager.usedRect(for: textContainer).height - layoutManager.extraLineFragmentRect.height)
        measured = (width, storage.length, height)
        return height
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard let url = link as? URL else { return false }
        open(url)
        return true
    }

    // MARK: New words

    private func cover(_ range: NSRange) {
        guard range.length > 0, window != nil, let layer, let layoutManager, let textContainer, textContainer.size.width > 0
        else { return }
        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let isBox =
            textStorage.map {
                !(($0.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle)?.textBlocks
                    .isEmpty ?? true)
            } ?? false
        var rects: [CGRect] = []
        if isBox {
            // A row of a table or a line of code appears with its background.
            let box = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
            rects = [CGRect(x: 0, y: box.minY - 8, width: textContainer.size.width, height: box.height + 16)]
        } else {
            layoutManager.enumerateEnclosingRects(
                forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: textContainer
            ) { rect, _ in rects.append(rect) }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            for rect in rects {
                let cover = CALayer()
                cover.backgroundColor = NSColor(paper).cgColor
                cover.frame = rect
                cover.opacity = 0
                cover.zPosition = 1
                layer.addSublayer(cover)
                covers.append(cover)
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 1
                fade.toValue = 0
                fade.duration = Self.revealTime
                fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
                cover.add(fade, forKey: "reveal")
            }
        }
        CATransaction.commit()
        Task {
            try? await Task.sleep(for: .seconds(Self.revealTime + 0.1))
            while let first = covers.first, first.animation(forKey: "reveal") == nil {
                first.removeFromSuperlayer()
                covers.removeFirst()
            }
        }
    }

    private var covers: [CALayer] = []

    private func uncover() {
        covers.forEach { $0.removeFromSuperlayer() }
        covers = []
    }

    // MARK: Form

    private static let size: CGFloat = 14

    private func attributed(
        _ block: AnswerDocument.Block, isFirst: Bool, after previous: AnswerDocument.Block?
    ) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 4
        style.paragraphSpacingBefore = isFirst ? 0 : previous?.isRow == true ? 14 : 8
        var size = Self.size
        var weight = NSFont.Weight.regular
        var color = Theme.ink
        var lead = ""
        switch block.kind {
        case .paragraph: codeBox = nil
        case .heading(let level):
            size = [18, 16, 15, 14][level - 1]
            weight = .semibold
            style.paragraphSpacingBefore = isFirst ? 0 : 18
        case .item(let marker, let level):
            let indent = 18 + CGFloat(level) * 16
            style.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
            style.firstLineHeadIndent = CGFloat(level) * 16 + 2
            style.headIndent = indent
            if case .item = previous?.kind { style.paragraphSpacingBefore = 5 }
            lead = marker + "\t"
        case .quote:
            if previous?.kind != .quote { quoteBox = nil }
            let box = quoteBox ?? Self.quoteBox()
            quoteBox = box
            style.textBlocks = [box]
            style.paragraphSpacingBefore = previous?.kind == .quote ? 6 : 0
            color = Theme.quiet
        case .code:
            if previous?.kind != .code { codeBox = nil }
            let box = codeBox ?? Self.codeBox()
            codeBox = box
            style.textBlocks = [box]
            style.paragraphSpacingBefore = 0
            style.lineSpacing = 2
        case .row(let cells, let isHeader, let table): return row(cells, isHeader: isHeader, table: table)
        }
        let text = NSMutableAttributedString()
        if !lead.isEmpty {
            text.append(
                NSAttributedString(
                    string: lead,
                    attributes: [
                        .font: NSFont.systemFont(ofSize: Self.size), .foregroundColor: NSColor(Theme.quiet),
                    ]))
        }
        text.append(styled(block.runs, size: size, weight: weight, color: color))
        text.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: size)]))
        text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
        return text
    }

    private func styled(
        _ runs: [AnswerDocument.Run], size: CGFloat, weight: NSFont.Weight, color: Color
    ) -> NSAttributedString {
        let text = NSMutableAttributedString()
        for run in runs {
            var font =
                run.style.contains(.code)
                ? NSFont.monospacedSystemFont(ofSize: size - 1.5, weight: weight)
                : NSFont.systemFont(ofSize: size, weight: run.style.contains(.bold) ? .semibold : weight)
            if run.style.contains(.italic) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(color)]
            if let link = run.link { attributes[.link] = link }
            text.append(NSAttributedString(string: run.text, attributes: attributes))
        }
        return text
    }

    /// A thin line at the left of the words of someone else.
    private static func quoteBox() -> NSTextBlock {
        let box = NSTextBlock()
        box.setContentWidth(100, type: .percentageValueType)
        box.setWidth(2, type: .absoluteValueType, for: .border, edge: .minX)
        box.setBorderColor(NSColor(Theme.quiet.opacity(0.5)), for: .minX)
        box.setWidth(12, type: .absoluteValueType, for: .padding, edge: .minX)
        box.setWidth(10, type: .absoluteValueType, for: .margin, edge: .minY)
        box.setWidth(4, type: .absoluteValueType, for: .margin, edge: .maxY)
        return box
    }

    private static func codeBox() -> NSTextBlock {
        let box = CodeBox()
        box.setContentWidth(100, type: .percentageValueType)
        for edge in [NSRectEdge.minX, .maxX] { box.setWidth(12, type: .absoluteValueType, for: .padding, edge: edge) }
        box.setWidth(8, type: .absoluteValueType, for: .padding, edge: .minY)
        box.setWidth(12, type: .absoluteValueType, for: .padding, edge: .maxY)
        box.setWidth(8, type: .absoluteValueType, for: .margin, edge: .minY)
        box.setWidth(4, type: .absoluteValueType, for: .margin, edge: .maxY)
        return box
    }

    /// The lines of code share one soft box with round corners.
    private nonisolated final class CodeBox: NSTextBlock {
        override func drawBackground(
            withFrame frame: NSRect, in view: NSView?, characterRange: NSRange, layoutManager: NSLayoutManager
        ) {
            // Text is only drawn on the main thread.
            MainActor.assumeIsolated { NSColor(Theme.field) }.setFill()
            var box = frame
            box.origin.y += 8
            box.size.height -= 12
            NSBezierPath(roundedRect: box, xRadius: 8, yRadius: 8).fill()
        }
    }

    /// Columns share the width evenly from the first row on, so later rows do not move them.
    private func row(_ cells: [[AnswerDocument.Run]], isHeader: Bool, table id: Int) -> NSAttributedString {
        let table =
            tables[id]
            ?? {
                let table = NSTextTable()
                table.numberOfColumns = max(1, cells.count)
                table.layoutAlgorithm = .fixedLayoutAlgorithm
                table.collapsesBorders = true
                table.hidesEmptyCells = false
                table.setContentWidth(100, type: .percentageValueType)
                tables[id] = table
                rowCounts[id] = 0
                return table
            }()
        let index = isHeader ? 0 : (rowCounts[id] ?? 0)
        rowCounts[id] = index + 1
        let text = NSMutableAttributedString()
        for column in 0..<table.numberOfColumns {
            let cell = NSTextTableBlock(table: table, startingRow: index, rowSpan: 1, startingColumn: column, columnSpan: 1)
            cell.setContentWidth(100 / CGFloat(table.numberOfColumns), type: .percentageValueType)
            cell.setWidth(7, type: .absoluteValueType, for: .padding)
            cell.setWidth(0, type: .absoluteValueType, for: .padding, edge: .minX)
            cell.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxY)
            cell.setBorderColor(NSColor(Theme.hairline))
            let style = NSMutableParagraphStyle()
            style.textBlocks = [cell]
            style.lineSpacing = 2
            let part = NSMutableAttributedString(
                attributedString: styled(
                    column < cells.count ? cells[column] : [], size: 13, weight: isHeader ? .semibold : .regular, color: Theme.ink
                ))
            part.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 13)]))
            part.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: part.length))
            text.append(part)
        }
        return text
    }
}

extension AnswerDocument.Block {
    fileprivate var isRow: Bool { if case .row = kind { true } else { false } }
}
