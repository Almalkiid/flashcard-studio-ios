import Foundation

// Fill-in-the-blank cards, translated from clozecraft 0.4.0's rules: numbered, lettered (overlapping) and plain blanks.

public enum ClozePart: Equatable, Sendable { case asking(hint: String?), showing(String), hiding(hint: String?) }

struct ClozeReader {
    private enum Kind: Int { case numbered, lettered, plain }
    private enum Field { case answer, hint, sequence }
    private struct Expression {
        let regex: Pattern
        let order: [Field]
    }
    private struct Blank {
        let raw: String, answer: String, hint: String?, sequence: String?
    }

    private let patterns: [[Kind: Expression]]

    /// Patterns such as "==[123;;]answer[;;hint]=="; one that cannot be read is left out.
    init(_ patterns: [String]) { self.patterns = patterns.compactMap(Self.expressions) }

    private static let numberPart = Pattern(#"\[(?:\\\]|[^\]])*?\d+(?:\\\]|[^\]])*?\]"#)
    private static let hintPart = Pattern(#"\[(?:\\\]|[^\]])*?hint(?:\\\]|[^\]])*?\]"#)

    private static func expressions(_ raw: String) -> [Kind: Expression]? {
        guard let number = numberPart.first(raw)?[0], let hint = hintPart.first(raw)?[0],
              let numberAt = raw.range(of: number, options: .literal), let hintAt = raw.range(of: hint, options: .literal),
              let answerAt = raw.range(of: "answer", options: .literal) else { return nil }
        func inside(_ part: String) -> String {
            NSRegularExpression.escapedPattern(for: String(part.dropFirst().dropLast())
                .replacingOccurrences(of: #"\["#, with: "[").replacingOccurrences(of: #"\]"#, with: "]"))
        }
        func sequence(_ reads: String) -> String {
            inside(number).replacingOccurrences(of: #"\d+"#, with: NSRegularExpression.escapedTemplate(for: reads), options: .regularExpression)
        }
        let hintReads = "(?:" + inside(hint).replacingOccurrences(of: "hint", with: "(.+?)") + ")?"
        func whole(_ sequence: String) -> String {
            let numberFirst = numberAt.lowerBound < hintAt.lowerBound
            let (first, second) = numberFirst ? (numberAt, hintAt) : (hintAt, numberAt)
            func fixed(_ text: Substring) -> String { NSRegularExpression.escapedPattern(for: String(text)) }
            return (fixed(raw[..<first.lowerBound]) + (numberFirst ? sequence : hintReads) + fixed(raw[first.upperBound..<second.lowerBound])
                + (numberFirst ? hintReads : sequence) + fixed(raw[second.upperBound...])).replacingFirst("answer", with: "(.+?)")
        }
        let order = [(Field.answer, answerAt), (.hint, hintAt), (.sequence, numberAt)].sorted { $0.1.lowerBound < $1.1.lowerBound }.map(\.0)
        return [
            .numbered: Expression(regex: Pattern(whole(sequence(#"(\d+)"#))), order: order),
            .lettered: Expression(regex: Pattern(whole(sequence("([ash]+)"))), order: order),
            .plain: Expression(regex: Pattern(whole("")), order: order.filter { $0 != .sequence }),
        ]
    }

    private func kind(_ text: String) -> Kind? {
        patterns.compactMap { pattern in [Kind.numbered, .lettered, .plain].first { pattern[$0]!.regex.matches(text) } }.min { $0.rawValue < $1.rawValue }
    }

    func isCloze(_ text: String) -> Bool { kind(text) != nil }

    /// The two sides of each card in the text, each blank written by `write`.
    func cards(_ text: String, write: (ClozePart) -> String) -> [(front: String, back: String)] {
        guard let kind = kind(text) else { return [] }
        let blanks = patterns.flatMap { pattern -> [Blank] in
            let expression = pattern[kind]!
            return expression.regex.all(text).map { groups in
                func group(_ field: Field) -> String? { expression.order.firstIndex(of: field).flatMap { groups[$0 + 1] } }
                return Blank(raw: groups[0]!, answer: group(.answer) ?? "", hint: group(.hint), sequence: group(.sequence))
            }
        }
        let count: Int
        switch kind {
        case .numbered: count = blanks.compactMap { Int($0.sequence!) }.max() ?? 0
        case .lettered: count = blanks.map { $0.sequence!.count }.max() ?? 0
        case .plain: count = blanks.count
        }
        /// What a blank does on a card: "a" is asked, "h" is hidden, "s" is shown
        func action(_ blank: Int, _ card: Int) -> Character {
            switch kind {
            case .numbered: return Int(blanks[blank].sequence!) == card + 1 ? "a" : "s"
            case .plain: return blank == card ? "a" : "s"
            case .lettered:
                let letters = Array(blanks[blank].sequence!)
                return card < letters.count ? letters[card] : "s"
            }
        }
        return (0..<min(count, 999)).map { card in
            var front = text, back = text
            for (i, blank) in blanks.enumerated() {
                switch action(i, card) {
                case "a":
                    front = front.replacingFirst(blank.raw, with: write(.asking(hint: blank.hint)))
                    back = back.replacingFirst(blank.raw, with: write(.showing(blank.answer)))
                case "h":
                    front = front.replacingFirst(blank.raw, with: write(.hiding(hint: blank.hint)))
                    back = back.replacingFirst(blank.raw, with: write(.hiding(hint: blank.hint)))
                default:
                    front = front.replacingFirst(blank.raw, with: blank.answer)
                    back = back.replacingFirst(blank.raw, with: blank.answer)
                }
            }
            return (front, back)
        }
    }
}
