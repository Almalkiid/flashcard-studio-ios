import XCTest
@testable import FlashcardCore

final class Memory: NoteStorage {
    struct Failure: Error {}
    var files: [String: String], log = "", fails = false, failsLate = false
    init(_ files: [String: String]) { self.files = files }
    func edit(_ path: String, _ change: (String) -> String?) throws -> Bool {
        if fails { throw Failure() }
        guard let new = change(files[path] ?? "") else { return false }
        // As when the disk is full: the new text is known, but not written
        if failsLate { throw Failure() }
        files[path] = new
        return true
    }
    func record(_ entry: LogEntry) throws { log = LogFile.adding(entry, to: log.isEmpty ? nil : log, device: "test") }
    func unrecord(_ entry: LogEntry) throws { log = LogFile.removing(entry, from: log) ?? log }
}

final class SessionTests: XCTestCase {
    private var time = Day.start("2026-03-10")! + 9 * 3_600_000
    private var ids = 0
    private let path = "Trees/Leaves.md"

    private func start(_ text: String, history: [LogEntry] = [], _ change: (inout ReviewSettings) -> Void = { _ in }) -> (ReviewSession, Memory, Note) {
        var settings = ReviewSettings()
        settings.schedule.fuzz = false
        change(&settings)
        let storage = Memory([path: text]), note = Note(path: path, text: text, syntax: CardSyntax())
        let session = ReviewSession(notes: [note], settings: settings, history: history, storage: storage,
                                    now: { self.time }, newId: { self.ids += 1; return "id\(self.ids)" })
        return (session, storage, note)
    }
    private func due(_ id: String, reps: Int = 4, lapses: Int = 0) -> String {
        "<!--SR:!fsrs,2026-03-09T08:00:00.000Z,5,5,5,2,\(reps),\(lapses),0,2026-03-04T08:00:00.000Z,id=\(id)-->"
    }

    func testNewCardTakesItsStepsAndIsSaved() throws {
        let (session, storage, _) = start("Oak::Quercus\n")
        XCTAssertEqual(session.left.new, 1)
        time += 4000
        XCTAssertEqual(try session.answer(.good), .saved)
        XCTAssertTrue(storage.files[path]!.hasPrefix("Oak::Quercus\n<!--SR:!fsrs,"))
        XCTAssertTrue(storage.files[path]!.contains(",id=id1-->"))
        // Nothing else is left, so its step due in 10 minutes is asked early
        XCTAssertNotNil(session.current)
        XCTAssertEqual(session.left.learning, 1)
        XCTAssertEqual(try session.answer(.good), .saved)
        XCTAssertNil(session.current)
        XCTAssertNil(session.nextLearning)
        let saved = Note(path: path, text: storage.files[path]!, syntax: CardSyntax()).questions[0].cards[0]
        XCTAssertEqual(saved.schedule?.state, .review)
        XCTAssertNotNil(saved.schedule?.fsrs7)
        let log = LogFile.read(storage.log)
        XCTAssertEqual(log.map(\.n), [1, nil])
        XCTAssertEqual(log[0].ms, 4000)
        XCTAssertEqual(log[0].dk, "Trees")
    }

    func testAnswerKeepsTheDateShown() throws {
        let (session, _, note) = start("Oak::Quercus\n" + due("a") + "\n")
        let shown = session.answers[.good]!
        time += 60_000
        try session.answer(.good)
        XCTAssertEqual(note.questions[0].cards[0].schedule?.due, shown.due + 60_000)
        XCTAssertEqual(note.questions[0].cards[0].schedule?.interval, shown.interval)
    }

    func testCardLeftOpenGetsFreshDates() throws {
        let text = "Oak::Quercus\n" + due("a") + "\n"
        let (session, storage, note) = start(text)
        time += 3 * dayMs
        let (fresh, _, _) = start(text)
        session.refreshDates()
        XCTAssertEqual(session.answers[.good], fresh.answers[.good])
        try session.answer(.good)
        XCTAssertEqual(note.cards[0].schedule?.due, fresh.answers[.good]?.due)
        XCTAssertEqual(LogFile.read(storage.log)[0].ms, 60_000)
    }

