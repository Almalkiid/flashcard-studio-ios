import Foundation

// The schedule comment under a question: <!--SR:!fsrs,due,interval,...-->, one part per card.

public struct CardMeta: Equatable, Sendable {
    public var id: String?
    public var suspended = false
    /// The day the card comes back, as YYYY-MM-DD
    public var buryUntil: String?
    /// 1 to 7, or 0 for none
    public var flag = 0
    public var leech = false
    /// Marks another version wrote, kept as they are
    var extras: [String] = []

    public init() {}

    var matters: Bool { suspended || buryUntil != nil || flag > 0 || leech || !extras.isEmpty }

    var tokens: String {
        var tokens: [String] = []
        if let id { tokens.append("id=" + id) }
        if suspended { tokens.append("susp") }
        if let buryUntil { tokens.append("bury=" + buryUntil) }
        if flag > 0 { tokens.append("flag=\(flag)") }
        if leech { tokens.append("leech") }
        return (tokens + extras).map { "," + $0 }.joined()
    }

    public static func newId() -> String { String((0..<6).map { _ in "0123456789abcdefghijklmnopqrstuvwxyz".randomElement()! }) }
}

/// One card's part of the comment.
struct Segment {
    /// The schedule as the note wrote it, so a card that was not answered is written back unchanged
    var written: String
    var schedule: FsrsState?
    var meta = CardMeta()

