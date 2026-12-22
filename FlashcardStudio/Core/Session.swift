import Foundation

/// Where notes and the history are kept. An edit reads the file again first, so a change made elsewhere is never lost.
public protocol NoteStorage: AnyObject {
    /// Gives the file's text now, and saves what comes back; false when nothing came back.
    func edit(_ path: String, _ change: (String) -> String?) throws -> Bool
    func record(_ entry: LogEntry) throws
    func unrecord(_ entry: LogEntry) throws
}

public struct ReviewSettings: Equatable, Sendable {
    public var schedule = ScheduleSettings()
    public var limits = DailyLimits()
    /// Learning cards due within this many minutes are asked early when nothing else is left
    public var learnAhead = 20.0
    /// Forgotten this many times, a card is set aside; 0 for never
    public var leechAfter = 8
    /// New cards come in the order of the notes; otherwise shuffled by the day
    public var newInOrder = false
    public init() {}
}

extension NoteStorage {
    /// Saves a change to a question; the note in memory follows only once the file is written.
    func save(_ question: Question, _ change: (String) -> Note.Change?) throws -> Bool {
        var made: Note.Change?
        guard try edit(question.note.path, { made = change($0); return made?.text }) else { return false }
        made?.apply()
        return true
    }
    func save(_ card: Card, newId: () -> String = CardMeta.newId) throws -> Bool {
        let question = card.question
        return try save(question) { question.note.change(question, in: $0, with: question.forNote(sameLine: false, newId: newId)) }
    }

    /// Lets a card that was set aside be asked again. False when the note has changed.
    public func bringBack(_ card: Card) throws -> Bool {
        let meta = card.meta
        card.meta.suspended = false
        card.meta.leech = false
        var saved = false
        defer { if !saved { card.meta = meta } }
        saved = try save(card)
        return saved
    }
}

public enum AnswerResult: Equatable, Sendable {
    case saved
    /// Saved, and the card was set aside because it keeps being forgotten
    case setAside
    /// The question is no longer in its note as it was read, so nothing was changed
    case noteChanged
}

/// One sitting with the cards of a deck: which card is next, and what an answer does. The rules are the plugin's review-session.ts.
public final class ReviewSession {
    public private(set) var current: Card?
    public private(set) var answers: [Grade: FsrsState] = [:]
    public private(set) var answered = 0
    public var canUndo: Bool { !undo.isEmpty }

    private struct Undo {
        let card: Card, before: FsrsState?, written: String?, meta: CardMeta, text: String, after: String, entry: LogEntry?
    }

    private let settings: ReviewSettings
    private let scheduler: Scheduler
    private let storage: NoteStorage
    private let now: () -> Millis
    private let newId: () -> String
    /// Cards do not keep their notes in memory, so the sitting does
    private let notes: [Note]
    private var queue: [Card] = []
    private var waiting: [Card] = []
    private var history: [LogEntry]
    private var today = TodayCounts([], since: 0)
    private var day = ""
    private var undo: [Undo] = []
    private var last: Card?
    /// When the dates on the buttons were worked out, and when the card came on screen
    private var shownAt: Millis = 0
    private var askedAt: Millis = 0
    /// Practice: the cards are only shown again, and nothing is saved
    public let isPractice: Bool

    /// Shows these cards until each is known once. Their schedules do not change.
    public init(practising cards: [Card], notes: [Note], settings: ReviewSettings, storage: NoteStorage,
                now: @escaping () -> Millis = { (Date().timeIntervalSince1970 * 1000).rounded(.down) }) {
        self.settings = settings
        self.storage = storage
        self.notes = notes
        self.now = now
        newId = CardMeta.newId
        history = []
        scheduler = Scheduler(settings.schedule)
        isPractice = true
        queue = cards
        advance()
    }

    public init(notes: [Note], settings: ReviewSettings, history: [LogEntry], storage: NoteStorage,
                now: @escaping () -> Millis = { (Date().timeIntervalSince1970 * 1000).rounded(.down) },
                newId: @escaping () -> String = CardMeta.newId) {
        self.settings = settings
        self.storage = storage
        self.notes = notes
        self.now = now
        self.newId = newId
        self.history = history
        scheduler = Scheduler(settings.schedule)
        isPractice = false
        advance()
    }

    /// Takes the cards of the day, at the start and again when a sitting goes on past midnight.
    private func fill() {
        let time = now(), cards = notes.flatMap(\.cards)
        day = Day.of(time)
        today = TodayCounts(history, since: Day.start(Day.of(time)) ?? time)
        queue = Self.order(cards.filter { Self.isAvailable($0, time) && ($0.schedule == nil || $0.schedule!.due <= time) }, day: Day.of(time), newInOrder: settings.newInOrder)
        // Steps begun earlier today come back in this sitting
        waiting = cards.filter { Self.isAvailable($0, time) && $0.schedule.map { $0.interval < 1 && $0.due > time && $0.state != .new } ?? false }
    }