    func testUndoPutsBackTheNoteTheCardAndTheHistory() throws {
        let text = "Oak::Quercus  \n\nElm::Ulmus\n" + due("e") + "\n\n- list\n"
        let (session, storage, _) = start(text)
        let first = session.current
        let empty = LogFile.header("test")
        try session.answer(.again)
        try session.answer(.easy)
        XCTAssertNotEqual(storage.files[path], text)
        XCTAssertTrue(try session.undoLast())
        XCTAssertTrue(try session.undoLast())
        XCTAssertEqual(storage.files[path], text)
        XCTAssertEqual(storage.log, empty)
        XCTAssertTrue(session.current === first)
        XCTAssertFalse(session.canUndo)
        XCTAssertEqual(session.left.new, 1)
        XCTAssertEqual(session.left.reviews, 1)
    }

    func testFailedSaveChangesNothing() throws {
        let text = "Oak::Quercus\n" + due("a") + "\n"
        let (session, storage, note) = start(text)
        let card = note.questions[0].cards[0], before = card.schedule
        storage.fails = true
        XCTAssertThrowsError(try session.answer(.good))
        XCTAssertEqual(card.schedule, before)
        XCTAssertTrue(session.current === card)
        XCTAssertEqual(storage.log, "")
        storage.fails = false
        XCTAssertEqual(try session.answer(.good), .saved)
    }

    func testRetryAfterAFailedWriteIsSaved() throws {
        let text = "Oak:::Quercus\n"
        let (session, storage, _) = start(text)
        storage.failsLate = true
        XCTAssertThrowsError(try session.answer(.good))
        XCTAssertThrowsError(try session.mark(.flag(2)))
        XCTAssertThrowsError(try session.reword("Oak tree:::Quercus", syntax: CardSyntax()))
        storage.failsLate = false
        XCTAssertEqual(storage.files[path], text)
        XCTAssertEqual(try session.answer(.good), .saved)
        storage.failsLate = true
        XCTAssertThrowsError(try session.undoLast())
        storage.failsLate = false
        XCTAssertTrue(try session.undoLast())
        XCTAssertEqual(storage.files[path], text)
    }

    func testAnOlderReadingNeverReplacesANewerSchedule() throws {
        let (first, storage, _) = start("Oak::Quercus\n\nElm::Ulmus\n")
        let old = Note(path: path, text: storage.files[path]!, syntax: CardSyntax())
        try first.answer(.easy)
        try first.answer(.easy)
        let saved = storage.files[path]
        let second = ReviewSession(notes: [old], settings: ReviewSettings(), history: [], storage: storage, now: { self.time })
        XCTAssertEqual(try second.answer(.again), .noteChanged)
        XCTAssertEqual(storage.files[path], saved)
    }

    func testBlanksReadTheOtherWayAreNotAsked() {
        func comment(_ n: Int) -> String { "<!--SR:" + (0..<n).map { "!fsrs,2026-03-09T08:00:00.000Z,5,5,5,2,4,0,0,2026-03-04T08:00:00.000Z,id=a\($0)" }.joined() + "-->" }
        var plain = CardSyntax()
        plain.clozePatterns.removeAll { $0 == CardSyntax.highlight }
        func asked(_ n: Int, _ syntax: CardSyntax) -> Int { Note(path: path, text: "The ==heart== pumps {{blood}}.\n" + (n == 0 ? "" : comment(n) + "\n"), syntax: syntax).cards.count }
        XCTAssertEqual(asked(2, CardSyntax()), 2)
        XCTAssertEqual(asked(2, plain), 0)
        XCTAssertEqual(asked(0, CardSyntax()), 2)
        XCTAssertEqual(asked(1, plain), 0)
        XCTAssertEqual(asked(1, CardSyntax()), 0)
        XCTAssertEqual(asked(3, CardSyntax()), 0)
        XCTAssertEqual(Note(path: path, text: "Code a == b and {{blood}}.\n" + comment(1), syntax: plain).cards.count, 1)
    }

    func testIndentedCommentDoesNotBlockSaving() throws {
        let (session, storage, _) = start("  Oak::Quercus\n  " + due("a") + "\n")
        XCTAssertEqual(try session.answer(.easy), .saved)
        XCTAssertTrue(storage.files[path]!.hasSuffix("  " + due("a") + "\n"))
    }