    static let empty = "fsrs,-,0,0,0,0,0,0,0,-"
    private static let body = Pattern(#"<!--SR:(.+?)-->"#)
    private static let idToken = Pattern(#"^[0-9a-z]{1,16}\z"#)
    private static let dayToken = Pattern(#"^\d{4}-\d{2}-\d{2}\z"#)

    static func all(_ question: String) -> [Segment] {
        guard let comment = body.first(question)?[1] else { return [] }
        return comment.split(on: "!").map(\.trimmed).filter { !$0.isEmpty }.map(Segment.init)
    }

    init(_ text: String) {
        let raw = text.split(on: ",")
        let isFsrs = raw[0].same(as: "fsrs"), size = isFsrs ? 10 : 3
        var fixed = raw.prefix(size).map(\.trimmed)
        if isFsrs {
            schedule = Self.fsrs(raw.map(\.trimmed))
            if schedule == nil, fixed.count < size { fixed = Self.empty.split(on: ",") }
            if let schedule, fixed.count < size || schedule.fsrs7 != nil { fixed = [schedule.written] }
        } else {
            schedule = Self.sm2(fixed)
            if fixed.count < size { fixed = Self.empty.split(on: ",") }
        }
        written = fixed.joined(separator: ",")
        for token in raw.dropFirst(size).map(\.trimmed) where !token.isEmpty && !token.hasPrefix("f7=") {
            let value = token.cut(at: "=")?.after ?? ""
            if token == "susp" { meta.suspended = true }
            else if token == "leech" { meta.leech = true }
            else if token.hasPrefix("id="), Self.idToken.matches(value) { meta.id = value }
            else if token.hasPrefix("flag="), let flag = Int(value), (1...7).contains(flag), value.count == 1 { meta.flag = flag }
            else if token.hasPrefix("bury="), Self.dayToken.matches(value) { meta.buryUntil = value }
            else { meta.extras.append(token) }
        }
    }

    private static let numberStart = Pattern(#"^[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?"#)
    private static func number(_ text: String) -> Double? { numberStart.first(text)?[0].flatMap(Double.init) }

    private static func fsrs(_ fields: [String]) -> FsrsState? {
        guard fields.count >= 9, let due = Day.instant(fields[1]) else { return nil }
        let n = fields[2...8].compactMap(number)
        // A number too large to be real is not a schedule
        guard n.count == 7, n.allSatisfy({ abs($0) < 1e9 }), let state = LearningState(rawValue: Int(n[3])) else { return nil }
        let last = fields.count > 9 ? Day.instant(fields[9]) : nil
        var card = FsrsState(due: due, interval: n[0], stability: n[1], difficulty: n[2], state: state, reps: n[4].rounded(.towardZero),
                             lapses: n[5].rounded(.towardZero), learningSteps: n[6].rounded(.towardZero), lastReview: last)
        // The traces hold only while the rest of the schedule is the one they were written with
        if let token = fields.dropFirst(10).first(where: { $0.hasPrefix("f7=") }) {
            let parts = token.dropFirst(3).split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            if parts.count == 6, parts[2] == fields[3], parts[3] == fields[4], parts[4] == fields[6], parts[5] == (last.map(jsNumber) ?? "-"),
               let slow = Double(parts[0]), let fast = Double(parts[1]), slow > 0, fast > 0, slow.isFinite, fast.isFinite {
                card.fsrs7 = Traces(stability: slow, stabilityFast: fast)
            }
        }
        return card
    }

    /// An SM-2 schedule (due day, interval, ease) as the FSRS card it becomes.
    private static func sm2(_ fields: [String]) -> FsrsState? {
        guard fields.count == 3, let interval = number(fields[1]), abs(interval) < 1e6, let ease = number(fields[2]), let day = Day.sm2(fields[0]),
              day != "2000-01-01", let due = Day.start(day) else { return nil }
        let days = max(1, jsRound(interval == 0 ? 1 : interval))
        let share = (clamp(ease, 130, 370) - 130) / 240
        return FsrsState(due: due, interval: days, stability: days, difficulty: 10 - share * 9, state: .review, reps: jsRound(log2(days + 1)),
                         lastReview: Day.start(Day.adding(-Int(days), to: day)))
    }
}

extension FsrsState {
    /// As in the comment, without the "!" in front.
    var written: String {
        var fields = ["fsrs", Day.iso(due), jsNumber(interval), jsNumber(stability), jsNumber(difficulty), String(state.rawValue), jsNumber(reps),
                      jsNumber(lapses), jsNumber(learningSteps), lastReview.map(Day.iso) ?? "-"]
        if let fsrs7 {
            fields.append("f7=" + [jsNumber(fsrs7.stability), jsNumber(fsrs7.stabilityFast), jsNumber(stability), jsNumber(difficulty),
                                   jsNumber(reps), lastReview.map(jsNumber) ?? "-"].joined(separator: ":"))
        }
        return fields.joined(separator: ",")
    }
}

/// Calendar days as YYYY-MM-DD in the phone's time zone, always in the Gregorian calendar.
public enum Day {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }

    private static func civil(_ days: Int) -> (Int, Int, Int) {
        let z = days + 719_468, era = (z >= 0 ? z : z - 146_096) / 146_097, doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365, doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153, month = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (month <= 2 ? 1 : 0), month, doy - (153 * mp + 2) / 5 + 1)
    }
    private static func days(_ y: Int, _ m: Int, _ d: Int) -> Int {
        let year = m <= 2 ? y - 1 : y, era = (year >= 0 ? year : year - 399) / 400, yoe = year - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }
    private static func text(_ y: Int, _ m: Int, _ d: Int) -> String { String(format: "%04d-%02d-%02d", y, m, d) }

    static func iso(_ time: Millis) -> String {
        let day = (time / dayMs).rounded(.down), rest = Int(time - day * dayMs), (y, m, d) = civil(Int(day))
        return text(y, m, d) + String(format: "T%02d:%02d:%02d.%03dZ", rest / 3_600_000, rest / 60_000 % 60, rest / 1000 % 60, rest % 1000)
    }

    private static let isoText = Pattern(#"^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::(\d{2})(?:[.,](\d{1,9}))?)?(Z|[+-]\d{2}:?\d{2})?)?\z"#)

    static func instant(_ text: String) -> Millis? {
        guard let p = isoText.first(text), let y = Int(p[1]!), let m = Int(p[2]!), let d = Int(p[3]!), (1...12).contains(m), (1...31).contains(d) else { return nil }
        let (h, min, s) = (Int(p[4] ?? "0")!, Int(p[5] ?? "0")!, Int(p[6] ?? "0")!)
        guard h < 24, min < 60, s < 60, civil(days(y, m, d)) == (y, m, d) else { return nil }
        let ms = Int((p[7] ?? "0").padding(toLength: 3, withPad: "0", startingAt: 0).prefix(3))!
        let inDay = Double(((h * 60 + min) * 60 + s) * 1000 + ms)
        guard let zone = p[8] else { return start(self.text(y, m, d)).map { $0 + inDay } }
        let digits = zone.filter(\.isNumber)
        let offset = zone == "Z" ? 0 : (Int(digits.prefix(2))! * 60 + Int(digits.suffix(2))!) * (zone.hasPrefix("-") ? -1 : 1)
        return Double(days(y, m, d)) * dayMs + inDay - Double(offset) * 60_000
    }

    private static let dayFirst = Pattern(#"^(\d{2})-(\d{2})-(\d{4})\z"#)
    private static let yearFirst = Pattern(#"^(\d{4}-\d{2}-\d{2})(?:-\d{2}-\d{2})?\z"#)
    static func sm2(_ text: String) -> String? {
        let day = yearFirst.first(text)?[1] ?? dayFirst.first(text).map { "\($0[3]!)-\($0[2]!)-\($0[1]!)" }
        return day.flatMap { start($0) == nil ? nil : $0 }
    }

    private static func parts(_ day: String) -> (Int, Int, Int)? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]), civil(days(p[0], p[1], p[2])) == (p[0], p[1], p[2]) else { return nil }
        return (p[0], p[1], p[2])
    }
    /// The first moment of the day.
    public static func start(_ day: String) -> Millis? {
        guard let (y, m, d) = parts(day), let date = calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12)) else { return nil }
        return (calendar.startOfDay(for: date).timeIntervalSince1970 * 1000).rounded()
    }
    public static func adding(_ count: Int, to day: String) -> String {
        guard let (y, m, d) = parts(day) else { return day }
        let (a, b, c) = civil(days(y, m, d) + count)
        return text(a, b, c)
    }
    public static func of(_ time: Millis) -> String {
        let p = calendar.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: time / 1000))
        return text(p.year!, p.month!, p.day!)
    }
}
