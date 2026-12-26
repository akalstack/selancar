import Charts
import SelancarCore
import SwiftUI

/// The one chart of Selancar, in answers and later in cards. Its colors are in an order in which neighbors can be told
/// apart by everybody, and names or numbers always say the same as a color.
struct ChartView: View {
    let chart: NumberChart
    var height: CGFloat = 200
    /// Under the pointer, or chosen with the arrow keys.
    @State private var chosen: Int?
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if chart.kind == .parts { parts } else { plot }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(chart.summary)
    }

    // MARK: Lines, bars and points

    private var places: [Double]? { chart.kind == .bar ? nil : chart.places }

    private struct Mark: Identifiable {
        var id: Int, row: Int, series: Int, value: Double
    }

    private var marks: [Mark] {
        chart.series.enumerated().flatMap { index, series in
            series.values.enumerated().compactMap { row, value in
                value.map { Mark(id: index * NumberChart.mostRows + row, row: row, series: index, value: $0) }
            }
        }
    }

    /// Long names of bars have room beside them, and none below.
    private var liesDown: Bool {
        chart.kind == .bar && chart.series.count == 1 && chart.labels.count <= 14
            && (chart.labels.map(\.count).max() ?? 0) * chart.labels.count > 44
    }

    private var plotHeight: CGFloat { liesDown ? max(80, CGFloat(chart.labels.count) * 28 + 24) : height }

    private var plot: some View {
        VStack(alignment: .leading, spacing: 8) {
            if chart.series.count > 1 { legend }
            if liesDown { lying } else { standing }
        }
    }

    private var legend: some View {
        // Names go on in the next line where there is no room.
        FlowRow(spacing: 14) {
            ForEach(chart.series.indices, id: \.self) { index in
                HStack(spacing: 6) {
                    ChartSign(series: index, kind: chart.kind).frame(width: 14, height: 10)
                    Text(chart.series[index].name).words(12).foregroundStyle(Theme.quiet).lineLimit(1)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private var standing: some View {
        // Worked out once. Asked again for every mark, 400 rows held up the chat for a second.
        let marks = marks, first = marks.first?.id, places = places, ticks = ticks
        func x(_ row: Int) -> PlottableValue<Double> { .value(chart.about, places?[row] ?? Double(row)) }
        return Chart(marks) { mark in
            let name = chart.series[mark.series].name
            let color = Theme.chart(mark.series)
            switch chart.kind {
            case .line:
                LineMark(x: x(mark.row), y: .value(say("Value"), mark.value), series: .value(say("Name"), mark.series))
                    .foregroundStyle(color).lineStyle(Self.line(mark.series)).interpolationMethod(.linear)
                    .accessibilityLabel(label(mark.row, name)).accessibilityValue(chart.written(mark.value))
                if mark.row == chosen || chart.labels.count == 1 {
                    PointMark(x: x(mark.row), y: .value(say("Value"), mark.value)).foregroundStyle(color).symbolSize(60)
                        .accessibilityHidden(true)
                }
            case .points:
                PointMark(x: x(mark.row), y: .value(say("Value"), mark.value)).foregroundStyle(color.opacity(0.85))
                    .symbol(Self.symbol(mark.series)).symbolSize(mark.row == chosen ? 110 : 60)
                    .accessibilityLabel(label(mark.row, name)).accessibilityValue(chart.written(mark.value))
            case .bar, .parts:
                BarMark(x: .value(chart.about, "\(mark.row)"), y: .value(say("Value"), mark.value), width: .automatic)
                    .position(by: .value(say("Name"), mark.series)).cornerRadius(4)
                    .foregroundStyle(color.opacity(chosen == nil || chosen == mark.row ? 1 : 0.55))
                    .accessibilityLabel(label(mark.row, name)).accessibilityValue(chart.written(mark.value))
            }
            if mark.id == first, let chosen, chart.kind == .line {
                RuleMark(x: x(chosen)).foregroundStyle(Theme.quiet.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1))
                    .accessibilityHidden(true)
            }
        }
        .chartLegend(.hidden)
        .modifier(WayAcross(places: places))
        .chartYScale(domain: .automatic(includesZero: chart.kind == .bar))
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Theme.hairline)
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(Self.short(number)).words(11).monospacedDigit().foregroundStyle(Theme.quiet)
                    }
                }
            }
        }
        .chartXAxis {
            if let places {
                AxisMarks(values: ticks.map { places[$0] }) { value in
                    AxisValueLabel(anchor: .top) { xLabel(ticks.indices.contains(value.index) ? ticks[value.index] : nil) }
                }
            } else {
                AxisMarks(values: ticks.map { "\($0)" }) { value in
                    AxisValueLabel { xLabel(ticks.indices.contains(value.index) ? ticks[value.index] : nil) }
                }
            }
        }
        .frame(height: plotHeight)
        .modifier(Choosing(chart: chart, places: places, chosen: $chosen, isFocused: $isFocused))
        .overlay(alignment: .topTrailing) { said }
    }

    private var lying: some View {
        Chart(marks) { mark in
            BarMark(x: .value(say("Value"), mark.value), y: .value(chart.about, "\(mark.row)"), height: .fixed(14)).cornerRadius(
                4
            )
            .foregroundStyle(Theme.chart(0))
            .annotation(position: mark.value < 0 ? .leading : .trailing, spacing: 6) {
                Text(chart.written(mark.value)).words(11).monospacedDigit().foregroundStyle(Theme.quiet)
            }
            .accessibilityLabel(label(mark.row, "")).accessibilityValue(chart.written(mark.value))
        }
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(preset: .extended, position: .leading) { value in
                AxisValueLabel {
                    Text(chart.labels.indices.contains(value.index) ? chart.labels[value.index] : "").words(12)
                        .foregroundStyle(Theme.ink).lineLimit(1).frame(maxWidth: 150, alignment: .leading)
                }
            }
        }
        // Room for the number behind the longest bar.
        .chartXScale(range: .plotDimension(endPadding: 56))
        .frame(height: plotHeight)
    }

    private func label(_ row: Int, _ name: String) -> String {
        [chart.labels[row], name].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// At most as many labels as there is room for, evenly.
    private var ticks: [Int] {
        let longest = CGFloat(chart.labels.map(\.count).max() ?? 1)
        let most = max(2, min(8, Int(46 / max(longest, 4))))
        let count = chart.labels.count
        guard count > most else { return Array(0..<count) }
        let step = Int((Double(count) / Double(most)).rounded(.up))
        return Array(stride(from: 0, to: count, by: step))
    }

    private func xLabel(_ row: Int?) -> some View {
        Text(row.map { chart.labels[$0] } ?? "").words(11).foregroundStyle(Theme.quiet).lineLimit(1)
    }

    /// The numbers at the place that was pointed at. They have their own corner, so nothing jumps after the pointer.
    @ViewBuilder private var said: some View {
        if let chosen, chart.labels.indices.contains(chosen) {
            VStack(alignment: .leading, spacing: 3) {
                Text(chart.labels[chosen]).words(11, .semibold).foregroundStyle(Theme.ink)
                ForEach(chart.series.indices, id: \.self) { index in
                    if let value = chart.series[index].values[chosen] {
                        HStack(spacing: 6) {
                            ChartSign(series: index, kind: chart.kind).frame(width: 12, height: 9)
                            if !chart.series[index].name.isEmpty {
                                Text(chart.series[index].name).foregroundStyle(Theme.quiet).lineLimit(1)
                            }
                            Text(chart.written(value)).monospacedDigit().foregroundStyle(Theme.ink)
                        }
                        .words(11)
                    }
                }
            }
            .padding(.horizontal, 9).padding(.vertical, 7)
            .background(FloatingPanel(shape: Rounded(9)))
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    private static func short(_ value: Double) -> String {
        abs(value) < 10_000
            ? NumberChart.written(value) : value.formatted(.number.notation(.compactName).locale(Language.current.locale))
    }

    /// Lines also differ in how they are drawn.
    static func line(_ series: Int) -> StrokeStyle {
        let dashes: [[CGFloat]] = [[], [7, 4], [2, 4], [10, 4, 2, 4], [4, 2], [1, 3]]
        return StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: dashes[series % dashes.count])
    }

    static func symbol(_ series: Int) -> BasicChartSymbolShape {
        [.circle, .square, .triangle, .diamond, .pentagon, .cross][series % 6]
    }

    // MARK: Parts of a whole

    private var parts: some View {
        HStack(alignment: .center, spacing: 22) {
            Chart(chart.labels.indices, id: \.self) { index in
                SectorMark(
                    angle: .value(say("Value"), chart.series[0].values[index] ?? 0), innerRadius: .ratio(0.62), angularInset: 1
                )
                .cornerRadius(3).foregroundStyle(Theme.chart(index).opacity(chosen == nil || chosen == index ? 1 : 0.45))
                .accessibilityLabel(chart.labels[index]).accessibilityValue(partWords(index))
            }
            .chartLegend(.hidden).frame(width: 140, height: 140)
            VStack(alignment: .leading, spacing: 7) {
                ForEach(chart.labels.indices, id: \.self) { index in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Rounded(3).fill(Theme.chart(index)).frame(width: 10, height: 10)
                        Text(chart.labels[index]).foregroundStyle(Theme.ink).lineLimit(2)
                        Spacer(minLength: 6)
                        Text(partWords(index)).monospacedDigit().foregroundStyle(Theme.quiet).fixedSize()
                    }
                    .words(12).contentShape(Rectangle())
                    .onHover { isOver in chosen = isOver ? index : chosen == index ? nil : chosen }
                }
            }
            .frame(maxWidth: 260).accessibilityHidden(true)
            Spacer(minLength: 0)
        }
    }

    private func partWords(_ index: Int) -> String {
        let share =
            (chart.share(index) * 100).formatted(.number.precision(.fractionLength(0...1)).locale(Language.current.locale)) + "%"
        guard chart.unit != "%", let value = chart.series[0].values[index] else { return share }
        return chart.unit.isEmpty ? share : "\(share), \(chart.written(value))"
    }
}

