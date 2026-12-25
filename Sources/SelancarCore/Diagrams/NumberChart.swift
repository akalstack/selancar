import Foundation

/// Numbers that AI read or worked out, as lines, bars, parts of a whole or points. One chart has one scale.
public struct NumberChart: Equatable, Sendable {
    public enum Kind: String, Sendable { case line, bar, parts, points }

    public struct Series: Equatable, Sendable {
        public var name: String
        /// One for each label. Nil where there is no number.
        public var values: [Double?]
    }

    public var kind: Kind
    public var title = ""
    public var unit = ""
    public var source: URL?
    /// What the labels are, such as "Month".
    public var about = ""
    public var labels: [String] = []
    public var series: [Series] = []

    public static let mostSeries = 6, mostRows = 400
    /// What is left of a whole when its small parts are put together.
    public static let rest = say("Other")

    public init(kind: Kind) { self.kind = kind }

    /// From numbers that are there already. Nil when no chart can be made of them.
    public init?(kind: Kind, title: String, unit: String, labels: [String], series: [(name: String, values: [Double?])]) {
        self.kind = kind
        (self.title, self.unit, self.labels) = (title, unit, labels)
        self.series = series.map { Series(name: $0.name, values: $0.values) }
        guard (try? check()) != nil else { return nil }
    }

    /// - Parameter language: What stood behind the fence: "chart", or "mermaid" for the two charts Mermaid has.
    public init(reading text: String, language: String) throws(Diagram.Problem) {
        guard text.utf8.count <= Diagram.mostText else { throw Diagram.Problem(say("The chart is too long.")) }
        self = language == "mermaid" ? try Self.mermaid(text) : try Self.plain(text)
        try check()
    }