    static func isAvailable(_ card: Card, _ time: Millis) -> Bool {
        !card.meta.suspended && !(card.meta.buryUntil.map { Day.of(time) < $0 } ?? false)
    }

    /// Learning steps first, then reviews, then new cards; shuffled by the day, so the order stays the same all day.
    static func order(_ cards: [Card], day: String, newInOrder: Bool = false) -> [Card] {
        func rank(_ card: Card) -> Int { card.schedule == nil || card.schedule!.state == .new ? 2 : card.schedule!.state == .review ? 1 : 0 }
        let cards = cards.enumerated().map { ($0, $1) }
        return cards.map { at, card in (rank(card), card.schedule.flatMap { $0.state != .review && !(newInOrder && $0.state == .new) ? $0.due : nil } ?? 0,
                                       newInOrder && rank(card) == 2 ? String(format: "%014d", at) : cyrb53("\(day)|\(card.question.hash)|\(card.index)"), card) }
            .sorted { ($0.0, $0.1, $0.2) < ($1.0, $1.1, $1.2) }.map(\.3)
    }

    private func isNew(_ card: Card) -> Bool { card.schedule == nil || card.schedule!.state == .new }

    private func isOverLimit(_ card: Card) -> Bool {
        guard settings.limits.on, !isPractice else { return false }
        if isNew(card) { return today.newDone >= settings.limits.newCards }
        return card.schedule!.state == .review && !today.counted(card.meta.id) && today.reviewsDone >= settings.limits.reviews
    }

    /// Cards left today, within the limits.
    public var left: (new: Int, learning: Int, reviews: Int) {
        isPractice ? (0, 0, queue.count) : Self.counts(queue + waiting, today: today, limits: settings.limits)
    }

    /// The cards of a deck to study today.
    public static func due(_ cards: [Card], history: [LogEntry], limits: DailyLimits, learnAhead: Double = 20, now: Millis) -> (new: Int, learning: Int, reviews: Int) {
        let open = cards.filter { isAvailable($0, now) && ($0.schedule.map { $0.due <= now || ($0.interval < 1 && $0.state != .new && $0.due <= now + learnAhead * 60_000) } ?? true) }
        return counts(open, today: TodayCounts(history, since: Day.start(Day.of(now)) ?? now), limits: limits)
    }

    private static func counts(_ cards: [Card], today: TodayCounts, limits: DailyLimits) -> (new: Int, learning: Int, reviews: Int) {
        let new = cards.filter { $0.schedule == nil || $0.schedule!.state == .new }.count
        let reviews = cards.filter { $0.schedule?.state == .review }
        let again = reviews.filter { today.counted($0.meta.id) }.count
        let learning = cards.count - new - reviews.count
        guard limits.on else { return (new, learning, reviews.count) }
        return (min(new, max(0, limits.newCards - today.newDone)), learning,
                again + min(reviews.count - again, max(0, limits.reviews - today.reviewsDone)))
    }

    /// When the next learning card comes back, if no card can be asked now.
    public var nextLearning: Millis? { current == nil ? waiting.compactMap { $0.schedule?.due }.min() : nil }

    /// Looks for the next card again, as after waiting for a learning step.
    public func advance() {
        let time = now()
        if !isPractice, Day.of(time) != day { fill() }
        let ready = waiting.filter { $0.schedule!.due <= time }.sorted { $0.schedule!.due < $1.schedule!.due }
        waiting.removeAll { card in ready.contains { $0 === card } }
        queue.insert(contentsOf: ready, at: 0)
        // Not the same card twice in a row while there is another
        var next = queue.first { $0 !== last && !isOverLimit($0) } ?? queue.first { !isOverLimit($0) }
        if next == nil {
            let early = waiting.filter { $0.schedule!.due <= time + settings.learnAhead * 60_000 }.sorted { $0.schedule!.due < $1.schedule!.due }
            next = early.first { $0 !== last } ?? early.first
        }
        show(next)
    }

    /// Works the dates out again for a card that has been open for over half an hour.
    public func refreshDates() {
        guard let current, now() - shownAt > 30 * 60_000 else { return }
        let asked = askedAt
        show(current)
        askedAt = asked
    }

    private func show(_ card: Card?) {
        current = card
        answers = [:]
        shownAt = now()
        askedAt = shownAt
        guard let card else { return }
        do {
            answers = try scheduler.answers(card.schedule, now: shownAt, key: isNew(card) && card.schedule != nil ? card.meta.id ?? "" : card.question.note.path)
        } catch {
            // A schedule changed by hand into something impossible: the card starts again as new
            answers = (try? scheduler.answers(nil, now: shownAt, key: card.question.note.path)) ?? [:]
        }
    }

