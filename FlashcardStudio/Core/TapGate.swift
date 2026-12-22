/// Lets one tap through and drops another right behind it. After a tap a new button is often in the same place, so the second
/// half of a double tap would press that one too.
public struct TapGate {
    private var last: ContinuousClock.Instant?

    public init() {}

    public mutating func pass(_ now: ContinuousClock.Instant = .now) -> Bool {
        if let last, last.duration(to: now) < .milliseconds(500) { return false }
        last = now
        return true
    }
}
