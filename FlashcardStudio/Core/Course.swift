import Foundation

/// A deck to study as a whole, such as "Law Part 2", with its units inside.
public struct Course: Identifiable {
    public let deck: Deck
    public let title: String
    public var id: String { deck.id }

    /// The courses in the folders. A folder that only sorts other folders (such as "Law" with its parts) is passed through.
    public static func all(in root: Deck) -> [Course] {
        func read(_ deck: Deck) -> [Course] {
            let hasOwnNotes = deck.notes.contains { $0.folders.count == deck.path.count }
            let holdsUnits = deck.path.count == 1 ? deck.decks.allSatisfy(\.decks.isEmpty) : deck.decks.contains(where: \.decks.isEmpty)
            if deck.decks.isEmpty || hasOwnNotes || holdsUnits { return [Course(deck: deck, title: title(deck.path))] }
            return deck.decks.flatMap(read)
        }
        return root.decks.flatMap(read)
    }

    private static let numbered = Pattern(#"^(?i:(part|unit|level|book|section|chapter|year|grade|volume|module|term|week))\s*(\d+)\z"#)

    /// "Law/Part2" is "Law Part 2": a name that is only a number says nothing without its folder.
    static func title(_ path: [String]) -> String {
        guard let name = path.last else { return "" }
        guard let parts = numbered.first(name), path.count > 1 else { return name }
        return "\(path[path.count - 2]) \(parts[1]!) \(parts[2]!)"
    }

    /// Whether a deck, or an answer's deck, is this course or inside it.
    public func holds(_ id: String) -> Bool { id == self.id || id.hasPrefix(self.id + "/") }
}

/// How much of a deck has been started and how much is known.
public struct Progress: Equatable, Sendable {
    public var total = 0, started = 0
    public init(_ cards: [Card]) {
        total = cards.count
        started = cards.filter { $0.schedule.map { $0.state != .new } ?? false }.count
    }
    public var share: Double { total == 0 ? 0 : Double(started) / Double(total) }
}

/// The new cards a day that finish a course before its exam.
public struct ExamPace: Equatable, Sendable {
    public let newCards: Int
    /// Days until the exam, today not counted
    public let daysLeft: Int
    /// The last day for new cards; after it there are only reviews
    public let lastNewDay: String

    /// Nil once the exam day has come. The number stays the same all day: what was started today is counted back in.
    public init?(exam: String, new: Int, startedToday: Int, today: String) {
        guard let from = Day.start(today), let to = Day.start(exam) else { return nil }
        daysLeft = Int(((to - from) / dayMs).rounded())
        guard daysLeft > 0 else { return nil }
        // The last week is for reviews, when there is time for that
        let days = daysLeft > 14 ? daysLeft - 7 : daysLeft
        newCards = Int((Double(new + startedToday) / Double(days)).rounded(.up))
        lastNewDay = Day.adding(days - 1, to: today)
    }
}

public enum Weak {
    /// Cards answered Again in the last 14 days, or forgotten three times or more; the most forgotten first.
    public static func cards(_ cards: [Card], history: [LogEntry], now: Millis) -> [Card] {
        var again: [String: Int] = [:]
        for entry in history where entry.r == 1 && entry.t >= now - 14 * dayMs && !entry.c.isEmpty { again[entry.c, default: 0] += 1 }
        func score(_ card: Card) -> Double { (card.schedule?.lapses ?? 0) + Double(card.meta.id.flatMap { again[$0] } ?? 0) }
        return cards.filter { card in
            ReviewSession.isAvailable(card, now) && ((card.meta.id.map { again[$0] != nil } ?? false) || (card.schedule?.lapses ?? 0) >= 3)
        }
        .map { (score($0), $0) }.sorted { $0.0 > $1.0 }.map(\.1)
    }
}