    /// Schedules the card, saves it in its note, then records it. A save that fails changes nothing.
    @discardableResult
    public func answer(_ grade: Grade) throws -> AnswerResult {
        if isPractice {
            guard let card = current else { return .noteChanged }
            remove(card)
            if grade == .again { queue.append(card) }
            answered += 1
            last = card
            advance()
            return .saved
        }
        // Dates worked out long ago no longer fit, as when the phone was put away with a card open
        refreshDates()
        guard let card = current, var next = answers[grade] else { return .noteChanged }
        let time = now(), before = card.schedule, written = card.written, meta = card.meta, text = card.question.original
        // The dates shown on the buttons are kept, counted from the moment of the answer
        next.due += time - shownAt
        next.lastReview = time
        card.schedule = next
        let isLeech = grade == .again && before?.state == .review && settings.leechAfter > 0 && Int(min(next.lapses, 1e9)) >= settings.leechAfter
            && (Int(min(next.lapses, 1e9)) - settings.leechAfter) % max(1, (settings.leechAfter + 1) / 2) == 0
        if isLeech {
            card.meta.leech = true
            card.meta.suspended = true
        }
        func restore() {
            card.schedule = before
            card.written = written
            card.meta = meta
        }
        do {
            guard try storage.save(card, newId: newId) else {
                restore()
                drop(card.question)
                return .noteChanged
            }
        } catch {
            restore()
            throw error
        }
        let entry = LogEntry(card: card, grade: grade, before: before, now: time, took: time - askedAt)
        try? storage.record(entry)
        history.append(entry)
        today.add(entry)
        undo.append(Undo(card: card, before: before, written: written, meta: meta, text: text, after: card.question.original, entry: entry))
        answered += 1
        remove(card)
        if next.interval < 1 && !card.meta.suspended { waiting.append(card) }
        last = card
        advance()
        return isLeech ? .setAside : .saved
    }

    private func remove(_ card: Card) {
        queue.removeAll { $0 === card }
        waiting.removeAll { $0 === card }
    }
    private func drop(_ question: Question) {
        queue.removeAll { $0.question === question }
        waiting.removeAll { $0.question === question }
        advance()
    }

    /// Takes back the last answer or mark: the note, the card and the history are as they were. False when the note has changed since.
    @discardableResult
    public func undoLast() throws -> Bool {
        guard let step = undo.last else { return false }
        let question = step.card.question
        let restored = try question.original.same(as: step.after) && storage.save(question) { question.note.change(question, in: $0, with: step.text) }
        undo.removeLast()
        guard restored else { return false }
        step.card.schedule = step.before
        step.card.written = step.written
        step.card.meta = step.meta
        if let entry = step.entry {
            try? storage.unrecord(entry)
            if let at = history.lastIndex(of: entry) { history.remove(at: at) }
            today = TodayCounts(history, since: Day.start(Day.of(now())) ?? now())
            answered = max(0, answered - 1)
        }
        remove(step.card)
        queue.insert(step.card, at: 0)
        last = nil
        show(step.card)
        return true
    }

    public enum Mark: Equatable, Sendable { case suspend, buryUntilTomorrow, flag(Int) }

    /// Rewords the question on screen. False when the new wording would not be read as the same card.
    public func reword(_ wording: String, syntax: CardSyntax) throws -> Bool {
        guard let question = current?.question else { return false }
        // The step before was written over the old wording, so it cannot be taken back any more
        guard try storage.save(question, { question.note.reword(question, to: wording, in: $0, syntax: syntax) }) else { return false }
        undo.removeAll { $0.card.question === question }
        return true
    }

    /// Sets a mark on the current card. A suspended or buried card leaves the sitting.
    public func mark(_ mark: Mark) throws -> Bool {
        guard let card = current else { return false }
        let meta = card.meta, written = card.written, text = card.question.original
        switch mark {
        case .suspend: card.meta.suspended = true
        case .buryUntilTomorrow: card.meta.buryUntil = Day.adding(1, to: Day.of(now()))
        case .flag(let flag): card.meta.flag = min(max(flag, 0), 7)
        }
        do {
            guard try storage.save(card, newId: newId) else {
                card.meta = meta
                return false
            }
        } catch {
            card.meta = meta
            throw error
        }
        undo.append(Undo(card: card, before: card.schedule, written: written, meta: meta, text: text, after: card.question.original, entry: nil))
        if case .flag = mark { return true }
        remove(card)
        advance()
        return true
    }
}

/// How far away a date is, as on the answer buttons: "10m", "3d", "2.1mo".
public func shortInterval(_ from: Millis, _ to: Millis) -> String {
    let minutes = max(0, (to - from) / 60_000)
    func one(_ x: Double) -> String { jsNumber(roundTo(x, 1)) }
    if minutes < 1 { return "<1m" }
    if minutes < 60 { return "\(Int(jsRound(minutes)))m" }
    if minutes < 1437 { return "\(one(minutes / 60))h" }
    let days = minutes / 1440
    if days < 30 { return "\(Int(max(1, jsRound(days))))d" }
    if days < 365 { return "\(one(days / 30.4375))mo" }
    return "\(one(days / 365.25))y"
}
