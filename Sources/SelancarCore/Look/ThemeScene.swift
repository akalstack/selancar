import Foundation

/// The pictures of the ready themes, drawn by Selancar: shapes and colors in the same small part of SVG that a theme of
/// anybody else may use. Each is made for the shape of its place and for the light and the dark side.
public enum ThemeScene: String, CaseIterable, Sendable, Codable {
    case nightCity = "night-city", cherryBlossom = "cherry-blossom", rainyDay = "rainy-day", arcade, paper, deepSea = "deep-sea"

    /// - Parameters:
    ///   - width: Between 300 and 1600 looks best, the height too.
    public func drawing(width: Double, height: Double, isDark: Bool) -> String {
        var pen = ScenePen(width: width, height: height, isDark: isDark, seed: UInt64(rawValue.count) * 97)
        switch self {
        case .nightCity: pen.nightCity()
        case .cherryBlossom: pen.cherryBlossom()
        case .rainyDay: pen.rainyDay()
        case .arcade: pen.arcade()
        case .paper: pen.paper()
        case .deepSea: pen.deepSea()
        }
        return pen.svg
    }
}

/// The same chance in every run.
private struct SceneChance: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        var z = state
        z = (z ^ (z >> 33)) &* 0xFF51_AFD7_ED55_8CCD
        return z ^ (z >> 33)
    }
}

private struct ScenePen {
    let width: Double, height: Double
    let isDark: Bool
    private var chance: SceneChance
    private var defs = "", body = "", count = 0

    init(width: Double, height: Double, isDark: Bool, seed: UInt64) {
        (self.width, self.height, self.isDark) = (width, height, isDark)
        chance = SceneChance(state: seed)
    }

    var svg: String {
        "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \(n(width)) \(n(height))\"><defs>\(defs)</defs>\(body)</svg>"
    }

    /// A length that is the same part of a tall and of a wide picture.
    private var unit: Double { min((width * height).squareRoot() / 700, 1.6) }
    private var isTall: Bool { height > width }

    private func n(_ value: Double) -> String {
        let text = String((value * 10).rounded() / 10)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }

    private func a(_ value: Double) -> String { String((value * 100).rounded() / 100) }

    private mutating func by(_ range: ClosedRange<Double>) -> Double { .random(in: range, using: &chance) }
    private mutating func one(of colors: [String]) -> String { colors.randomElement(using: &chance) ?? "#fff" }
    private func pick(_ dark: String, _ light: String) -> String { isDark ? dark : light }

    // MARK: Parts

