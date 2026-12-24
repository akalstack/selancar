import AppKit
import SelancarCore
import SwiftUI

/// A chart in an answer, with all its numbers one click away.
final class ChartBox: AnswerBox {
    /// Opens where the numbers are from.
    var follow: (URL) -> Void = { _ in }
    /// The person wants to see the table or the chart. The chat remembers it.
    var keep: () -> Void = {}
    private var code = AnswerDocument.Code(id: 0, language: "chart")
    private(set) var chart: NumberChart?
    private let motion: MotionSettings
    private let look: ProfileLook?
    private let host: HostView<AnyView>
    private var heights: [CGFloat: CGFloat] = [:]
    private(set) var showsTable: Bool
    private var isNew = true
    private static let waiting: CGFloat = 40

    init(motion: MotionSettings, look: ProfileLook?, showsTable: Bool) {
        (self.motion, self.look, self.showsTable) = (motion, look, showsTable)
        host = HostView(
            rootView: AnyView(DrawingLine(words: "Drawing a chart", symbol: "chart.xyaxis.line").environment(motion).themed(look))
        )
        super.init(frame: .zero)
        wantsLayer = true
        addSubview(host)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Drawing a chart")
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var words: String { chart.map(\.tabbed) ?? code.lines.joined(separator: "\n") }
    override func takes(_ code: AnswerDocument.Code) -> Bool { Drawing.of(code) == .chart }

    override func show(_ code: AnswerDocument.Code) {
        let isSame = code == self.code
        self.code = code
        guard !isSame, code.isClosed, case .success(let chart) = DiagramShelf.shared.chart(code) else { return }
        self.chart = chart
        isNew = true
        setAccessibilityLabel(chart.summary)
        update()
    }

    private func update() {
        heights = [:]
        host.rootView = view
        needsLayout = true
    }

    private var view: AnyView {
        guard let chart else { return host.rootView }
        return AnyView(
            ChartFigure(
                chart: chart, showsTable: showsTable, toggle: { [weak self] in self?.toggleTable() },
                follow: { [weak self] in self?.follow($0) }
            ).stageEnvironment(motion, look))
    }

    func toggleTable() {
        showsTable.toggle()
        keep()
        update()
        isNew = true
        resized()
    }

    override func height(for width: CGFloat) -> CGFloat {
        guard chart != nil else { return Self.waiting }
        if let known = heights[width] { return known }
        let size = NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
        if heights.count > 24 { heights = [:] }
        heights[width] = ceil(size.height)
        return ceil(size.height)
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        host.frame = bounds
    }

    override func takeNew() -> [(line: Int, rect: CGRect)] {
        guard isNew else { return [] }
        isNew = false
        return [(chart == nil ? 0 : 1, bounds)]
    }
}

private struct ChartFigure: View {
    let chart: NumberChart
    let showsTable: Bool
    let toggle: () -> Void
    let follow: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !chart.title.isEmpty || !chart.unit.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    if !chart.title.isEmpty {
                        Text(chart.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                            .accessibilityAddTraits(.isHeader)
                    }
                    if !chart.unit.isEmpty, chart.kind != .parts {
                        Text("In \(chart.unit)").font(.system(size: 12)).foregroundStyle(Theme.quiet)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if showsTable { ChartTable(chart: chart) } else { ChartView(chart: chart) }
            HStack(spacing: 12) {
                Button(action: toggle) {
                    Label(showsTable ? "Show as chart" : "Show as table", systemImage: showsTable ? "chart.bar" : "tablecells")
                        .font(.system(size: 12)).foregroundStyle(Theme.quiet).frame(height: 24).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.97))
                if let source = chart.source {
                    Button {
                        follow(source)
                    } label: {
                        Text("From \(source.siteName)").font(.system(size: 12)).foregroundStyle(Theme.accent).lineLimit(1)
                            .frame(height: 24).contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle(scale: 0.97)).help(source.absoluteString)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.vertical, 6).frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ChartTable: View {
    let chart: NumberChart

    var body: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 0) {
                GridRow {
                    Text(chart.about)
                    ForEach(chart.series.indices, id: \.self) { index in
                        Text(chart.series[index].name.isEmpty ? "Value" : chart.series[index].name).gridColumnAlignment(.trailing)
                    }
                }
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.quiet).padding(.vertical, 6)
                ForEach(chart.labels.indices, id: \.self) { row in
                    Rectangle().fill(Theme.hairline).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        Text(chart.labels[row])
                        ForEach(chart.series.indices, id: \.self) { index in
                            Text(chart.series[index].values[row].map { chart.written($0) } ?? "–").monospacedDigit()
                        }
                    }
                    .font(.system(size: 13)).foregroundStyle(Theme.ink).padding(.vertical, 5)
                }
            }
            .textSelection(.enabled).padding(.horizontal, 12)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.field))
    }
}
