import Foundation

extension Note {
    /// The file's text with a question reworded, its schedules kept; nil when the new wording would not be read back as the same
    /// question (a blank line in the middle, a lost "?"), or the question is no longer in the file.
    func rewording(_ question: Question, to wording: String, in current: String, syntax: CardSyntax) -> String? {
        let change = reword(question, to: wording, in: current, syntax: syntax)
        change?.apply()
        return change?.text
    }

    func reword(_ question: Question, to wording: String, in current: String, syntax: CardSyntax) -> Change? {
        let new = wording.plainLineEnds.trimmed
        guard !new.isEmpty, !question.text.trimmed.isEmpty, let (before, after) = question.original.cut(at: question.text.trimmedEnd) else { return nil }
        let place = question.first...max(question.first, question.last), rewritten = before + new + after
        guard let region = Region.find(question.original, in: current, readAt: place) else { return nil }
        let old = Note(path: path, text: current, syntax: syntax)
        let next = Note(path: path, text: region.replacing(in: current, with: rewritten), syntax: syntax)
        guard next.questions.count == old.questions.count,
              let at = next.questions.firstIndex(where: { $0.text.trimmedEnd.same(as: new) && $0.kind == question.kind && $0.cards.count == question.cards.count
                  && !zip($0.cards, question.cards).contains { $0.schedule != $1.schedule || $0.meta != $1.meta } }),
              next.questions.indices.allSatisfy({ $0 == at || next.questions[$0].original.same(as: old.questions[$0].original) }) else { return nil }
        guard let change = change(question, in: current, with: rewritten) else { return nil }
        let sides = next.questions[at].cards.map { ($0.front, $0.back) }
        return Change(text: change.text) {
            change.apply()
            for (card, side) in zip(question.cards, sides) { (card.front, card.back) = side }
        }
    }

    /// A file's text with a new card at its end; nil when it would not be read back as that card.
    public static func adding(front: String, back: String, to current: String, syntax: CardSyntax) -> String? {
        // A blank line ends a card, so there are none inside
        func part(_ text: String) -> String { text.plainLineEnds.trimmed.lines.filter { !$0.trimmed.isEmpty }.joined(separator: "\n") }
        let front = part(front), back = part(back)
        guard !front.isEmpty, !back.isEmpty else { return nil }
        let start = current.isEmpty ? "" : current + (current.hasSuffix("\n\n") ? "" : current.hasSuffix("\n") ? "\n" : "\n\n")
        let result = start + front + "\n" + syntax.multiLine + "\n" + back + "\n"
        let old = Note(path: "", text: current, syntax: syntax), new = Note(path: "", text: result, syntax: syntax)
        guard new.questions.count == old.questions.count + 1, zip(old.questions, new.questions).allSatisfy({ $0.original.same(as: $1.original) }),
              let card = new.questions.last?.cards.first, new.questions.last?.cards.count == 1, card.front.same(as: front), card.back.same(as: back) else { return nil }
        return result
    }
}

/// A folder of notes, with the folders in it.
public struct Deck: Identifiable {
    public let path: [String]
    /// All notes in it, its subfolders' too
    public let notes: [Note]
    public let decks: [Deck]
    public var id: String { path.joined(separator: "/") }
    public var name: String { path.last ?? "All decks" }
    public var cards: [Card] { notes.flatMap(\.cards) }

    public init(path: [String] = [], notes: [Note]) {
        self.path = path
        self.notes = notes.filter { !$0.cards.isEmpty }
        let inside = Dictionary(grouping: self.notes.filter { $0.folders.count > path.count }) { $0.folders[path.count] }
        decks = inside.map { Deck(path: path + [$0.key], notes: $0.value) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
