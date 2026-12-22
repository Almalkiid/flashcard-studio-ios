import XCTest
@testable import FlashcardCore

final class CourseTests: XCTestCase {
    private let syntax = CardSyntax()
    private func note(_ path: String, _ text: String = "a::b\n") -> Note { Note(path: path, text: text, syntax: CardSyntax()) }
    private let time = Day.start("2026-03-10")! + 9 * 3_600_000
    private func due(_ id: String, _ last: String = "2026-03-04", lapses: Int = 0) -> String {
        "<!--SR:!fsrs,2026-03-09T08:00:00.000Z,5,5,5,2,4,\(lapses),0,\(last)T08:00:00.000Z,id=\(id)-->"
    }

    func testCoursesAreFoundUnderTheFoldersThatSortThem() {
        let root = Deck(notes: [note("Cards/Exam/Part1/Unit 01/a.md"), note("Cards/Exam/Part2/Unit 01/a.md"), note("Cards/Exam/Part2/Unit 02/a.md"),
                                note("Cards/Law/Domain 1/a.md"), note("Cards/Law/Domain 2/Rule 1/a.md"), note("Cards/Maths/a.md"),
                                note("Sample/Space/a.md"), note("Sample/Trees/a.md"), note("My cards/New cards.md")])
        XCTAssertEqual(Course.all(in: root).map(\.title), ["Exam Part 1", "Exam Part 2", "Law", "Maths", "My cards", "Sample"])
        let two = Course.all(in: root)[1]
        XCTAssertEqual(two.deck.decks.map(\.name), ["Unit 01", "Unit 02"])
        XCTAssertTrue(two.holds("Cards/Exam/Part2/Unit 01"))
        XCTAssertFalse(two.holds("Cards/Exam/Part20"))
    }

    func testANoteBesideTheFoldersIsNotLost() {
        let root = Deck(notes: [note("Cards/Loose.md"), note("Cards/Exam/Part 1/Unit 1/a.md")])
        XCTAssertEqual(Course.all(in: root).flatMap(\.deck.cards).count, 2)
    }

    func testPaceLeavesAWeekForReviewsAndStaysTheSameAllDay() {
        let pace = ExamPace(exam: "2027-01-31", new: 2568, startedToday: 0, today: "2026-12-22")!
        XCTAssertEqual(pace.daysLeft, 40)
        XCTAssertEqual(pace.newCards, 78)
        XCTAssertEqual(pace.lastNewDay, "2027-01-23")
        XCTAssertEqual(ExamPace(exam: "2027-01-31", new: 2528, startedToday: 40, today: "2026-12-22"), pace)
        XCTAssertEqual(ExamPace(exam: "2027-01-01", new: 100, startedToday: 0, today: "2026-12-22")!.newCards, 10)
        XCTAssertEqual(ExamPace(exam: "2027-01-01", new: 0, startedToday: 0, today: "2026-12-22")!.newCards, 0)
        XCTAssertNil(ExamPace(exam: "2026-12-22", new: 100, startedToday: 0, today: "2026-12-22"))
    }

    func testNewCardsInOrderAfterReviews() {
        let text = (1...12).map { "q\($0)::a" }.joined(separator: "\n\n") + "\n\nold::a\n" + due("o") + "\n"
        var settings = ReviewSettings()
        settings.newInOrder = true
        let note = note("a.md", text), session = ReviewSession(notes: [note], settings: settings, history: [], storage: Memory(["a.md": text]), now: { self.time })
        XCTAssertEqual(session.current?.front, "old")
        XCTAssertEqual(ReviewSession.order(note.cards, day: "2026-03-10", newInOrder: true).map(\.front), ["old"] + (1...12).map { "q\($0)" })
    }

