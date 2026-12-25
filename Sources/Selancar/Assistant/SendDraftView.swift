import SelancarCore
import SwiftUI

/// What a page is about to send, the way it will look: who, to whom, about what, the whole text, and what is attached.
/// Or what it would buy: from whom, for how much, and whether it is paid again. What the page hides and what could not be read is said as plainly as the rest.
struct SendDraftView: View {
    let draft: SendDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // First, because it is what a page likes to say in small letters.
            ForEach(Array(draft.repeats.enumerated()), id: \.offset) { _, part in
                VStack(alignment: .leading, spacing: 2) {
                    line("arrow.triangle.2.circlepath", say("This payment may come again"), Theme.accent)
                    value(part)
                }
            }
            if !draft.rows.isEmpty {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 5) {
                    ForEach(draft.rows) { row in
                        GridRow {
                            Text(row.name).words(12).foregroundStyle(Theme.quiet).lineLimit(draft.act == .buy ? 3 : 1)
                                .truncationMode(.tail)
                                .frame(maxWidth: draft.act == .buy ? 170 : 110, alignment: .leading).gridColumnAlignment(.leading)
                            VStack(alignment: .leading, spacing: 3) {
                                ForEach(Array(row.values.enumerated()), id: \.offset) { _, part in value(part) }
                            }
                        }
                    }
                }
            }
            if !draft.texts.isEmpty {
                FadingScroll(upTo: 240) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(draft.texts.enumerated()), id: \.offset) { _, part in value(part) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                }
                .background(Rounded(8).fill(Theme.field))
            }
            ForEach(Array(draft.totals.enumerated()), id: \.offset) { _, part in
                HStack(alignment: .firstTextBaseline) {
                    Text(part.label.isEmpty ? say("Total") : part.label).words(13).foregroundStyle(Theme.quiet).lineLimit(2)
                    Spacer(minLength: 12)
                    Text(part.text).words(17, .semibold).foregroundStyle(Theme.ink).monospacedDigit().textSelection(.enabled)
                }
            }
            ForEach(Array(draft.attachments.enumerated()), id: \.offset) { _, part in
                line("paperclip", part.text, Theme.ink).truncationMode(.middle)
            }
            ForEach(Array(draft.gaps.enumerated()), id: \.offset) { _, gap in line("exclamationmark.circle", gap, Theme.quiet) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(draft.spoken)
    }

    private func value(_ part: SendDraft.Part) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if part.isHidden { line("eye.slash", say("Not shown on the page"), Theme.accent) }
            Text(part.text).words(13).foregroundStyle(Theme.ink).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func line(_ symbol: String, _ words: String, _ color: some ShapeStyle) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Sign(symbol).font(.system(size: 11, weight: .medium)).frame(width: 14)
            Text(words).words(12).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(color)
    }
}
