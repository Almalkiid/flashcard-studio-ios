import Foundation

public struct Statistics: Equatable, Sendable {
    public var today = 0, streak = 0, total = 0
    /// The share of reviews (not first steps) remembered in the last 30 days; nil before there are any
    public var remembered: Double?
    /// Answers on each of the last 14 days, oldest first
    public var recent: [(day: String, count: Int)] = []
    /// Cards due on each of the next 7 days; today's include what is overdue
    public var coming: [(day: String, count: Int)] = []
    public var new = 0, learning = 0, young = 0, mature = 0, setAside = 0

    public init(cards: [Card], history: [LogEntry], now: Millis) {
        let day = Day.of(now), answers = history.filter { $0.r > 0 }
        let byDay = Dictionary(grouping: answers) { Day.of($0.t) }.mapValues(\.count)
        today = byDay[day] ?? 0
        total = answers.count
        // A day not studied yet does not end the streak
        var at = today > 0 ? day : Day.adding(-1, to: day)
        while byDay[at] != nil { streak += 1; at = Day.adding(-1, to: at) }
        let reviews = answers.filter { $0.isReview && $0.t > now - 30 * dayMs }
        if !reviews.isEmpty { remembered = Double(reviews.filter { $0.r > 1 }.count) / Double(reviews.count) }
        recent = (0..<14).reversed().map { let d = Day.adding(-$0, to: day); return (d, byDay[d] ?? 0) }
        var due: [String: Int] = [:]
        for card in cards {
            if card.meta.suspended { setAside += 1; continue }
            guard let schedule = card.schedule, schedule.state != .new else { new += 1; continue }
            if schedule.state != .review { learning += 1 } else if schedule.interval < 21 { young += 1 } else { mature += 1 }
            due[max(day, Day.of(schedule.due)), default: 0] += 1
        }
        coming = (0..<7).map { let d = Day.adding($0, to: day); return (d, due[d] ?? 0) }
    }

    public static func == (a: Statistics, b: Statistics) -> Bool {
        a.today == b.today && a.streak == b.streak && a.total == b.total && a.remembered == b.remembered && a.new == b.new && a.learning == b.learning
            && a.young == b.young && a.mature == b.mature && a.setAside == b.setAside && a.recent.map(\.count) == b.recent.map(\.count)
            && a.coming.map(\.count) == b.coming.map(\.count)
    }
}
