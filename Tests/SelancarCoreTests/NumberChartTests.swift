import Foundation
import Testing

@testable import SelancarCore

struct NumberChartTests {
    private func chart(_ text: String, _ language: String = "chart") throws -> NumberChart {
        try NumberChart(reading: text, language: language)
    }

    @Test func `a chart is read with its names, numbers and source`() throws {
        let chart = try chart(
            "type: line\ntitle: Waves: a week\nunit: m\nsource: https://waves.example/week\nDay, Kuta, \"Uluwatu, west\"\nMon, 1.2, 2\nTue, , 2.5 m\nWed, 1,300"
        )
        #expect(chart.kind == .line && chart.title == "Waves: a week" && chart.unit == "m" && chart.about == "Day")
        #expect(chart.source?.absoluteString == "https://waves.example/week" && chart.labels == ["Mon", "Tue", "Wed"])
        #expect(chart.series.map(\.name) == ["Kuta", "Uluwatu, west"])
        #expect(chart.series[0].values == [1.2, nil, 1] && chart.series[1].values == [2, 2.5, 300])
        #expect(chart.summary == "Line chart: Waves: a week, from 1 m to 300 m")
    }

    @Test func `tables with bars or tabs and numbers with signs are understood`() throws {
        let chart = try chart("type: bar\n| City | Rent |\n|---|---:|\n| Bandung | $1,200 |\n| Medan | −3.5 % |")
        #expect(chart.labels == ["Bandung", "Medan"] && chart.series[0].values == [1200, -3.5])
        #expect(try self.chart("A\tB\nx\t1").series[0].values == [1])
    }

    @Test func `the two charts of Mermaid are read`() throws {
        let pie = try chart("pie showData title Pets\n\"Dogs\" : 38\n\"Cats: all\" : 85", "mermaid")
        #expect(pie.kind == .parts && pie.title == "Pets" && pie.labels == ["Cats: all", "Dogs"])
        let lines = try chart(
            "xychart-beta\ntitle \"Sales\"\nx-axis [jan, feb]\ny-axis \"Revenue in $\" 0 --> 100\nbar [5, 6]\nline [5, 6]",
            "mermaid")
        #expect(lines.kind == .bar && lines.series.count == 1 && lines.labels == ["jan", "feb"] && lines.unit == "Revenue in $")
        #expect(try chart("xychart-beta\nx-axis 0 --> 10\nline [1, 2, 3]", "mermaid").labels == ["0", "5", "10"])
        #expect(NumberChart.isChart("%% x\npie\n\"a\": 1") && !NumberChart.isChart("flowchart TD\nA --> pie"))
    }

    @Test func `small parts of a whole come together`() throws {
        let chart = try chart("type: parts\nPart, Share\n" + (1...9).map { "P\($0), \($0)" }.joined(separator: "\n"))
        #expect(chart.labels == ["P9", "P8", "P7", "P6", "P5", NumberChart.rest] && chart.series[0].values.last == 10)
        #expect(chart.share(0) == 0.2)
    }

    @Test func `years and days stand where they are, and words one after the other`() throws {
        func places(_ labels: String...) throws -> [Double]? {
            try chart("type: line\nX, Y\n" + labels.map { "\($0), 1" }.joined(separator: "\n")).places
        }
        #expect(try places("1990", "2000", "2020") == [1990, 2000, 2020])
        let days = try #require(try places("2026-01-01", "2026-01-03"))
        #expect(days[1] - days[0] == 2)
        #expect(try places("Mon", "Tue") == nil && places("3", "1") == nil, "a line never goes back")
    }

    @Test(arguments: [
        ("", "no numbers"), ("type: line\nA, B", "no numbers"), ("type: cake\nA, B\nx, 1", "Line 1"),
        ("A, B\nx, many", "not a number"),
        ("type: parts\nA, B\nx, -1\ny, 2", "less than nothing"), ("type: points\nA, B\nx, 1", "has to be numbers"),
        ("A, 1b, 2b, 3b, 4b, 5b, 6b, 7b\nx, 1, 2, 3, 4, 5, 6, 7", "more than 6"),
        ("A, B\n" + String(repeating: "x, 1\n", count: 401), "more than 400"),
    ]) func `what is no chart says why`(text: String, why: String) {
        do { _ = try chart(text); Issue.record("It was read") } catch { #expect("\(error)".contains(why)) }
    }

    @Test func `numbers are written for people`() throws {
        #expect(
            [1234.56, 12.34, 0.126, -3, 1e6].map { NumberChart.written($0) } == ["1,235", "12.3", "0.13", "-3", "1,000,000"])
        var chart = NumberChart(kind: .bar)
        #expect(
            ["$", "%", "km", ""].map { unit -> String in
                chart.unit = unit; return chart.written(5)
            } == ["$5", "5%", "5 km", "5"])
    }

    @Test func `nonsense never crashes it`() {
        let signs = [
            "type:", "line", "pie", "xychart-beta", "x-axis", "[", "]", ",", "|", "1", "-", "e9", "\"", "\n", "\n", ":", "-->",
            "%", "é", "999999999999999999999", ".",
        ]
        var seed: UInt64 = 3
        for round in 0..<3_000 {
            var text = ["", "pie\n", "xychart-beta\n"][round % 3]
            for _ in 0..<(round % 30) {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                text += signs[Int((seed >> 33) % UInt64(signs.count))] + " "
            }
            if let chart = try? NumberChart(reading: text, language: round % 3 == 0 ? "chart" : "mermaid") {
                _ = (chart.places, chart.summary, chart.tabbed)
            }
        }
    }
}
