import Foundation

public final class Card {
    public internal(set) var front: String
    public internal(set) var back: String
    public let index: Int
    public internal(set) var schedule: FsrsState? { didSet { written = nil } }
    public internal(set) var meta: CardMeta
    /// The schedule as the note has it, until the card is answered
    var written: String?
    public internal(set) unowned var question: Question

    init(front: String, back: String, index: Int, segment: Segment?, question: Question) {
        self.front = front; self.back = back; self.index = index; self.question = question
        schedule = segment?.schedule
        meta = segment?.meta ?? CardMeta()
        written = segment?.written
    }

    var hasSchedule: Bool { schedule != nil || (written != nil && written != Segment.empty) }

    func commentPart(newId: () -> String) -> String {
        if hasSchedule || meta.matters, meta.id == nil { meta.id = newId() }
        return "!" + (written ?? schedule?.written ?? Segment.empty) + meta.tokens
    }
}

public final class Question {
    public let kind: CardKind
    /// The question's lines as they are in the note, with its schedule comment
    public private(set) var original: String
    /// The question alone: no comment, no tag in front, no block id
    public private(set) var text = ""
    private(set) var tag = ""
    private(set) var blockId = ""
    public internal(set) var first: Int
    public internal(set) var last: Int
    /// The headings above it, from the top level down
    public let headings: [String]
    public private(set) var cards: [Card] = []
    /// False for a card with both ==this== and {{this}} when its schedules may belong to only one kind. They go by position, so they
    /// could land on the wrong blanks.
    public private(set) var isAskable = true
    public internal(set) unowned var note: Note
    public var hash: String { cyrb53(text) }