    func testImpossibleNumbersDoNotCrash() throws {
        let huge = "99999999999999999999"
        for comment in ["!2026-01-01,\(huge),250", "!fsrs,2026-03-09T08:00:00.000Z,5,5,5,\(huge),4,0,0,2026-03-04T08:00:00.000Z",
                        "!fsrs,2026-03-09T08:00:00.000Z,5,5,5,2,4,\(huge),0,2026-03-04T08:00:00.000Z"] {
            let (session, _, note) = start("Oak::Quercus\n<!--SR:\(comment)-->\n")
            try session.answer(.again)
            _ = Statistics(cards: note.cards, history: [], now: time)
        }
    }

    func testSittingGoesOnPastMidnight() throws {
        let (session, _, _) = start("A::1\n\nB::2\n\nC::3\n\nD::4\n") { $0.limits.newCards = 1 }
        try session.answer(.easy)
        XCTAssertNil(session.current)
        time += dayMs
        session.advance()
        XCTAssertNotNil(session.current)
        XCTAssertEqual(session.left.new, 1)
        try session.answer(.easy)
        XCTAssertNil(session.current)
    }

    func testMarksCanBeUndoneAndCardsBroughtBack() throws {
        let text = "Oak:::Quercus\n"
        let (session, storage, note) = start(text) { $0.limits.newCards = 1 }
        try session.answer(.easy)
        XCTAssertNil(session.current)
        XCTAssertTrue(try session.undoLast())
        XCTAssertTrue(try session.mark(.flag(2)))
        XCTAssertTrue(try session.mark(.suspend))
        // The other side takes the place under the limit
        XCTAssertNotNil(session.current)
        XCTAssertTrue(try session.undoLast())
        XCTAssertTrue(try session.undoLast())
        XCTAssertEqual(storage.files[path], text)
        XCTAssertTrue(try session.mark(.suspend))
        let card = try XCTUnwrap(note.cards.first { $0.meta.suspended })
        XCTAssertTrue(try storage.bringBack(card))
        XCTAssertFalse(storage.files[path]!.contains("susp"))
    }

    func testStepsFarAwayAreNotCountedAsReady() {
        let text = "A::1\n<!--SR:!fsrs,\(Day.iso(time + 40 * 60_000)),0,1,5,1,1,0,1,\(Day.iso(time - 60_000)),id=a-->\n"
        let (session, _, note) = start(text)
        XCTAssertNil(session.current)
        XCTAssertNotNil(session.nextLearning)
        XCTAssertEqual(ReviewSession.due(note.cards, history: [], limits: DailyLimits(), now: time).learning, 0)
        XCTAssertEqual(ReviewSession.due(note.cards, history: [], limits: DailyLimits(), now: time + 25 * 60_000).learning, 1)
    }

    func testQuestionEditedElsewhereIsLeftAlone() throws {
        let (session, storage, _) = start("Oak::Quercus\n\nElm::Ulmus\n")
        let asked = session.current!.front, other = asked == "Oak" ? "Elm::Ulmus" : "Oak::Quercus"
        storage.files[path] = "Rewritten::question\n\n" + other + "\n"
        XCTAssertEqual(try session.answer(.good), .noteChanged)
        XCTAssertEqual(storage.files[path], "Rewritten::question\n\n" + other + "\n")
        XCTAssertEqual(try session.answer(.good), .saved)
        XCTAssertTrue(storage.files[path]!.hasPrefix("Rewritten::question\n\n" + other + "\n<!--SR:"))
    }

    func testTextAddedElsewhereIsKept() throws {
        let (session, storage, _) = start("Oak::Quercus\n")
        storage.files[path] = "New first line\n\nOak::Quercus\n\nMore\n"
        XCTAssertEqual(try session.answer(.easy), .saved)
        XCTAssertTrue(storage.files[path]!.hasPrefix("New first line\n\nOak::Quercus\n<!--SR:"))
        XCTAssertTrue(storage.files[path]!.hasSuffix("-->\n\nMore\n"))
    }

