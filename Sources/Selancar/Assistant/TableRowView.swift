import AppKit
import SelancarCore
import SwiftUI

/// What AI collected. A value with a source opens the page it came from.
struct ResultTableView: View {
    let table: ResultTable
    let open: (URL) -> Void
    let copy: () -> Bool
    let save: () -> Void
    @State private var showsAll = false
    private static let shortest = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !table.title.isEmpty {
                Text(table.title).words(14, .semibold).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            }
            ScrollView(.horizontal) {
                Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 0) {
                    GridRow {
                        ForEach(Array(table.columns.enumerated()), id: \.offset) { _, name in
                            Text(name).words(12, .semibold).foregroundStyle(Theme.quiet)
                                .frame(maxWidth: 220, alignment: .leading)
                        }
                    }
                    .padding(.vertical, 7)
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        Rectangle().fill(Theme.hairline).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { index, cell in
                                self.cell(cell, index < table.columns.count ? table.columns[index] : "")
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }
                .padding(.horizontal, 12)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .background(Rounded(12).fill(Theme.field))
            HStack(spacing: 8) {
                if table.rows.count > Self.shortest {
                    ChoiceButton(title: showsAll ? say("Show Fewer") : say("Show All \(table.rows.count)"), isMain: false) {
                        showsAll.toggle()
                    }
                }
                Copying(copy: copy) { isCopied, press in
                    ChoiceButton(title: say("Copy"), isMain: false, isCopied: isCopied, action: press)
                }
                ChoiceButton(title: say("Save as CSV"), isMain: false, action: save)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(table.title.isEmpty ? say("Table") : say("Table: \(table.title)"))
    }

    private var rows: ArraySlice<[ResultTable.Cell]> { table.rows.prefix(showsAll ? .max : Self.shortest) }

    @ViewBuilder private func cell(_ cell: ResultTable.Cell, _ column: String) -> some View {
        let text = Text(cell.text.isEmpty ? "–" : cell.text).words(13)
        Group {
            if let source = cell.source {
                Button {
                    open(source)
                } label: {
                    text.underline(pattern: .dot).multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain).help(say("From \(source.siteName)")).accessibilityHint(say("Opens \(source.siteName)"))
            } else {
                text.textSelection(.enabled).help(cell.text.isEmpty ? "" : say("AI did not say where this is from"))
            }
        }
        .foregroundStyle(Theme.ink).frame(maxWidth: 220, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        .accessibilityLabel("\(column): \(cell.text)")
    }
}

extension ResultTable {
    /// For the clipboard: spreadsheets and texts both understand it.
    var tabbed: String {
        let plain: (String) -> String = { $0.replacing(/[\t\r\n]+/, with: " ") }
        return ([columns.map(plain)] + rows.map { $0.map { plain($0.text) } }).map { $0.joined(separator: "\t") }
            .joined(separator: "\n")
    }
}
