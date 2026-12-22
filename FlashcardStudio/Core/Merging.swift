import Foundation

extension Note {
    /// What came of putting a newer version of a note in place of this device's.
    public struct Merged: Equatable, Sendable {
        public var text: String
        /// Cards that are new in the note, and cards that are gone from it
        public var added = 0, removed = 0
    }

    /// The newer text, with this device's progress on every question that is still the same, and with the questions made or reworded
    /// here. "base" is the text as it was last copied in; without it, a question that is not in the newer text counts as removed there.
    public static func merging(_ newer: String, over mine: String, base: String?, syntax: CardSyntax) -> Merged {
        let old = Note(path: "", text: mine, syntax: syntax)
        var fresh = Note(path: "", text: newer, syntax: syntax), text = newer
        // Highlighting a word does not make it another question
        func plain(_ text: String) -> String { text.replacingOccurrences(of: "==", with: "").trimmed }
        func key(_ question: Question) -> String { "\(question.kind)|" + plain(question.text) }
        func front(_ question: Question) -> String { "\(question.kind)|" + plain(question.cards.first?.front ?? question.text) }

        var before = Set<String>(), madeHere: [Question] = []
        if let base {
            before = Set(Note(path: "", text: base, syntax: syntax).questions.map(key))
            let there = Set(fresh.questions.map(key))
            madeHere = old.questions.filter { !before.contains(key($0)) && !there.contains(key($0)) }
        }

        // A question reworded here keeps the wording from here, unless it was changed in the newer text too
        for mine in madeHere {
            guard let at = fresh.questions.first(where: { front($0) == front(mine) && before.contains(key($0)) }),
                  let changed = fresh.replacing(at, in: text, with: mine.original) else {
                text += (text.hasSuffix("\n\n") ? "" : text.hasSuffix("\n") ? "\n" : "\n\n") + mine.original + "\n"
                fresh = Note(path: "", text: text, syntax: syntax)
                continue
            }
            text = changed
            fresh = Note(path: "", text: text, syntax: syntax)
        }

        var known: [String: [Question]] = [:]
        for question in old.questions { known[key(question), default: []].append(question) }
        var added = 0
        for question in fresh.questions {
            guard var same = known[key(question)], !same.isEmpty else { added += question.cards.count; continue }
            let mine = same.removeFirst()
            known[key(question)] = same
            guard mine.cards.count == question.cards.count else { continue }
            var changed = false
            for (new, old) in zip(question.cards, mine.cards) where old.hasSchedule || old.meta.matters {
                // The later review wins, wherever it was done
                if let there = new.schedule, (there.lastReview ?? 0) > (old.schedule?.lastReview ?? 0) { continue }
                guard new.schedule != old.schedule || new.meta != old.meta else { continue }
                new.schedule = old.schedule
                new.meta = old.meta
                new.written = old.written
                changed = true
            }
            if changed, let result = fresh.writing(question, into: text) { text = result }
        }
        return Merged(text: text, added: added, removed: known.values.joined().reduce(0) { $0 + $1.cards.count })
    }
}