    /// Whether Mermaid's text is about numbers.
    public static func isChart(_ mermaid: String) -> Bool {
        let first = mermaid.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty && !$0.hasPrefix("%%") && !$0.hasPrefix("---") }
        return first.map { $0.hasPrefix("pie") || $0.hasPrefix("xychart") } ?? false
    }

    private mutating func check() throws(Diagram.Problem) {
        series.removeAll { $0.values.allSatisfy { $0 == nil } }
        guard !labels.isEmpty, !series.isEmpty else { throw Diagram.Problem(say("The chart has no numbers.")) }
        guard series.count <= Self.mostSeries else {
            throw Diagram.Problem(say("The chart has more than \(Self.mostSeries) columns of numbers."))
        }
        guard labels.count <= Self.mostRows else { throw Diagram.Problem(say("The chart has more than \(Self.mostRows) rows.")) }
        if kind == .points, places == nil { throw Diagram.Problem(say("The first column of points has to be numbers.")) }
        guard kind == .parts else { return }
        let values = series[0].values.map { $0 ?? 0 }
        guard values.allSatisfy({ $0 >= 0 }), values.contains(where: { $0 > 0 }) else {
            throw Diagram.Problem(say("Parts of a whole cannot be less than nothing."))
        }
        // The largest first, and more than six in a circle nobody can tell apart.
        let sorted = zip(labels, values).enumerated().sorted { ($1.element.1, $0.offset) < ($0.element.1, $1.offset) }.map(
            \.element)
        var parts = Array(sorted.prefix(sorted.count > Self.mostSeries ? Self.mostSeries - 1 : Self.mostSeries))
        let left = sorted.dropFirst(parts.count).map(\.1).reduce(0, +)
        if left > 0 { parts.append((Self.rest, left)) }
        labels = parts.map(\.0)
        series = [Series(name: series[0].name, values: parts.map(\.1))]
    }

    // MARK: Our own text

    private static func plain(_ text: String) throws(Diagram.Problem) -> NumberChart {
        var chart = NumberChart(kind: .bar), rows: [[String]] = []
        for (index, raw) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line == "---" { continue }
            if rows.isEmpty, let colon = line.firstIndex(of: ":") {
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                var isKnown = true
                switch line[..<colon].lowercased() {
                case "type", "kind":
                    guard let kind = kind(value) else {
                        throw Diagram.Problem(say("Line \(index + 1): the type is line, bar, parts or points."))
                    }
                    chart.kind = kind
                case "title": chart.title = DiagramReader.label(value)
                case "unit": chart.unit = String(DiagramReader.label(value).prefix(20))
                case "source": chart.source = URL(string: value).flatMap { ["http", "https"].contains($0.scheme) ? $0 : nil }
                default: isKnown = false
                }
                if isKnown { continue }
            }
            // Some write a table with bars.
            if line.allSatisfy({ "|-: ".contains($0) }) { continue }
            rows.append(cells(line))
        }
        guard let head = rows.first, head.count > 1 else { throw Diagram.Problem(say("The chart has no numbers.")) }
        chart.about = head[0]
        let columns = head.dropFirst().prefix(mostSeries + 1)
        // Without names in the first row it is numbers already.
        let hasNames = !columns.allSatisfy { number($0) != nil }
        let body = hasNames ? Array(rows.dropFirst()) : rows
        if !hasNames { chart.about = "" }
        chart.labels = body.map { $0[0] }
        for (index, name) in columns.enumerated() {
            var values: [Double?] = []
            for row in body {
                let cell = row.count > index + 1 ? row[index + 1] : ""
                guard cell.isEmpty || cell == "-" || cell == "–" || number(cell) != nil else {
                    throw Diagram.Problem(say("\"\(cell.prefix(30))\" is not a number."))
                }
                values.append(number(cell))
            }
            chart.series.append(Series(name: hasNames ? name : "", values: values))
        }
        return chart
    }

    private static func kind(_ word: String) -> Kind? {
        switch word.lowercased() {
        case "line", "lines", "area": .line
        case "bar", "bars", "column", "columns": .bar
        case "parts", "part", "pie", "donut", "doughnut": .parts
        case "points", "point", "scatter": .points
        default: nil
        }
    }

    private static func cells(_ line: String) -> [String] {
        let mark: Character = line.contains("|") ? "|" : line.contains("\t") ? "\t" : line.contains(";") ? ";" : ","
        var cells = [""], isQuoted = false
        for sign in line {
            if sign == "\"" {
                isQuoted.toggle()
            } else if sign == mark, !isQuoted {
                cells.append("")
            } else {
                cells[cells.count - 1].append(sign)
            }
        }
        if mark == "|" {
            if cells.first?.allSatisfy(\.isWhitespace) == true { cells.removeFirst() }
            if cells.last?.allSatisfy(\.isWhitespace) == true { cells.removeLast() }
        }
        return cells.map { DiagramReader.label($0) }
    }

    /// A number as people write it, also with a unit or a percent sign.
    static func number(_ text: String) -> Double? {
        var plain = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "−", with: "-")
        while let last = plain.last, !last.isNumber { plain.removeLast() }
        while let first = plain.first, !first.isNumber, first != "-", first != "." { plain.removeFirst() }
        plain = plain.replacingOccurrences(of: "_", with: "").replacingOccurrences(of: " ", with: "")
        // 1,200 and 1,200,000 are thousands.
        let groups: [String] = plain.components(separatedBy: ",")
        if groups.count > 1, groups.dropFirst().allSatisfy({ group in group.prefix { $0 != "." }.count == 3 }) {
            plain = plain.replacingOccurrences(of: ",", with: "")
        }
        guard !plain.isEmpty, let value = Double(plain), value.isFinite, abs(value) < 1e15 else { return nil }
        return value
    }

    // MARK: Mermaid

    private static func mermaid(_ text: String) throws(Diagram.Problem) -> NumberChart {
        var lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "; \t\r")) }
            .filter { !$0.isEmpty && !$0.hasPrefix("%%") }
        guard let first = lines.first else { throw Diagram.Problem(say("The chart is empty.")) }
        if first.hasPrefix("pie") {
            var chart = NumberChart(kind: .parts), values: [Double?] = []
            let rest = first.dropFirst(3).replacingOccurrences(of: "showData", with: "").trimmingCharacters(in: .whitespaces)
            lines[0] = rest
            for line in lines where !line.isEmpty {
                if line.hasPrefix("title") {
                    chart.title = DiagramReader.label(line.dropFirst(5))
                    continue
                }
                guard let colon = line.lastIndex(of: ":"), let value = number(String(line[line.index(after: colon)...])) else {
                    throw Diagram.Problem(say("This line could not be read: \(line.prefix(80))"))
                }
                chart.labels.append(DiagramReader.label(line[..<colon]))
                values.append(value)
            }
            chart.series = [Series(name: "", values: values)]
            return chart
        }
        guard first.hasPrefix("xychart") else { throw Diagram.Problem(say("This is not a chart.")) }
        var chart = NumberChart(kind: .bar), hasBars = false, range: (Double, Double)?
        for line in lines.dropFirst() {
            let word = line.prefix { !$0.isWhitespace && $0 != "[" }, rest = line.dropFirst(word.count)
            let list = rest.firstIndex(of: "[").flatMap { start in
                rest.lastIndex(of: "]").flatMap { start < $0 ? rest[rest.index(after: start)..<$0] : nil }
            }
            let name = DiagramReader.label(rest.prefix { $0 != "[" })
            switch word {
            case "title": chart.title = DiagramReader.label(rest)
            case "x-axis":
                if let list {
                    chart.labels = cells(String(list))
                    chart.about = name
                } else if let arrow = rest.range(of: "-->") {
                    let before = rest[..<arrow.lowerBound].split(separator: " ")
                    if let low = before.last.flatMap({ number(String($0)) }), let high = number(String(rest[arrow.upperBound...]))
                    {
                        range = (low, high)
                    }
                    chart.about = DiagramReader.label(before.dropLast().joined(separator: " "))
                }
            case "y-axis":
                let words = rest.range(of: "-->").map {
                    rest[..<$0.lowerBound].split(separator: " ").dropLast().joined(separator: " ")
                }
                chart.unit = String(DiagramReader.label(words ?? String(rest)).prefix(20))
            case "bar", "line":
                guard let list else { throw Diagram.Problem(say("This line could not be read: \(line.prefix(80))")) }
                let values = cells(String(list)).map(number)
                if word == "bar" { hasBars = true }
                // Many draw the same numbers as bars and as a line.
                if !chart.series.contains(where: { $0.values == values }) {
                    chart.series.append(Series(name: name, values: values))
                }
            default: throw Diagram.Problem(say("This line could not be read: \(line.prefix(80))"))
            }
        }
        chart.kind = hasBars ? .bar : .line
        let count = chart.series.map(\.values.count).max() ?? 0
        if chart.labels.isEmpty, count > 0 {
            chart.labels = (0..<min(count, mostRows + 1)).map { index in
                guard let range, count > 1 else { return "\(index + 1)" }
                return written(range.0 + (range.1 - range.0) * Double(index) / Double(count - 1))
            }
        }
        for index in chart.series.indices {
            let values = chart.series[index].values
            chart.series[index].values = Array(
                (values + Array(repeating: nil, count: max(0, chart.labels.count - values.count))).prefix(chart.labels.count))
        }
        return chart
    }

    // MARK: For drawing

    /// Where the labels stand along the way when they are numbers or days, so an uneven step is seen as one.
    public var places: [Double]? {
        let numbers = labels.map { label -> Double? in
            guard let first = label.first, first.isNumber || first == "-", label.allSatisfy({ $0.isNumber || ".-".contains($0) })
            else { return nil }
            return Double(label) ?? Self.day(label)
        }
        guard numbers.allSatisfy({ $0 != nil }) else { return nil }
        let places = numbers.compactMap(\.self)
        // A line goes from left to right only when they do.
        return kind == .points || zip(places, places.dropFirst()).allSatisfy({ $0 < $1 }) ? places : nil
    }

    private static func day(_ text: String) -> Double? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard (2...3).contains(parts.count), parts[0] > 999, (1...12).contains(parts[1]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let day = DateComponents(year: parts[0], month: parts[1], day: parts.count > 2 ? parts[2] : 1)
        return calendar.date(from: day).map { $0.timeIntervalSinceReferenceDate / 86_400 }
    }

    /// A number for people, without more digits than it needs.
    public static func written(_ value: Double) -> String {
        let digits = abs(value) >= 1_000 ? 0 : abs(value) >= 10 ? 1 : 2
        return value.formatted(.number.precision(.fractionLength(0...digits)).locale(Language.current.locale))
    }

    /// The number with its unit. A sign of money stands before it.
    public func written(_ value: Double) -> String {
        let number = Self.written(value)
        if unit.isEmpty { return number }
        if ["$", "€", "£", "¥", "Rp"].contains(unit) { return unit + number }
        return unit == "%" ? number + "%" : "\(number) \(unit)"
    }

    public func share(_ index: Int) -> Double {
        let values = series[0].values.map { $0 ?? 0 }, whole = values.reduce(0, +)
        return whole > 0 ? values[index] / whole : 0
    }

    /// What VoiceOver says first.
    public var summary: String {
        let name =
            switch kind {
            case .line: say("Line chart")
            case .bar: say("Bar chart")
            case .parts: say("Parts of a whole")
            case .points: say("Points")
            }
        let values = series.flatMap { $0.values.compactMap(\.self) }
        let named = title.isEmpty ? name : "\(name): \(title)"
        guard let low = values.min(), let high = values.max() else { return named }
        return say("\(named), from \(written(low)) to \(written(high))")
    }

    /// All numbers as a table with tabs, to be pasted into a sheet.
    public var tabbed: String {
        ([[about] + series.map(\.name)]
            + labels.indices.map { row in
                [labels[row]] + series.map { $0.values[row].map { "\($0)" } ?? "" }
            }).map { $0.joined(separator: "\t") }.joined(separator: "\n")
    }
}