    func testWeakCardsAndPracticeSavesNothing() throws {
        let text = "a::1\n" + due("a", lapses: 4) + "\n\nb::2\n" + due("b") + "\n\nc::3\n" + due("c") + "\n\nd::4\n"
        let note = note("a.md", text)
        var entry = LogEntry(card: note.cards[1], grade: .again, before: nil, now: time - dayMs, took: 0)
        let weak = Weak.cards(note.cards, history: [entry], now: time)
        XCTAssertEqual(weak.map(\.front), ["a", "b"])
        entry.t = time - 20 * dayMs
        XCTAssertEqual(Weak.cards(note.cards, history: [entry], now: time).map(\.front), ["a"])
        let storage = Memory(["a.md": text])
        let session = ReviewSession(practising: weak, notes: [note], settings: ReviewSettings(), storage: storage, now: { self.time })
        XCTAssertEqual(session.left.reviews, 2)
        try session.answer(.again)
        XCTAssertEqual(session.current?.front, "b")
        try session.answer(.good)
        XCTAssertEqual(session.current?.front, "a")
        try session.answer(.good)
        XCTAssertNil(session.current)
        XCTAssertEqual(storage.files["a.md"], text)
        XCTAssertEqual(storage.log, "")
    }

    func testMergeKeepsProgressAddsAndRemoves() {
        let base = "# T\n\na::1\n\nb::2\n\nc::3\n"
        let mine = "# T\n\na::1\n" + due("a") + "\n\nb::2\n\nc::3\n" + due("c") + "\n"
        let newer = "# T\n\nnew::0\n\nb::two\n\na::1\n"
        let merged = Note.merging(newer, over: mine, base: base, syntax: syntax)
        XCTAssertEqual(merged.text, "# T\n\nnew::0\n\nb::two\n\na::1\n" + due("a") + "\n")
        XCTAssertEqual([merged.added, merged.removed], [2, 2])
        XCTAssertEqual(Note.merging(newer, over: mine, base: nil, syntax: syntax).text, merged.text)
        // Doing it again changes nothing
        XCTAssertEqual(Note.merging(newer, over: merged.text, base: newer, syntax: syntax).text, merged.text)
    }

    func testAHighlightAddedLaterKeepsTheProgress() {
        let mine = "What is a tree?\n?\nA plant\n" + due("a") + "\n", newer = "What is a ==tree==?\n?\nA plant\n"
        for base in [nil, "What is a tree?\n?\nA plant\n"] {
            let merged = Note.merging(newer, over: mine, base: base, syntax: syntax)
            XCTAssertEqual(merged.text, newer + due("a") + "\n")
            XCTAssertEqual([merged.added, merged.removed], [0, 0])
        }
    }

    func testMergeKeepsWhatWasWrittenHere() {
        let base = "a::1\n\nb::2\n", mine = "a::one\n" + due("a") + "\n\nb::2\n\nmine::x\n", newer = "a::1\n\nb::2\n\nc::3\n"
        let merged = Note.merging(newer, over: mine, base: base, syntax: syntax)
        XCTAssertEqual(merged.text, "a::one\n" + due("a") + "\n\nb::2\n\nc::3\n\nmine::x\n")
    }

    func testTheLaterReviewWins() {
        let here = "a::1\n" + due("a", "2026-03-04") + "\n", there = "a::1\n" + due("a", "2026-03-06") + "\n"
        XCTAssertEqual(Note.merging(there, over: here, base: "a::1\n", syntax: syntax).text, there)
        XCTAssertEqual(Note.merging(here, over: there, base: "a::1\n", syntax: syntax).text, there)
    }

    func testMergeKeepsALongCardWithBlankCalloutAndChoices() {
        let card = "What?\n?\n- [ ] A\n- [x] B\nExplanation: why.\n> [!warning] Exam trap: no.", newer = "#flashcards\n\n## One\n\n" + card + "\n\nx::y\n"
        let mine = "#flashcards\n\n" + card + "\n" + due("q") + "\n"
        let merged = Note.merging(newer, over: mine, base: nil, syntax: syntax)
        XCTAssertTrue(merged.text.contains(card + "\n" + due("q") + "\n\nx::y"))
        XCTAssertEqual(merged.added, 1)
    }
}