/// Numbers and days stand where they are. A line has a little room at both ends.
private struct WayAcross: ViewModifier {
    let places: [Double]?

    func body(content: Content) -> some View {
        if let low = places?.min(), let high = places?.max(), low < high {
            content.chartXScale(domain: low...high, range: .plotDimension(padding: 14))
        } else {
            content.chartXScale(range: .plotDimension(padding: 14))
        }
    }
}

/// The nearest label to the pointer, or the next one with the arrow keys.
private struct Choosing: ViewModifier {
    let chart: NumberChart
    let places: [Double]?
    @Binding var chosen: Int?
    var isFocused: FocusState<Bool>.Binding

    func body(content: Content) -> some View {
        content
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onContinuousHover { phase in
                            guard case .active(let point) = phase, let frame = proxy.plotFrame.map({ geometry[$0] }) else {
                                return chosen = nil
                            }
                            let next = nearest(point.x - frame.minX, proxy)
                            if chosen != next { chosen = next }
                        }
                }
            }
            .focusable().focused(isFocused)
            .onMoveCommand { direction in
                let last = chart.labels.count - 1
                switch direction {
                case .left: chosen = max(0, (chosen ?? last + 1) - 1)
                case .right: chosen = min(last, (chosen ?? -1) + 1)
                default: break
                }
            }
            .onChange(of: isFocused.wrappedValue) { if !isFocused.wrappedValue { chosen = nil } }
    }

    private func nearest(_ x: CGFloat, _ proxy: ChartProxy) -> Int? {
        chart.labels.indices.min { a, b in distance(a, x, proxy) < distance(b, x, proxy) }
    }

    private func distance(_ row: Int, _ x: CGFloat, _ proxy: ChartProxy) -> CGFloat {
        let place = chart.kind == .bar ? proxy.position(forX: "\(row)") : proxy.position(forX: places?[row] ?? Double(row))
        return place.map { abs($0 - x) } ?? .infinity
    }
}

