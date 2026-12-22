import XCTest
@testable import FlashcardCore

/// The Swift note reader and writer against the plugin's own (parity/notes.ts).
final class NoteParityTests: XCTestCase {
    struct Side: Decodable {
        var front: String, back: String, isNew: Bool, fsrs: String?, due: Double?, dueDay: String?, id: String?, suspended: Bool, bury: String?, flag: Int, leech: Bool
        var extras: [String]
    }
    struct Item: Decodable {
        var kind: String, first: Int, last: Int, original: String, text: String, blockId: String, hash: String, headings: [String], cards: [Side]
    }
    struct Step: Decodable { var question: Int, card: Int, action: String, step: Int, now: Double, written: String? }
    struct Sample: Decodable { var text: String, clozePatterns: [String], questions: [Item], steps: [Step] }

    /// A side with its blanks written as "<A>" (asked or shown) and "<H>" (hidden), from ours and from the plugin's.
    private func drawn(_ text: String) -> String {
        text.replacingOccurrences(of: "\(ClozeMark.open)", with: "<A>[").replacingOccurrences(of: "\(ClozeMark.hidden)", with: "<H>[")
            .replacingOccurrences(of: "\(ClozeMark.shown)", with: "<A>").replacingOccurrences(of: "\(ClozeMark.close)", with: "</span>")
    }
    private func plugin(_ text: String) -> String {
        text.replacingOccurrences(of: "<span style='color:var\\(--code-comment\\)'>", with: "<H>", options: .regularExpression)
            .replacingOccurrences(of: "<span style='color:[^']*'>", with: "<A>", options: .regularExpression)
            .replacingOccurrences(of: "(<[AH]>\\[[^<]*)\\]</span>", with: "$1</span>", options: .regularExpression)
    }

    func testReadsAndWritesAsThePlugin() throws {
        let own = ProcessInfo.processInfo.environment["NOTES_JSON"].map { URL(fileURLWithPath: $0) }
        let url = try XCTUnwrap(own ?? Bundle.module.url(forResource: "notes", withExtension: "json", subdirectory: "Fixtures"))
        let samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: url))
        var wrong = 0, cards = 0, writes = 0
        func check(_ same: Bool, _ what: String, _ ours: Any?, _ theirs: Any?, _ text: String) {
            guard !same else { return }
            wrong += 1
            if wrong <= 12 { XCTFail("\(what)\n ours   \(String(reflecting: ours))\n plugin \(String(reflecting: theirs))\n note \(text.debugDescription.prefix(900))") }
        }
        for sample in samples {
            var syntax = CardSyntax()
            syntax.clozePatterns = sample.clozePatterns
            let note = Note(path: "Deck/Sample.md", text: sample.text, syntax: syntax)
            let ours = note.questions.map { "\($0.kind.rawValue) \($0.first)-\($0.last)" }, theirs = sample.questions.map { "\($0.kind) \($0.first)-\($0.last)" }
            check(ours == theirs, "questions", ours, theirs, sample.text)
            guard ours == theirs else { continue }
            for (q, item) in zip(note.questions, sample.questions) {
                check(q.original.same(as: item.original), "original", q.original, item.original, sample.text)
                check(q.text.same(as: item.text), "text", q.text, item.text, sample.text)
                check(q.blockId == item.blockId, "block id", q.blockId, item.blockId, sample.text)
                check(q.hash == item.hash, "hash", q.hash, item.hash, sample.text)
                check(q.headings == item.headings, "headings", q.headings, item.headings, sample.text)
                check(q.cards.count == item.cards.count, "card count", q.cards.map(\.front), item.cards.map(\.front), sample.text)
                for (card, side) in zip(q.cards, item.cards) {
                    cards += 1
                    check(drawn(card.front).same(as: plugin(side.front)), "front", drawn(card.front), plugin(side.front), sample.text)
                    check(drawn(card.back).same(as: plugin(side.back)), "back", drawn(card.back), plugin(side.back), sample.text)
                    check((card.schedule == nil) == side.isNew, "new", card.schedule, side.isNew, sample.text)
                    let due = side.due ?? side.dueDay.flatMap(Day.start)
                    check(card.schedule?.due == due, "due", card.schedule?.due, due, sample.text)
                    if let fsrs = side.fsrs { check(card.schedule?.written == fsrs, "schedule", card.schedule?.written, fsrs, sample.text) }
                    let meta = [card.meta.id ?? "-", "\(card.meta.suspended)", card.meta.buryUntil ?? "-", "\(card.meta.flag)", "\(card.meta.leech)"] + card.meta.extras
                    let their = [side.id ?? "-", "\(side.suspended)", side.bury ?? "-", "\(side.flag)", "\(side.leech)"] + side.extras
                    check(meta == their, "marks", meta, their, sample.text)
                }
            }
            var current = sample.text
            for step in sample.steps {
                let question = note.questions[step.question]
                guard step.card < question.cards.count else { break }
                let card = question.cards[step.card]
                switch step.action {
                case "answer":
                    card.schedule = FsrsState(due: step.now + 3 * dayMs, interval: 3, stability: 3.25 + Double(step.step), difficulty: 5.5, state: .review,
                                              reps: Double(1 + step.step), lastReview: step.now, fsrs7: Traces(stability: 4.125, stabilityFast: 1e-4 * Double(step.step + 1)))
                case "suspend": card.meta.suspended.toggle()
                case "flag": card.meta.flag = 1 + step.step
                default: card.meta.buryUntil = "2026-05-0\(step.step + 2)"
                }
                let written = note.writing(question, into: current, newId: { "000000" })
                writes += 1
                let same = written.map { w in step.written.map { w.same(as: $0) } ?? false } ?? (step.written == nil)
                check(same, "written after \(step.action) of \(step.question).\(step.card)", written, step.written, current)
                guard same else { break }
                current = written ?? current
            }
        }
        print("note parity: \(samples.count) notes, \(cards) cards, \(writes) writes, \(wrong) different")
        XCTAssertEqual(wrong, 0)
    }
}
