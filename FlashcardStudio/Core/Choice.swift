import Foundation

/// An answer that is one plain task list with something checked is a multiple choice question. Translated from the plugin's multiple-choice.ts.
public struct MultipleChoice: Equatable, Sendable {
    public struct Option: Equatable, Sendable { public var text: String, correct: Bool }
    /// The answer's text before and after the list
    public var lead: String, explanation: String
    public var options: [Option]
    public var severalRight: Bool { options.filter(\.correct).count > 1 }

    private static let task = Pattern(#"^(\s*)([-*+])\s+\[([ xX])\](?:\s+(.*))?\z"#)
    private static let bullet = Pattern(#"^\s*[-*+](\s|\z)"#)

    /// Nil for anything that is only almost a list of choices: one item, nothing checked, nested or mixed lists, a second list.
    public init?(_ answer: String) {
        let lines = answer.plainLineEnds.lines
        var before: [String] = [], after: [String] = [], found: [Option] = []
        var indent = 0, marker = "", inList = false, blanks = 0
        for (i, line) in lines.enumerated() {
            let item = Self.task.first(line)
            if !after.isEmpty {
                if item != nil { return nil }
                after.append(line)
                continue
            }
            if !inList {
                guard let item else { before.append(line); continue }
                if i > 0, Self.bullet.matches(lines[i - 1]) { return nil }
                inList = true
                indent = item[1]!.count
                marker = item[2]!
            } else if let item {
                if item[1]!.count != indent || item[2] != marker { return nil }
            } else if line.trimmed.isEmpty {
                blanks += 1
                continue
            } else if line.count - line.trimmedStart.count > indent {
                found[found.count - 1].text += (blanks > 0 ? "\n\n" : "\n") + line.trimmed
                blanks = 0
                continue
            } else if Self.bullet.matches(line) {
                return nil
            } else {
                after.append(line)
                continue
            }
            found.append(Option(text: (item![4] ?? "").trimmed, correct: item![3] != " "))
            blanks = 0
        }
        guard found.count > 1, found.allSatisfy({ !$0.text.isEmpty }), found.contains(where: \.correct) else { return nil }
        options = found
        lead = before.joined(separator: "\n").trimmed
        explanation = after.joined(separator: "\n").trimmed
    }

    public func isRight(_ chosen: Set<Int>) -> Bool { chosen == Set(options.indices.filter { options[$0].correct }) }
}
