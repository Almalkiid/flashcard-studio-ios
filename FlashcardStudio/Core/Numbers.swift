import Foundation

// Numbers behave as they do in the plugin (JavaScript), so both write the same notes.

/// A moment in milliseconds since 1970.
public typealias Millis = Double

let dayMs: Double = 86_400_000

func jsRound(_ x: Double) -> Double { (x + 0.5).rounded(.down) }
func roundTo(_ x: Double, _ decimals: Int) -> Double {
    let factor = pow(10, Double(decimals))
    return jsRound(x * factor) / factor
}
func clamp(_ x: Double, _ low: Double, _ high: Double) -> Double { min(max(x, low), high) }

/// A number as JavaScript prints it: the shortest digits that read back the same, with an exponent only for the very small and very large.
public func jsNumber(_ x: Double) -> String {
    if x.isNaN { return "NaN" }
    if x.isInfinite { return x < 0 ? "-Infinity" : "Infinity" }
    if x == 0 { return "0" }
    let sign = x < 0 ? "-" : ""
    var text = "\(abs(x))"
    var exponent = 0
    if let e = text.firstIndex(of: "e") {
        exponent = Int(text[text.index(after: e)...]) ?? 0
        text = String(text[..<e])
    }
    let parts = text.split(separator: ".", omittingEmptySubsequences: false)
    let whole = String(parts[0]), fraction = parts.count > 1 ? String(parts[1]) : ""
    var digits = whole + fraction
    // The value is 0.digits x 10^point
    var point = whole.count + exponent
    while digits.hasPrefix("0") { digits.removeFirst(); point -= 1 }
    while digits.hasSuffix("0") { digits.removeLast() }
    let n = digits.count
    if point > 21 || point < -5 {
        let e = point - 1
        let tail = n > 1 ? "." + digits.dropFirst() : ""
        return sign + String(digits.prefix(1)) + tail + "e" + (e < 0 ? "-" : "+") + String(abs(e))
    }
    if point <= 0 { return sign + "0." + String(repeating: "0", count: -point) + digits }
    if n <= point { return sign + digits + String(repeating: "0", count: point - n) }
    return sign + String(digits.prefix(point)) + "." + String(digits.dropFirst(point))
}

struct FuzzRange {
    let low: Double, high: Double

    init(interval: Double, elapsedDays: Double, maximum: Double) {
        var delta = 1.0
        for (start, end, factor) in [(2.5, 7.0, 0.15), (7.0, 20.0, 0.1), (20.0, Double.infinity, 0.05)] {
            delta += factor * max(min(interval, end) - start, 0)
        }
        let capped = min(interval, maximum)
        let top = min(jsRound(capped + delta), maximum)
        var bottom = max(2, jsRound(capped - delta))
        if capped > elapsedDays { bottom = max(bottom, elapsedDays + 1) }
        low = min(bottom, top)
        high = top
    }

    func pick(_ share: Double) -> Double { (share * (high - low + 1) + low).rounded(.down) }
}