    private static let comment = Pattern(#"<!--SR:.+-->"#)
    private static let oneComment = Pattern(#"<!--SR:.+?-->"#)
    private static let tagAtStart = Pattern(#"^#[^\s#]+"#)
    private static let blockIdAtEnd = Pattern(#" (\^[A-Za-z0-9-]+)\z"#)
    private static let tildeFence = Pattern(#"(^|\n)[ \t]*~{3,}[ \t]*\z"#)
    private static let cardToken = Pattern(#"<!--SR:[^>]*[,\s]c="#)

    init(_ found: FoundQuestion, reader: NoteReader, headings: [String], note: Note) {
        kind = found.kind; original = found.text; first = found.first; last = found.last
        self.headings = headings
        self.note = note
        split()
        // Cards on pictures, and blanks that share numbers with one, are left as they are in the note
        guard kind != .imageOcclusion, kind != .imageCloze, PictureFence.all(original.lines).isEmpty,
              !(kind == .cloze && Self.cardToken.matches(original)) else { return }
        let segments = Segment.all(original)
        cards = Self.sides(kind, text, reader).enumerated().map { i, side in
            Card(front: side.front, back: side.back, index: i, segment: i < segments.count ? segments[i] : nil, question: self)
        }
        if kind == .cloze, text.has("=="), text.has("{{"),
           ClozeReader([CardSyntax.highlight]).isCloze(text), ClozeReader([CardSyntax.curly]).isCloze(text) {
            isAskable = reader.syntax.clozePatterns.contains(CardSyntax.highlight) && (segments.isEmpty || segments.count == cards.count)
        }
    }

    private func split() {
        let plain = Self.comment.removing(from: original)
        let rest = plain.trimmedStart
        var body: String
        if let found = Self.tagAtStart.first(rest)?[0] {
            let after = String(rest.dropFirst(found.count))
            body = after.trimmedStart
            tag = String(plain.unicodeScalars.prefix(plain.unicodeScalars.count - body.unicodeScalars.count))
        } else {
            tag = ""
            body = plain.trimmedEnd
        }
        blockId = Self.blockIdAtEnd.first(body)?[1] ?? ""
        if !blockId.isEmpty { body = String(body.dropLast(blockId.count)).trimmed }
        text = body
    }

    static func sides(_ kind: CardKind, _ text: String, _ reader: NoteReader) -> [(front: String, back: String)] {
        let syntax = reader.syntax
        func pair(_ front: String, _ back: String, _ reversed: Bool) -> [(front: String, back: String)] {
            reversed ? [(front, back), (back, front)] : [(front, back)]
        }
        func oneLine(_ mark: String, _ reversed: Bool) -> [(front: String, back: String)] {
            let (front, back) = text.cut(at: mark) ?? ("", "")
            return pair(front, back, reversed)
        }
        func manyLines(_ mark: String, _ reversed: Bool) -> [(front: String, back: String)] {
            let lines = text.lines
            guard let at = lines.firstIndex(where: { $0.trimmed == mark }) else { return pair("", text, reversed) }
            return pair(lines[..<at].joined(separator: "\n"), lines[(at + 1)...].joined(separator: "\n"), reversed)
        }
        switch kind {
        case .singleLineBasic: return oneLine(syntax.singleLine, false)
        case .singleLineReversed: return oneLine(syntax.singleLineReversed, true)
        case .multiLineBasic: return manyLines(syntax.multiLine, false)
        case .multiLineReversed: return manyLines(syntax.multiLineReversed, true)
        case .callout: return Callout.sides(text).map { [$0] } ?? []
        case .cloze: return reader.cloze.cards(text, write: ClozeMark.write)
        case .imageOcclusion, .imageCloze: return []
        }
    }

    /// The question's lines with its cards' schedules.
    func forNote(sameLine: Bool, newId: () -> String) -> String {
        var result = tag + text
        let id = blockId.isEmpty ? "" : " " + blockId
        guard cards.contains(where: { $0.hasSchedule || $0.meta.matters }) else {
            return (original.has(commentStart) ? result.trimmedEnd : result) + id
        }
        result = result.trimmedEnd
        let comment = commentStart + cards.map { $0.commentPart(newId: newId) }.joined() + "-->"
        let fenced = text.hasSuffix("```") || Self.tildeFence.matches(text)
        if text.has(metadataCallout) { result += " " + comment + id }
        else if sameLine && !fenced && kind != .callout { result += " " + comment + id }
        else { result += id + "\n" + comment }
        let others = Self.oneComment.all(original).dropFirst().compactMap { $0[0] }
        return others.isEmpty ? result : result + "\n" + others.joined(separator: "\n")
    }

    func rewritten(_ new: String, at span: ClosedRange<Int>) {
        original = new
        split()
        first = span.lowerBound
        last = span.upperBound
    }
}

/// Blanks inside a card's text, for the screen to draw: marked with private characters no note uses.
public enum ClozeMark {
    public static let open: Character = "\u{E200}", hidden: Character = "\u{E201}", shown: Character = "\u{E202}", close: Character = "\u{E203}"
    static func write(_ part: ClozePart) -> String {
        switch part {
        case .asking(let hint): "\(open)\(hint ?? "...")\(close)"
        case .hiding(let hint): "\(hidden)\(hint ?? "...")\(close)"
        case .showing(let answer): "\(shown)\(answer)\(close)"
        }
    }
}

public final class Note {
    /// The path in the folder, such as "Unit 1/Terms.md"
    public let path: String
    public private(set) var text: String
    public private(set) var questions: [Question] = []

    private static let heading = Pattern(#"^(#{1,6})\s+(.+?)\s*#*\s*\z"#)

    public init(path: String, text: String, syntax: CardSyntax) {
        self.path = path
        self.text = text
        let reader = NoteReader(syntax), content = withoutFrontmatter(text), lines = content.lines
        var open: [(level: Int, text: String)] = [], line = 0
        questions = reader.questions(content).map { found in
            while line <= found.first, line < lines.count {
                if let heading = Self.heading.first(lines[line]) {
                    while let last = open.last, last.level >= heading[1]!.count { open.removeLast() }
                    open.append((heading[1]!.count, heading[2]!))
                }
                line += 1
            }
            return Question(found, reader: reader, headings: open.map(\.text), note: self)
        }
    }

    /// The cards to study
    public var cards: [Card] { questions.flatMap { $0.isAskable ? $0.cards : [] } }

    /// The decks the note is in: its folders, from the top down.
    public var folders: [String] { path.split(separator: "/").dropLast().map(String.init) }

    /// The text of the file with this question's schedules written in; nil when the question can no longer be found in it.
    func writing(_ question: Question, into current: String, sameLine: Bool = false, newId: () -> String = CardMeta.newId) -> String? {
        replacing(question, in: current, with: question.forNote(sameLine: sameLine, newId: newId))
    }

    /// Puts new lines in a question's place, and moves the questions after it.
    func replacing(_ question: Question, in current: String, with new: String) -> String? {
        let change = change(question, in: current, with: new)
        change?.apply()
        return change?.text
    }

    /// A file's new text, and what to change in memory once it is saved.
    struct Change { let text: String, apply: () -> Void }

    func change(_ question: Question, in current: String, with new: String) -> Change? {
        guard let region = Region.find(question.original, in: current, readAt: question.first...max(question.first, question.last)) else { return nil }
        // Read without a schedule, but the file has one by now: the newer one stays
        if !question.original.has(commentStart), new.has(commentStart) {
            let lines = current.plainLineEnds.lines
            if region.last + 1 < lines.count, lines[region.last + 1].hasPrefix(commentStart) { return nil }
        }
        let result = region.replacing(in: current, with: new)
        return Change(text: result) { self.apply(question, new, region, result) }
    }

    private func apply(_ question: Question, _ new: String, _ region: Region, _ result: String) {
        let span = region.first...(region.first + new.lines.count - 1)
        let by = span.upperBound - region.last
        for other in questions where other !== question && other.first > region.last {
            other.first += by
            other.last += by
        }
        question.rewritten(new, at: span)
        text = result
    }
}