    /// From the top to the bottom.
    private mutating func fade(_ stops: [(Double, String)], opacity: [Double] = []) -> String {
        count += 1
        let all = stops.enumerated().map { index, stop in
            "<stop offset=\"\(a(stop.0))\" stop-color=\"\(stop.1)\"\(opacity.isEmpty ? "" : " stop-opacity=\"\(a(opacity[index]))\"")/>"
        }
        defs += "<linearGradient id=\"g\(count)\" x1=\"0\" y1=\"0\" x2=\"0\" y2=\"1\">\(all.joined())</linearGradient>"
        return "url(#g\(count))"
    }

    private mutating func light(_ color: String, _ strength: Double) -> String {
        count += 1
        defs +=
            "<radialGradient id=\"g\(count)\"><stop offset=\"0\" stop-color=\"\(color)\" stop-opacity=\"\(a(strength))\"/>"
            + "<stop offset=\".45\" stop-color=\"\(color)\" stop-opacity=\"\(a(strength * 0.38))\"/>"
            + "<stop offset=\"1\" stop-color=\"\(color)\" stop-opacity=\"0\"/></radialGradient>"
        return "url(#g\(count))"
    }

    private mutating func ground(_ stops: [(Double, String)]) {
        body += "<rect width=\"\(n(width))\" height=\"\(n(height))\" fill=\"\(fade(stops))\"/>"
    }

    private mutating func circle(_ x: Double, _ y: Double, _ r: Double, _ fill: String, _ opacity: Double = 1) {
        body += "<circle cx=\"\(n(x))\" cy=\"\(n(y))\" r=\"\(n(r))\" fill=\"\(fill)\""
        body += opacity < 1 ? " opacity=\"\(a(opacity))\"/>" : "/>"
    }

    private mutating func path(_ d: String, _ fill: String, _ opacity: Double = 1) {
        body += "<path d=\"\(d)\" fill=\"\(fill)\"" + (opacity < 1 ? " opacity=\"\(a(opacity))\"/>" : "/>")
    }

    private mutating func line(_ d: String, _ color: String, _ width: Double, _ opacity: Double = 1) {
        body +=
            "<path d=\"\(d)\" fill=\"none\" stroke=\"\(color)\" stroke-width=\"\(n(width))\" stroke-linecap=\"round\" stroke-linejoin=\"round\""
            + (opacity < 1 ? " opacity=\"\(a(opacity))\"/>" : "/>")
    }

    private mutating func stars(_ amount: Int, down: Double, _ color: String = "#fff") {
        for _ in 0..<amount {
            let y = by(0...1)
            // Fewer and fainter towards the horizon.
            circle(by(0...width), y * y * down, by(0.4...1.5) * unit, color, by(0.25...0.95) * (1 - y * 0.5))
        }
    }

    private mutating func cloud(_ x: Double, _ y: Double, _ size: Double, _ top: String, _ bottom: String, _ opacity: Double) {
        let fill = fade([(0, top), (1, bottom)])
        var d = "M\(n(x - size)) \(n(y))"
        // Round heads on a flat ground, higher in the middle.
        let heads = 6
        for index in 0..<heads {
            let step = size * 2 / Double(heads), middle = 1 - abs(Double(index) - Double(heads - 1) / 2) / Double(heads) * 1.4
            d += "a\(n(step * 0.56)) \(n(size * 0.3 * middle * by(0.85...1.2))) 0 0 1 \(n(step)) 0"
        }
        path(
            d
                + "q\(n(size * 0.12)) \(n(size * 0.1)) \(n(-size * 0.1)) \(n(size * 0.12))H\(n(x - size * 0.9))q\(n(-size * 0.22)) 0 \(n(-size * 0.1)) \(n(-size * 0.12))Z",
            fill, opacity)
    }

    /// A soft range of hills across the whole width.
    private mutating func hills(at y: Double, high: Double, _ amount: Int, _ fill: String) {
        let step = width / Double(amount)
        var d = "M0 \(n(height))V\(n(y)) "
        var last = y
        for index in 0..<amount {
            let x = Double(index) * step, next = y + by(-0.5...0.5) * high * 0.5, top = min(last, next) - by(0.3...1) * high
            d += "C\(n(x + step * 0.35)) \(n(top)) \(n(x + step * 0.65)) \(n(top)) \(n(x + step)) \(n(next))"
            last = next
        }
        path(d + "V\(n(height))Z", fill)
    }

    private struct House {
        let x: Double, width: Double, top: Double
    }

    /// A row of houses that stand side by side, with antennas and steps on some roofs.
    private mutating func houses(from ground: Double, _ high: ClosedRange<Double>, _ wide: ClosedRange<Double>, _ fill: String)
        -> [House]
    {
        var d = "", all: [House] = [], x = -10.0
        while x < width + 10 {
            let house = House(x: x, width: by(wide), top: ground - by(high))
            all.append(house)
            let kind = by(0...1), step = house.width * 0.22
            d += "M\(n(x)) \(n(height))V\(n(house.top))"
            if kind < 0.3 {
                d += "h\(n(step))v\(n(-step * 0.7))h\(n(house.width - step * 2))v\(n(step * 0.7))h\(n(step))"
            } else if kind < 0.5 {
                let mast = by(14...34) * unit
                d += "h\(n(house.width * 0.6))v\(n(-mast))h\(n(1.6 * unit))v\(n(mast))H\(n(x + house.width))"
            } else {
                d += "H\(n(x + house.width))"
            }
            d += "V\(n(height))Z"
            x += house.width
        }
        path(d, fill)
        return all
    }

    private mutating func windows(_ houses: [House], down: Double, _ colors: [String], share: Double, size: Double) {
        for house in houses {
            let across = size * 2.1, inside = house.width - size * 2
            guard inside > size else { continue }
            let columns = max(1, Int(inside / across)), own = one(of: colors)
            let left = house.x + (house.width - Double(columns) * across + across - size) / 2
            for row in 0..<max(0, Int((down - house.top - size * 2) / (size * 2.6))) {
                for column in 0..<columns where by(0...1) < share {
                    let x = left + Double(column) * across, y = house.top + size * 2 + Double(row) * size * 2.6
                    path(
                        "M\(n(x)) \(n(y))h\(n(size))v\(n(size * 1.3))h\(n(-size))Z", by(0...1) < 0.8 ? own : one(of: colors),
                        by(0.45...1))
                }
            }
        }
    }

    // MARK: Scenes

    /// A big moon behind a city at the sea of lights.
    mutating func nightCity() {
        ground(
            isDark
                ? [(0, "#070719"), (0.4, "#15123A"), (0.68, "#4A2069"), (0.86, "#A83A80"), (1, "#F07F86")]
                : [(0, "#BBDDF9"), (0.45, "#DCE8FC"), (0.72, "#FBE3E4"), (0.9, "#FFCDBB"), (1, "#FFBFA6")])
        if isDark { stars(isTall ? 90 : 150, down: height * 0.55) }
        let moon = (x: width * (isTall ? 0.62 : 0.72), y: height * (isTall ? 0.62 : 0.42), r: (isTall ? 62 : 96) * unit)
        circle(moon.x, moon.y, moon.r * 3.2, light(pick("#FFC4E4", "#FFF3D6"), 0.6))
        circle(moon.x, moon.y, moon.r, fade([(0, pick("#FFF6E4", "#FFFFFF")), (1, pick("#FFC2D4", "#FFE9C7"))]))
        for (x, y, r) in [(-0.3, -0.25, 0.16), (0.25, 0.1, 0.22), (-0.1, 0.4, 0.12), (0.38, -0.4, 0.1)] {
            circle(moon.x + x * moon.r, moon.y + y * moon.r, r * moon.r, pick("#F0A7C4", "#FFDDB4"), 0.35)
        }
        let top = pick("#8C4A9E", "#FFFFFF"), low = pick("#4A2A72", "#F3E3F0")
        cloud(moon.x + moon.r * 0.5, moon.y + moon.r * 0.75, moon.r * 1.25, top, low, 0.85)
        cloud(width * 0.14, height * (isTall ? 0.5 : 0.5), 120 * unit, top, low, 0.6)
        cloud(width * 0.46, height * (isTall ? 0.4 : 0.33), 80 * unit, top, low, 0.45)
        let base = height * (isTall ? 0.86 : 0.8)
        let far = houses(
            from: base, 40 * unit...120 * unit, 22 * unit...54 * unit,
            fade([(0, pick("#3E226B", "#B7C3EA")), (1, pick("#7A3580", "#E6CFE4"))]))
        windows(far, down: base, isDark ? ["#FF9CC6", "#C9A2FF"] : ["#FFFFFF"], share: 0.16, size: 3 * unit)
        let middle = houses(from: base + 50 * unit, 60 * unit...170 * unit, 34 * unit...72 * unit, pick("#1D1244", "#8295CF"))
        windows(
            middle, down: height, isDark ? ["#FFD27A", "#FF8FB8", "#8BE3FF"] : ["#FFF6D8", "#DDE8FF"], share: 0.34,
            size: 4.4 * unit)
        let near = houses(from: base + 100 * unit, 40 * unit...110 * unit, 50 * unit...104 * unit, pick("#0A0722", "#4F62A5"))
        windows(near, down: height, isDark ? ["#FFE2A0", "#79E0FF"] : ["#C9D6FF"], share: 0.18, size: 5.4 * unit)
        // Wires in front of it all.
        let ink = pick("#05030F", "#36437A"), pole = width * (isTall ? 0.2 : 0.3), high = height * (isTall ? 0.72 : 0.56)
        line(
            "M\(n(pole)) \(n(height))V\(n(high))M\(n(pole - 26 * unit)) \(n(high + 18 * unit))h\(n(52 * unit))M\(n(pole - 20 * unit)) \(n(high + 34 * unit))h\(n(40 * unit))",
            ink, 4 * unit)
        for (from, side) in [(-26.0, 18.0), (26, 18), (-20, 34), (20, 34)] {
            let y = high + side * unit
            line(
                "M0 \(n(y + 26 * unit))Q\(n(pole / 2)) \(n(y + 48 * unit)) \(n(pole + from * unit)) \(n(y))Q\(n((pole + width) / 2)) \(n(y + 70 * unit)) \(n(width)) \(n(y - 6 * unit))",
                ink, 1.3 * unit, 0.8)
        }
    }

    /// A white mountain, soft hills and a branch in bloom.
    mutating func cherryBlossom() {
        ground(
            isDark
                ? [(0, "#0D0C22"), (0.45, "#241A45"), (0.75, "#5A3266"), (1, "#A35B84")]
                : [(0, "#C9E6FA"), (0.45, "#EAF1FB"), (0.75, "#FDE9F0"), (1, "#FFD8E4")])
        if isDark { stars(70, down: height * 0.5) }
        let sun = (x: width * 0.26, y: height * (isTall ? 0.5 : 0.3))
        circle(sun.x, sun.y, 150 * unit, light(pick("#FFDFF0", "#FFFFFF"), 0.8))
        circle(sun.x, sun.y, 38 * unit, pick("#FFEFF6", "#FFFFFF"))
        let foot = height * (isTall ? 0.86 : 0.84), peak = height * (isTall ? 0.6 : 0.36), middle = width * (isTall ? 0.62 : 0.5)
        let wide = (foot - peak) * (isTall ? 1.35 : 1.7)
        path(
            "M\(n(middle - wide)) \(n(foot))C\(n(middle - wide * 0.5)) \(n(foot - (foot - peak) * 0.2)) \(n(middle - wide * 0.24)) \(n(peak + (foot - peak) * 0.3)) \(n(middle - wide * 0.07)) \(n(peak))Q\(n(middle)) \(n(peak + 8 * unit)) \(n(middle + wide * 0.07)) \(n(peak))C\(n(middle + wide * 0.24)) \(n(peak + (foot - peak) * 0.3)) \(n(middle + wide * 0.5)) \(n(foot - (foot - peak) * 0.2)) \(n(middle + wide)) \(n(foot))Z",
            fade([(0, pick("#8A78B8", "#93AEDD")), (1, pick("#4B3170", "#E9DCEF"))]))
        // Snow that runs down in tongues.
        let tall = foot - peak
        path(
            "M\(n(middle - wide * 0.07)) \(n(peak))Q\(n(middle)) \(n(peak + 8 * unit)) \(n(middle + wide * 0.07)) \(n(peak))L\(n(middle + wide * 0.185)) \(n(peak + tall * 0.27))l\(n(-wide * 0.045)) \(n(-tall * 0.05))l\(n(-wide * 0.03)) \(n(tall * 0.13))l\(n(-wide * 0.04)) \(n(-tall * 0.13))l\(n(-wide * 0.045)) \(n(tall * 0.17))l\(n(-wide * 0.04)) \(n(-tall * 0.15))l\(n(-wide * 0.045)) \(n(tall * 0.09))l\(n(-wide * 0.03)) \(n(-tall * 0.08))L\(n(middle - wide * 0.185)) \(n(peak + tall * 0.27))Z",
            pick("#EDE4FA", "#FFFFFF"))
        hills(at: foot - 14 * unit, high: 40 * unit, 5, fade([(0, pick("#5D3A70", "#F6CFDF")), (1, pick("#3B2452", "#EFB6CC"))]))
        hills(at: foot + (height - foot) * 0.4, high: 34 * unit, 4, pick("#2E1C42", "#E39DBB"))
        hills(at: foot + (height - foot) * 0.8, high: 26 * unit, 3, pick("#190F28", "#C77397"))
        // The branch comes in from the top right.
        let wood = pick("#120A1A", "#6E4656"),
            petals = isDark ? ["#FF9CC2", "#E77FB0", "#FFC4DA"] : ["#FFB3CE", "#FF9DC0", "#FFD0E0"]
        let reach = isTall ? width * 0.9 : width * 0.42
        func along(_ part: Double) -> (x: Double, y: Double) {
            (width - part * reach, 14 * unit + sin(part * 2.6) * 62 * unit + part * 20 * unit)
        }
        var points = "M\(n(width + 10)) \(n(0))"
        for step in 1...16 { points += "L\(n(along(Double(step) / 16).x)) \(n(along(Double(step) / 16).y))" }
        line(points, wood, 6 * unit)
        for part in [0.3, 0.55, 0.75] {
            let from = along(part)
            line("M\(n(from.x)) \(n(from.y))q\(n(-30 * unit)) \(n(26 * unit)) \(n(-66 * unit)) \(n(34 * unit))", wood, 3 * unit)
        }
        for _ in 0..<(isTall ? 46 : 74) {
            let at = along(by(0.02...1)), spread = 34 * unit
            flower(at.x + by(-spread...spread), at.y + by(-spread * 0.7...spread), by(5...10) * unit, one(of: petals))
        }
        for _ in 0..<(isTall ? 26 : 44) {
            let x = by(0...width), y = by(height * 0.15...height), turn = by(0...180)
            body +=
                "<ellipse cx=\"\(n(x))\" cy=\"\(n(y))\" rx=\"\(n(by(3...6) * unit))\" ry=\"\(n(2.2 * unit))\" fill=\"\(one(of: petals))\" opacity=\"\(a(by(0.4...0.9)))\" transform=\"rotate(\(n(turn)) \(n(x)) \(n(y)))\"/>"
        }
    }

    private mutating func flower(_ x: Double, _ y: Double, _ size: Double, _ color: String) {
        let start = by(0...72)
        for petal in 0..<5 {
            let turn = (start + Double(petal) * 72) * .pi / 180
            circle(x + cos(turn) * size * 0.62, y + sin(turn) * size * 0.62, size * 0.56, color, 0.92)
        }
        circle(x, y, size * 0.26, pick("#FFF0C2", "#FFF6D6"))
    }

    /// Lights of a street behind a wet window.
    mutating func rainyDay() {
        ground(
            isDark
                ? [(0, "#060F14"), (0.5, "#0D2830"), (0.8, "#1B4148"), (1, "#2A5455")]
                : [(0, "#D7E5EA"), (0.5, "#E4EDEE"), (0.8, "#F0ECE3"), (1, "#F2E2CC")])
        _ = houses(from: height, height * 0.18...height * 0.46, 50 * unit...110 * unit, pick("#0A2029", "#C3D4DA"))
        _ = houses(from: height, height * 0.08...height * 0.28, 60 * unit...130 * unit, pick("#071820", "#ABC1C9"))
        let lights =
            isDark ? ["#FFB867", "#6FD0E8", "#F27C8D", "#9FE0C2", "#FFD9A0"] : ["#FFC98A", "#9AD2E4", "#F5A9B1", "#B7E2CC"]
        for _ in 0..<(isTall ? 26 : 46) {
            let down = by(0.42...1), r = by(12...52) * unit * down
            let (x, y, color) = (by(0...width), height * down, one(of: lights))
            circle(x, y, r * 1.5, light(color, 0.32))
            circle(x, y, r, color, by(0.08...0.26))
        }
        // Water on the glass: thin tracks, and drops with a bright edge.
        for _ in 0..<(isTall ? 26 : 44) {
            let x = by(0...width), y = by(0...height), long = by(30...150) * unit, sway = by(-5...5) * unit
            line("M\(n(x)) \(n(y))q\(n(sway)) \(n(long / 2)) 0 \(n(long))", "#fff", by(0.8...2) * unit, by(0.05...0.16))
            drop(x, y + long, by(2.4...5) * unit)
        }
        for _ in 0..<(isTall ? 70 : 130) { drop(by(0...width), by(0...height), by(1...3.6) * unit) }
    }

    private mutating func drop(_ x: Double, _ y: Double, _ r: Double) {
        body +=
            "<ellipse cx=\"\(n(x))\" cy=\"\(n(y))\" rx=\"\(n(r))\" ry=\"\(n(r * 1.2))\" fill=\"\(pick("#BFE9F0", "#FFFFFF"))\" opacity=\"\(a(by(0.14...0.34)))\"/>"
        circle(x - r * 0.3, y - r * 0.4, max(0.4, r * 0.28), "#fff", 0.7)
    }

    /// A low sun in stripes over a floor of light, all on one grid.
    mutating func arcade() {
        ground(
            isDark
                ? [(0, "#07051A"), (0.5, "#1A0D3D"), (0.8, "#4A1769"), (1, "#7A1F78")]
                : [(0, "#CBD8FF"), (0.5, "#E2DBFF"), (0.8, "#FBD6F0"), (1, "#FFCDE6")])
        let cell = (4 * unit).rounded(.up), floor = ((height * (isTall ? 0.82 : 0.74)) / cell).rounded() * cell
        func grid(_ value: Double) -> Double { (value / cell).rounded() * cell }
        if isDark {
            for _ in 0..<(isTall ? 60 : 100) {
                path(
                    "M\(n(grid(by(0...width)))) \(n(grid(by(0...floor * 0.75))))h\(n(cell * 0.75))v\(n(cell * 0.75))h\(n(-cell * 0.75))Z",
                    "#fff", by(0.3...1))
            }
        } else {
            for _ in 0..<7 {
                let x = grid(by(0...width)), y = grid(by(height * 0.08...floor * 0.6)), w = grid(by(16...30) * cell)
                path(
                    "M\(n(x)) \(n(y))h\(n(w))v\(n(cell * 2))h\(n(-w))ZM\(n(x + cell * 4)) \(n(y - cell * 2))h\(n(w * 0.5))v\(n(cell * 2))h\(n(-w * 0.5))Z",
                    "#fff", 0.75)
            }
        }
        let middle = grid(width / 2), rows = isTall ? 22 : 28, r = Double(rows)
        circle(middle, floor - cell * r * 0.5, cell * r * 1.9, light(pick("#FF5FA8", "#FFB3D8"), 0.55))
        let sun = ["#FFE45C", "#FFD24D", "#FFB04D", "#FF8F5A", "#FF6F78", "#FF5F9A"]
        for row in 0..<Int(r * 1.45) {
            // The lower it is, the wider the gaps between the stripes.
            let below = Double(row) - r * 0.62
            if below > 0, Int(below) % 5 < 1 + Int(below / 7) { continue }
            let y = floor - cell * r * 1.45 + Double(row) * cell, away = Double(row) + 0.5 - r
            let half = (max(0, r * r - away * away)).squareRoot().rounded() * cell
            path(
                "M\(n(middle - half)) \(n(y))h\(n(half * 2))v\(n(cell))h\(n(-half * 2))Z",
                sun[min(sun.count - 1, row * sun.count / Int(r * 1.45))])
        }
        for (high, color, wide) in [(34.0, pick("#2A1757", "#B9A6E8"), 10.0), (20, pick("#120A33", "#8C78CC"), 14)] {
            var x = 0.0, d = ""
            while x < width {
                let w = grid(by(wide * 0.6...wide * 1.4) * cell), h = grid(by(high * 0.25...high) * cell)
                d += "M\(n(x)) \(n(floor))v\(n(-h))h\(n(w))v\(n(h))Z"
                if high < 30 {
                    for _ in 0..<Int(h / cell / 5) {
                        path(
                            "M\(n(x + grid(by(1...max(1, w / cell - 2)) * cell))) \(n(floor - grid(by(2...max(2, h / cell - 2)) * cell)))h\(n(cell))v\(n(cell))h\(n(-cell))Z",
                            one(of: ["#5CF2E3", "#FF7AD0", "#FFE45C"]), 0)
                    }
                }
                x += w + (by(0...1) < 0.3 ? cell * 3 : 0)
            }
            path(d, color)
        }
        // The floor, with lines that run to the middle of the horizon.
        body +=
            "<rect y=\"\(n(floor))\" width=\"\(n(width))\" height=\"\(n(height - floor))\" fill=\"\(fade([(0, pick("#2A0F55", "#E6B9F2")), (1, pick("#0B0522", "#F9DCF6"))]))\"/>"
        let neon = pick("#FF5FC4", "#C04FC0"), depth = height - floor
        for index in 0..<11 {
            let part = Double(index) / 10
            line("M0 \(n(floor + part * part * depth))H\(n(width))", neon, (0.6 + part * 1.6) * unit, 0.35 + part * 0.45)
        }
        for index in -16...16 {
            let step = Double(index)
            line(
                "M\(n(middle + step * width * 0.035)) \(n(floor))L\(n(middle + step * width * 0.2)) \(n(height))", neon,
                1.4 * unit, 0.6)
        }
    }

    /// Ink on warm paper: a red sun and quiet lines of land.
    mutating func paper() {
        ground(isDark ? [(0, "#110D09"), (0.6, "#1A140D"), (1, "#261C12")] : [(0, "#FCF8EF"), (0.6, "#F8F0E1"), (1, "#F0E2CA")])
        // Fibers.
        for _ in 0..<(isTall ? 90 : 160) {
            let x = by(0...width), y = by(0...height)
            line(
                "M\(n(x)) \(n(y))q\(n(by(-6...6) * unit)) \(n(by(-4...4) * unit)) \(n(by(-14...14) * unit)) \(n(by(-6...6) * unit))",
                pick("#E8CFA4", "#A88B5E"), 0.7 * unit, by(0.05...0.16))
        }
        let sun = (x: width * (isTall ? 0.66 : 0.74), y: height * (isTall ? 0.68 : 0.42))
        circle(
            sun.x, sun.y, (isTall ? 44 : 74) * unit, fade([(0, pick("#D9774B", "#DE7650")), (1, pick("#A9472E", "#CB5A3B"))]),
            0.92)
        let ink = pick("#D9B98A", "#8A6B42"), first = height * (isTall ? 0.72 : 0.56), lines = 13
        for index in 0..<lines {
            let part = Double(index) / Double(lines - 1), y = first + part * (height - first) * 1.02
            let high = (34 + part * 20) * unit, swing = Double(index) * 0.8
            var d = "M\(n(-10)) \(n(height + 10))L-10 \(n(y))"
            var top = "M-10 \(n(y))"
            for step in 0...40 {
                let x = Double(step) / 40
                let up = sin(x * 5.2 + swing) * 0.5 + sin(x * 11 + swing * 1.7) * 0.22 + sin(x * 2.3 - swing) * 0.4
                let point = "L\(n(x * (width + 20) - 10)) \(n(y - up * high))"
                d += point
                top += point
            }
            // Each hides what lies behind it.
            path(d + "L\(n(width + 10)) \(n(height + 10))Z", pick("#1D160E", "#F6ECDA"), 0.86)
            line(top, ink, (0.9 + part * 0.7) * unit, 0.35 + part * 0.4)
        }
        // A sprig at the left.
        let stem = pick("#C9A877", "#7A5C36"), x = width * (isTall ? 0.2 : 0.1), foot = height * 1.02,
            tip = height * (isTall ? 0.74 : 0.5)
        line("M\(n(x)) \(n(foot))Q\(n(x + 6 * unit)) \(n((foot + tip) / 2)) \(n(x + 34 * unit)) \(n(tip))", stem, 2 * unit)
        for step in 1..<9 {
            let part = Double(step) / 9, y = foot + (tip - foot) * part, at = x + 34 * unit * part * part,
                long = (30 - part * 14) * unit
            for side in [-1.0, 1] {
                path(
                    "M\(n(at)) \(n(y))q\(n(side * long * 0.4)) \(n(-long * 0.62)) \(n(side * long)) \(n(-long * 0.55))q\(n(-side * long * 0.3)) \(n(long * 0.6)) \(n(-side * long)) \(n(long * 0.55))Z",
                    stem, 0.8)
            }
        }
    }

    /// Light from above, a school of fish, and coral on the ground.
    mutating func deepSea() {
        ground(
            isDark
                ? [(0, "#063A50"), (0.35, "#052A40"), (0.75, "#03162A"), (1, "#020B18")]
                : [(0, "#E2FAF8"), (0.4, "#BDEDEE"), (0.8, "#84D3DD"), (1, "#5DB6CB")])
        for index in 0..<6 {
            let x = width * (0.02 + Double(index) * 0.17) + by(-20...20) * unit, wide = by(24...70) * unit, lean = -0.22 * height
            path(
                "M\(n(x)) 0h\(n(wide))L\(n(x + wide * 2.4 + lean)) \(n(height * 0.86))H\(n(x + lean))Z",
                fade([(0, "#FFFFFF"), (1, "#FFFFFF")], opacity: [isDark ? 0.13 : 0.5, 0]))
        }
        let far = pick("#0A4256", "#8FD6DC"), near = pick("#062235", "#3E9DB4")
        hills(at: height * (isTall ? 0.9 : 0.82), high: 60 * unit, 4, far)
        // They swim the same way, close together.
        let fish = isDark ? ["#F2A65A", "#F7C873", "#5EC6C0"] : ["#EE7B4D", "#F5A94E", "#2F9AA0"]
        for school in 0..<3 {
            let middle = (
                x: width * [0.3, 0.72, 0.55][school], y: height * (isTall ? [0.56, 0.68, 0.78] : [0.4, 0.55, 0.7])[school]
            )
            let color = fish[school]
            for _ in 0..<9 {
                let size = by(5...10) * unit * (school == 1 ? 1.35 : 1)
                let x = middle.x + by(-1...1) * 86 * unit, y = middle.y + by(-1...1) * 34 * unit
                path(
                    "M\(n(x - size)) \(n(y))q\(n(size)) \(n(-size * 0.75)) \(n(size * 2)) 0q\(n(-size)) \(n(size * 0.75)) \(n(-size * 2)) 0l\(n(-size * 0.7)) \(n(-size * 0.5))v\(n(size))Z",
                    color, by(0.65...1))
                circle(x + size * 0.55, y - size * 0.08, size * 0.1, pick("#07202F", "#fff"))
            }
        }
        for _ in 0..<(isTall ? 26 : 44) {
            let r = by(1.4...6) * unit
            circle(by(0...width), by(0...height * 0.95), r, "#fff", by(0.08...0.26))
        }
        hills(at: height * (isTall ? 0.95 : 0.91), high: 34 * unit, 3, near)
        let coral = isDark ? ["#C2456F", "#E07A5F", "#7A5BB5", "#1B8C86"] : ["#E56A8E", "#F08F6E", "#9A7BD0", "#2BA39A"]
        var x = -10.0
        while x < width {
            let color = one(of: coral), size = by(34...80) * unit
            if by(0...1) < 0.55 {
                branch(x, height + 4, size, -.pi / 2, 7 * unit, color, 4)
            } else {
                for blade in 0..<4 {
                    let at = x + Double(blade) * 8 * unit, sway = by(-14...14) * unit
                    line(
                        "M\(n(at)) \(n(height + 4))q\(n(sway)) \(n(-size * 0.7)) \(n(sway * 0.3)) \(n(-size * 1.5))",
                        pick("#127068", "#1F8F7E"), 5 * unit, 0.9)
                }
            }
            x += by(40...90) * unit
        }
    }

    private mutating func branch(
        _ x: Double, _ y: Double, _ long: Double, _ turn: Double, _ wide: Double, _ color: String, _ left: Int
    ) {
        let to = (x: x + cos(turn) * long * 0.5, y: y + sin(turn) * long * 0.5)
        line("M\(n(x)) \(n(y))L\(n(to.x)) \(n(to.y))", color, wide)
        guard left > 0 else { return }
        for side in [-1.0, 1] { branch(to.x, to.y, long * 0.78, turn + side * by(0.28...0.55), wide * 0.78, color, left - 1) }
    }
}