/// The color and the form of a series, beside its name.
private struct ChartSign: View {
    let series: Int
    let kind: NumberChart.Kind

    var body: some View {
        switch kind {
        case .line:
            Path { path in
                path.move(to: CGPoint(x: 0, y: 5))
                path.addLine(to: CGPoint(x: 14, y: 5))
            }
            .stroke(Theme.chart(series), style: ChartView.line(series))
        case .points: ChartView.symbol(series).fill(Theme.chart(series)).frame(width: 9, height: 9)
        case .bar, .parts: Rounded(3).fill(Theme.chart(series)).frame(width: 10, height: 10)
        }
    }
}

/// Things beside each other, and below each other where there is no room.
struct FlowRow: Layout {
    var spacing: CGFloat = 8
    var line: CGFloat = 5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        places(subviews, in: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, place) in zip(subviews, places(subviews, in: bounds.width).points) {
            view.place(
                at: CGPoint(x: bounds.minX + place.x, y: bounds.minY + place.y),
                proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }

    private func places(_ subviews: Subviews, in width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, high: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width { (x, y, high) = (0, y + high + line, 0) }
            points.append(CGPoint(x: x, y: y))
            widest = max(widest, x + size.width)
            x += size.width + spacing
            high = max(high, size.height)
        }
        return (points, CGSize(width: widest, height: y + high))
    }
}
