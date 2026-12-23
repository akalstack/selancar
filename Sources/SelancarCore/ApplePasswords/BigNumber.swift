import Foundation

/// Whole numbers of thousands of bits, for the pairing with Apple Passwords. Only what that needs.
struct BigNumber: Equatable, Sendable {
    /// The smallest part first, without empty parts at the end.
    private(set) var parts: [UInt64]

    init(parts: [UInt64]) {
        self.parts = parts
        while self.parts.last == 0 { self.parts.removeLast() }
    }

    /// The largest byte first.
    init(_ bytes: some Collection<UInt8>) {
        var parts: [UInt64] = []
        for (place, byte) in bytes.reversed().enumerated() {
            if place % 8 == 0 { parts.append(0) }
            parts[place / 8] |= UInt64(byte) << UInt64(place % 8 * 8)
        }
        self.init(parts: parts)
    }

    var isZero: Bool { parts.isEmpty }

    /// As short as possible.
    var bytes: Data {
        let all = parts.reversed().flatMap { part in (0..<8).reversed().map { UInt8(truncatingIfNeeded: part >> UInt64($0 * 8)) }
        }
        return Data(all.drop { $0 == 0 })
    }

    func bytes(count: Int) -> Data {
        let bytes = bytes
        return Data(count: max(0, count - bytes.count)) + bytes
    }

    static func < (a: Self, b: Self) -> Bool {
        guard a.parts.count == b.parts.count else { return a.parts.count < b.parts.count }
        for (x, y) in zip(a.parts, b.parts).reversed() where x != y { return x < y }
        return false
    }

    static func + (a: Self, b: Self) -> Self {
        var sum: [UInt64] = []
        var carry: UInt64 = 0
        for place in 0..<max(a.parts.count, b.parts.count) {
            let (first, over) = a[place].addingReportingOverflow(b[place])
            let (second, more) = first.addingReportingOverflow(carry)
            sum.append(second)
            carry = (over ? 1 : 0) + (more ? 1 : 0)
        }
        return Self(parts: sum + [carry])
    }

    /// `b` must not be larger.
    static func - (a: Self, b: Self) -> Self {
        var rest: [UInt64] = []
        var borrow: UInt64 = 0
        for place in a.parts.indices {
            let (first, under) = a.parts[place].subtractingReportingOverflow(b[place])
            let (second, more) = first.subtractingReportingOverflow(borrow)
            rest.append(second)
            borrow = (under ? 1 : 0) + (more ? 1 : 0)
        }
        precondition(borrow == 0)
        return Self(parts: rest)
    }

    static func * (a: Self, b: Self) -> Self {
        var product = [UInt64](repeating: 0, count: a.parts.count + b.parts.count)
        guard !a.isZero, !b.isZero else { return Self(parts: []) }
        product.withUnsafeMutableBufferPointer { product in
            b.parts.withUnsafeBufferPointer { b in
                for i in a.parts.indices { product[i + b.count] = b.add(times: a.parts[i], to: product, at: i) }
            }
        }
        return Self(parts: product)
    }

    private subscript(place: Int) -> UInt64 { place < parts.count ? parts[place] : 0 }
}

extension UnsafeBufferPointer<UInt64> {
    /// Adds all of this, multiplied, from a place on. Nearly all the time of a pairing is spent here.
    /// - Returns: What is left for the part after the last one.
    fileprivate func add(times factor: UInt64, to sum: UnsafeMutableBufferPointer<UInt64>, at start: Int) -> UInt64 {
        var carry: UInt64 = 0, place = 0
        while place < count {
            let (high, low) = self[place].multipliedFullWidth(by: factor)
            let (first, over) = low.addingReportingOverflow(sum[start + place])
            let (second, more) = first.addingReportingOverflow(carry)
            sum[start + place] = second
            // The three together always fit into two parts.
            carry = high &+ (over ? 1 : 0) &+ (more ? 1 : 0)
            place += 1
        }
        return carry
    }
}

/// Calculates with the rests of a division by an odd number that fills its parts, by Montgomery's way.
struct Remainders: Sendable {
    let modulus: BigNumber
    private let parts: [UInt64]
    /// -1 / modulus, for the lowest part.
    private let factor: UInt64
    /// What turns a number into the form that is multiplied here.
    private var square: BigNumber

    init(modulus: BigNumber) {
        precondition(modulus.parts.first.map { $0 & 1 == 1 } == true && modulus.parts.last! >> 63 == 1)
        self.modulus = modulus
        parts = modulus.parts
        // Every round doubles the bits that are right.
        var inverse: UInt64 = 1
        for _ in 0..<6 { inverse = inverse &* (2 &- parts[0] &* inverse) }
        factor = 0 &- inverse
        let count = parts.count
        var power = BigNumber(parts: [UInt64](repeating: 0, count: count) + [1]) - modulus
        // Doubles once for every bit of the modulus: a few times one by one, then as often again with every round.
        var doublings = count * 64
        while doublings.isMultiple(of: 2) { doublings /= 2 }
        for _ in 0..<doublings {
            power = power + power
            if !(power < modulus) { power = power - modulus }
        }
        square = power
        while doublings < count * 64 {
            square = reduced(square, square)
            doublings *= 2
        }
    }

    func product(_ a: BigNumber, _ b: BigNumber) -> BigNumber { reduced(reduced(a, b), square) }

    /// `base` must be smaller than the modulus.
    func power(_ base: BigNumber, _ exponent: BigNumber) -> BigNumber {
        let base = reduced(base, square)
        var result = reduced(BigNumber(parts: [1]), square)
        for part in exponent.parts.reversed() {
            for bit in (0..<64).reversed() {
                result = reduced(result, result)
                if part >> UInt64(bit) & 1 == 1 { result = reduced(result, base) }
            }
        }
        return reduced(result, BigNumber(parts: [1]))
    }

    /// Both must be smaller than the modulus.
    func difference(_ a: BigNumber, _ b: BigNumber) -> BigNumber { a < b ? a + modulus - b : a - b }

    /// a * b, divided by 2 for every bit of the modulus.
    private func reduced(_ a: BigNumber, _ b: BigNumber) -> BigNumber {
        let count = parts.count
        var all = (a * b).parts
        all += [UInt64](repeating: 0, count: 2 * count + 1 - all.count)
        parts.withUnsafeBufferPointer { parts in
            all.withUnsafeMutableBufferPointer { all in
                for i in 0..<count {
                    let times = all[i] &* factor
                    var carry = parts.add(times: times, to: all, at: i), place = i + count
                    while carry > 0 {
                        let (sum, isOver) = all[place].addingReportingOverflow(carry)
                        all[place] = sum
                        carry = isOver ? 1 : 0
                        place += 1
                    }
                }
            }
        }
        let result = BigNumber(parts: Array(all[count...]))
        return result < modulus ? result : result - modulus
    }
}
