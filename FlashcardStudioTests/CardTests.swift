import XCTest
@testable import FlashcardCore

final class CardTests: XCTestCase {
    func testMultipleChoice() throws {
        let one = try XCTUnwrap(MultipleChoice("- [ ] Oak\n- [x] Pine\n  still pine\n- [ ] Elm\n\nPines keep their needles.\n- a point"))
        XCTAssertEqual(one.options.map(\.text), ["Oak", "Pine\nstill pine", "Elm"])
        XCTAssertEqual(one.explanation, "Pines keep their needles.\n- a point")
        XCTAssertFalse(one.severalRight)
        XCTAssertTrue(one.isRight([1]))
        XCTAssertFalse(one.isRight([]))
        XCTAssertFalse(one.isRight([0, 1]))
        XCTAssertTrue(try XCTUnwrap(MultipleChoice("Pick two\n\n* [x] a\n* [X] b\n* [ ] c")).severalRight)
        for not in ["plain", "- [x] only one", "- [ ] a\n- [ ] b", "- [x] a\n- b", "- a\n- [x] b\n- [ ] c", "- [x] a\n  - [ ] b\n- [ ] c", "- [x] a\n- [ ] ",
                    "- [x] a\n- [ ] b\ntext\n- [ ] c", "- [x] a\n* [ ] b"] {
            XCTAssertNil(MultipleChoice(not), not)
        }
    }

    func testBlocks() {
        let text = "Two **words**\nin it\n\n- one\n  - two\n3. three\n- [x] done\n\n| A | B |\n|---|:-:|\n| 1 | x \\| y |\n| 2 |\n\n> [!tip] Hint\n> - inside\n\n```js\na | b\n\nc\n```\n---\n## End"
        XCTAssertEqual(TextBlock.read(text), [
            .paragraph("Two **words**\nin it"), .item(depth: 0, mark: "•", text: "one"), .item(depth: 1, mark: "•", text: "two"), .item(depth: 0, mark: "3.", text: "three"),
            .item(depth: 0, mark: "☑", text: "done"), .table([["A", "B"], ["1", "x | y"], ["2", ""]]), .callout(kind: "tip", title: "Hint", body: [.item(depth: 0, mark: "•", text: "inside")]),
            .code("a | b\n\nc"), .rule, .heading("End"),
        ])
        XCTAssertEqual(TextBlock.read("a | b with no table"), [.paragraph("a | b with no table")])
        XCTAssertEqual(TextBlock.read(""), [])
    }

    func testSpokenText() {
        XCTAssertEqual(spoken("**What** is a <span style=\"color:red\">leaf</span>?\n- A `part`\n\n| A | B |\n|---|---|\n| one | two |"), "What is a leaf?\nA part.\none, two.")
        XCTAssertEqual(spoken("The \(ClozeMark.open)hint\(ClozeMark.close) is \(ClozeMark.shown)big\(ClozeMark.close)"), "The blank is big.")
    }

    func testNewCardIsReadBack() throws {
        let syntax = CardSyntax()
        let first = try XCTUnwrap(Note.adding(front: "Biggest planet?", back: "Jupiter\n\nby far ", to: "", syntax: syntax))
        XCTAssertEqual(first, "Biggest planet?\n?\nJupiter\nby far\n")
        let second = try XCTUnwrap(Note.adding(front: "Red planet?", back: "Mars", to: first, syntax: syntax))
        XCTAssertEqual(Note(path: "a.md", text: second, syntax: syntax).questions.flatMap(\.cards).map(\.back), ["Jupiter\nby far", "Mars"])
        XCTAssertNil(Note.adding(front: " ", back: "x", to: "", syntax: syntax))
        XCTAssertNil(Note.adding(front: "a", back: "b", to: "```\nnever closed", syntax: syntax))
    }

    func testRewordingKeepsTheScheduleAndTheRest() throws {
        let comment = "<!--SR:!fsrs,2026-03-09T08:00:00.000Z,5,5,5,2,4,0,0,2026-03-04T08:00:00.000Z,id=a-->"
        let text = "#trees Oak\n?\nQuercus\n\(comment)\n\nElm::Ulmus\n", syntax = CardSyntax()
        let note = Note(path: "a.md", text: text, syntax: syntax), question = note.questions[0]
        XCTAssertNil(note.rewording(question, to: "Oak\n?\nQuercus\n\nmore", in: text, syntax: syntax))
        XCTAssertNil(note.rewording(question, to: "Oak only", in: text, syntax: syntax))
        XCTAssertNil(note.rewording(question, to: "", in: text, syntax: syntax))
        XCTAssertEqual(question.cards[0].front, "Oak")
        XCTAssertEqual(note.rewording(question, to: "Oak tree\n?\nQuercus\nrobur", in: text, syntax: syntax), "#trees Oak tree\n?\nQuercus\nrobur\n\(comment)\n\nElm::Ulmus\n")
        XCTAssertEqual(question.cards[0].front, "Oak tree")
        // As in the plugin, a card that starts with a tag keeps its last line break
        XCTAssertEqual(question.cards[0].back, "Quercus\nrobur\n")
        XCTAssertEqual(question.cards[0].meta.id, "a")
        XCTAssertEqual(note.questions[1].first, 6)
    }

    func testDecksAreFolders() {
        let notes = ["B/two.md", "A/x/one.md", "A/three.md", "empty.md"].map { Note(path: $0, text: $0 == "empty.md" ? "no cards" : "Q::A", syntax: CardSyntax()) }
        let root = Deck(notes: notes)
        XCTAssertEqual(root.decks.map(\.name), ["A", "B"])
        XCTAssertEqual(root.decks[0].cards.count, 2)
        XCTAssertEqual(root.decks[0].decks.map(\.id), ["A/x"])
    }
}