    func testDailyLimits() throws {
        let news = (1...5).map { "New \($0)::x" }, reviews = (1...4).map { "Old \($0)::x\n" + due("r\($0)") }
        let (session, _, _) = start((news + reviews).joined(separator: "\n\n")) { $0.limits.newCards = 2; $0.limits.reviews = 3 }
        XCTAssertEqual(session.left.new, 2)
        XCTAssertEqual(session.left.reviews, 3)
        var asked = 0
        while session.current != nil { try session.answer(.easy); asked += 1 }
        XCTAssertEqual(asked, 5)
    }

    func testLimitsCountWhatWasDoneEarlierToday() throws {
        let (first, storage, _) = start("A::1\n\nB::2\n\nC::3\n") { $0.limits.newCards = 2 }
        try first.answer(.easy)
        let history = LogFile.read(storage.log)
        let note = Note(path: path, text: storage.files[path]!, syntax: CardSyntax())
        var limits = DailyLimits()
        limits.newCards = 2
        XCTAssertEqual(ReviewSession.due(note.questions.flatMap(\.cards), history: history, limits: limits, now: time).new, 1)
        XCTAssertEqual(ReviewSession.due(note.questions.flatMap(\.cards), history: history, limits: limits, now: time + dayMs).new, 2)
    }

    func testForgottenCardComesBackAfterAnother() throws {
        let (session, _, _) = start("A::1\n" + due("a") + "\n\nB::2\n" + due("b") + "\n")
        let first = session.current
        try session.answer(.again)
        XCTAssertFalse(session.current === first)
        time += 11 * 60_000
        try session.answer(.good)
        XCTAssertTrue(session.current === first)
    }

    func testCardThatIsAlwaysForgottenIsSetAside() throws {
        let (session, storage, _) = start("A::1\n" + due("a", lapses: 7) + "\n")
        XCTAssertEqual(try session.answer(.again), .setAside)
        XCTAssertNil(session.current)
        XCTAssertTrue(storage.files[path]!.contains(",id=a,susp,leech-->"))
        XCTAssertTrue(try session.undoLast())
        XCTAssertFalse(storage.files[path]!.contains("susp"))
        XCTAssertNotNil(session.current)
    }

    func testBuriedAndSuspendedCardsAreNotAsked() throws {
        let (session, storage, _) = start("A::1\n\nB::2\n\nC::3 \n")
        XCTAssertTrue(try session.mark(.buryUntilTomorrow))
        XCTAssertTrue(try session.mark(.suspend))
        XCTAssertEqual(session.left.new, 1)
        let cards = Note(path: path, text: storage.files[path]!, syntax: CardSyntax()).questions.flatMap(\.cards)
        XCTAssertEqual(ReviewSession.due(cards, history: [], limits: DailyLimits(), now: time).new, 1)
        XCTAssertEqual(ReviewSession.due(cards, history: [], limits: DailyLimits(), now: time + dayMs).new, 2)
    }

    func testStepsOfTodayComeBackInTheNextSitting() throws {
        let (session, storage, _) = start("A::1\n\nB::2\n")
        try session.answer(.again)
        let note = Note(path: path, text: storage.files[path]!, syntax: CardSyntax())
        let next = ReviewSession(notes: [note], settings: ReviewSettings(), history: LogFile.read(storage.log), storage: storage, now: { self.time })
        XCTAssertEqual(next.left.learning, 1)
        XCTAssertEqual(next.left.new, 1)
    }

    func testStatistics() throws {
        let (session, storage, note) = start("A::1\n" + due("a") + "\n\nB::2\n\nC::3\n")
        try session.answer(.good)
        let stats = Statistics(cards: note.questions.flatMap(\.cards), history: LogFile.read(storage.log), now: time)
        XCTAssertEqual(stats.today, 1)
        XCTAssertEqual(stats.streak, 1)
        XCTAssertEqual(stats.remembered, 1)
        XCTAssertEqual(stats.new, 2)
        XCTAssertEqual(stats.young + stats.mature, 1)
        XCTAssertEqual(stats.recent.count, 14)
        XCTAssertEqual(stats.coming.count, 7)
    }

    func testIntervalsOnButtons() {
        for (minutes, text) in [(0.5, "<1m"), (10, "10m"), (90, "1.5h"), (1439.9, "1d"), (1440, "1d"), (1440 * 12, "12d"), (1440 * 61, "2mo"), (1440 * 731, "2y")] {
            XCTAssertEqual(shortInterval(0, minutes * 60_000), text)
        }
    }
}
