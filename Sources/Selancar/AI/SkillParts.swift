import SelancarAI
import SelancarCore
import SwiftUI

/// The words of a skill, or an old and a new text beside each other. What changed is marked with a sign and not with
/// color alone.
struct SkillCompare: View {
    let old: SkillWords?
    let new: SkillWords
    /// In a chat there is less room, so a long text scrolls inside.
    var maxHeight: CGFloat = 260
    var label: String?
    @State private var height: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let old {
                if old.title != new.title { line("Name", old.title, new.title) }
                if old.about != new.about { line("What it is for", old.about, new.about) }
                if old.sites != new.sites { line("Sites", Self.sites(old.sites), Self.sites(new.sites)) }
            }
            ScrollView {
                Group {
                    if let old, old.text != new.text {
                        ViewThatFits(in: .horizontal) {
                            sides(TextCompare.rows(old.text, new.text)).frame(minWidth: 520, idealWidth: 520, maxWidth: .infinity)
                            unified(TextCompare.rows(old.text, new.text))
                        }
                    } else {
                        text(new.text)
                    }
                }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    height = $0
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(maxHeight, max(height, 36)))
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.field))
            .accessibilityLabel(label ?? (old == nil ? "The text of the skill" : "Old and new text"))
            if !new.files.isEmpty {
                let names = new.files.joined(separator: ", ")
                Text(new.files.count == 1 ? "With 1 more text: \(names)" : "With \(new.files.count) more texts: \(names)")
                    .font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(3)
            }
        }
    }

    static func sites(_ sites: [String]) -> String { sites.isEmpty ? "Every site" : sites.joined(separator: ", ") }

    private func text(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(Theme.ink).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func line(_ name: String, _ old: String, _ new: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.system(size: 12)).foregroundStyle(Theme.quiet)
            Text("\(Text(old).strikethrough().foregroundStyle(Theme.quiet))  \(Text(new).foregroundStyle(Theme.ink))")
                .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("\(name) was \(old), now \(new)")
        }
    }

    private func sides(_ rows: [TextCompare.Row]) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 3) {
            GridRow {
                Text("Before")
                Text("After")
            }
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.quiet)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    cell(row.old, row.isSame ? nil : .old)
                    cell(row.new, row.isSame ? nil : .new)
                }
            }
        }
    }

    private func unified(_ rows: [TextCompare.Row]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                if row.isSame {
                    cell(row.new, nil)
                } else {
                    if row.old != nil { cell(row.old, .old) }
                    if row.new != nil { cell(row.new, .new) }
                }
            }
        }
    }

    private enum Side { case old, new }

    @ViewBuilder private func cell(_ text: String?, _ side: Side?) -> some View {
        if let text {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(side == .old ? "−" : side == .new ? "+" : " ").font(.system(size: 12, weight: .semibold).monospaced())
                    .foregroundStyle(side == .new ? Theme.accent : Theme.quiet).frame(width: 9)
                    .accessibilityLabel(side == .old ? "Removed" : side == .new ? "Added" : "")
                    .accessibilityHidden(side == nil)
                Text(text.isEmpty ? " " : text).font(.system(size: 13))
                    .foregroundStyle(side == .old ? Theme.quiet : Theme.ink).strikethrough(side == .old && !text.isEmpty)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4).padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 4).fill(side == .new ? Theme.accent.opacity(0.12) : .clear))
            .frame(maxWidth: .infinity, alignment: .topLeading)
        } else {
            Color.clear.frame(maxWidth: .infinity).frame(height: 1)
        }
    }
}

/// What a skill can and cannot do, before it is added. The same words for all, because it is the same for all.
struct SkillPowers: View {
    var body: some View {
        Text("AI reads it when it is used, and works with what this chat may do. It runs no program and gets no permission.")
            .font(.system(size: 12)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
    }
}

/// Things from elsewhere say so until somebody at Selancar has read them.
struct NotReviewed: View {
    var body: some View {
        Text("Not reviewed").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.warning)
            .padding(.horizontal, 7).frame(height: 20)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.warning.opacity(0.13)))
            .help("Nobody at Selancar has read this one")
    }
}

/// A row in a list at the side, as on the pages of routines and skills.
struct ListRow: View {
    let symbol: String
    let title: String
    let detail: String
    var isPale = false
    let isChosen: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.quiet).frame(width: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(detail).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .opacity(isPale ? 0.6 : 1)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isChosen ? Theme.field : isHovering ? Theme.hover : .clear)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(title)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
