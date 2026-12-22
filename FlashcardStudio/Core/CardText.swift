import Foundation

/// The parts of a card's Markdown that are drawn on their own.
public enum TextBlock: Equatable, Sendable {
    case paragraph(String)
    case heading(String)
    /// Depth from 0, and the mark before the text: "•", "3.", "☐" or "☑"
    case item(depth: Int, mark: String, text: String)
    /// The first row is the heading row
    case table([[String]])
    case code(String)
    case callout(kind: String, title: String, body: [TextBlock])
    case rule

    private static let heading = Pattern(#"^#{1,6}\s+(.+?)\s*#*\s*\z"#)
    private static let listItem = Pattern(#"^(\s*)([-*+]|\d{1,9}[.)])\s+(?:\[([ xX])\]\s+)?(.*)\z"#)
    private static let ruleLine = Pattern(#"^\s*([-*_])(?:\s*\1){2,}\s*\z"#)
    private static let fence = Pattern(#"^\s*(```+|~~~+)"#)
    private static let tableLine = Pattern(#"^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*\z"#)
    private static let calloutLine = Pattern(#"^\[!([^\]|]+)[^\]]*\][+-]?\s*(.*)\z"#)
    private static let quoted = Pattern(#"^\s*> ?"#)

    public static func read(_ text: String) -> [TextBlock] {
        let lines = text.plainLineEnds.lines
        var blocks: [TextBlock] = [], words: [String] = [], at = 0
        func close() {
            if !words.isEmpty { blocks.append(.paragraph(words.joined(separator: "\n"))) }
            words = []
        }
        while at < lines.count {
            let line = lines[at]
            if let mark = fence.first(line)?[1] {
                close()
                var code: [String] = []
                at += 1
                while at < lines.count, !lines[at].trimmed.hasPrefix(mark) { code.append(lines[at]); at += 1 }
                at += 1
                blocks.append(.code(code.joined(separator: "\n")))
                continue
            }
            if quoted.matches(line) {
                close()
                var inside: [String] = []
                while at < lines.count, let mark = quoted.first(lines[at])?[0] { inside.append(String(lines[at].dropFirst(mark.count))); at += 1 }
                if let head = calloutLine.first(inside[0]) {
                    let kind = head[1]!.lowercased(), title = head[2]!.trimmed
                    blocks.append(.callout(kind: kind, title: title.isEmpty ? kind.capitalized : title, body: read(inside.dropFirst().joined(separator: "\n"))))
                } else {
                    blocks.append(.callout(kind: "quote", title: "", body: read(inside.joined(separator: "\n"))))
                }
                continue
            }
            if line.contains("|"), at + 1 < lines.count, lines[at + 1].contains("-"), tableLine.matches(lines[at + 1]), cells(line).count == cells(lines[at + 1]).count {
                close()
                let head = cells(line)
                var rows = [head]
                at += 2
                while at < lines.count, lines[at].contains("|") {
                    let row = cells(lines[at])
                    rows.append((0..<head.count).map { $0 < row.count ? row[$0] : "" })
                    at += 1
                }
                blocks.append(.table(rows))
                continue
            }
            at += 1
            if line.trimmed.isEmpty { close() }
            else if let title = heading.first(line)?[1] { close(); blocks.append(.heading(title)) }
            else if ruleLine.matches(line) { close(); blocks.append(.rule) }
            else if let item = listItem.first(line) {
                close()
                let depth = item[1]!.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) } / 2
                let mark = item[3].map { $0 == " " ? "☐" : "☑" } ?? (item[2]!.count > 1 ? item[2]! : "•")
                blocks.append(.item(depth: min(depth, 4), mark: mark, text: item[4]!))
            } else if words.isEmpty, line.hasPrefix("  "), case .item(let depth, let mark, let text)? = blocks.last {
                blocks[blocks.count - 1] = .item(depth: depth, mark: mark, text: text + "\n" + line.trimmed)
            } else { words.append(line) }
        }
        close()
        return blocks
    }

    /// A row's cells. "\|" is a bar inside a cell.
    private static func cells(_ line: String) -> [String] {
        var cells = [""], escaped = false
        for c in line.trimmed {
            if c == "|", !escaped { cells.append("") } else {
                if c == "|", escaped { cells[cells.count - 1].removeLast() }
                cells[cells.count - 1].append(c)
            }
            escaped = c == "\\"
        }
        if cells.first == "" { cells.removeFirst() }
        if cells.last == "" { cells.removeLast() }
        return cells.map(\.trimmed)
    }
}

/// A card's text as it is read aloud: no Markdown marks, and "blank" for the word that is asked.
public func spoken(_ text: String) -> String {
    func plain(_ text: String) -> String {
        var out = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: #"!?\[\[(?:[^\]|]*\|)?([^\]]+)\]\]"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"!?\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "\(ClozeMark.open)[^\(ClozeMark.close)]*\(ClozeMark.close)", with: "blank", options: .regularExpression)
            .replacingOccurrences(of: "\(ClozeMark.hidden)[^\(ClozeMark.close)]*\(ClozeMark.close)", with: "blank", options: .regularExpression)
        for mark in ["**", "__", "==", "`", "*", "\(ClozeMark.shown)", "\(ClozeMark.close)"] { out = out.replacingOccurrences(of: mark, with: "") }
        return out.trimmed
    }
    func sentence(_ text: String) -> String {
        let words = plain(text).lines.map(\.trimmed).filter { !$0.isEmpty }.joined(separator: " ")
        guard let last = words.last else { return "" }
        return ".?!:;؟".contains(last) ? words : words + "."
    }
    func read(_ blocks: [TextBlock]) -> [String] {
        blocks.flatMap { block -> [String] in
            switch block {
            case .paragraph(let text), .heading(let text), .item(_, _, let text): [sentence(text)]
            case .table(let rows): rows.dropFirst().map { sentence($0.map(plain).filter { !$0.isEmpty }.joined(separator: ", ")) }
            case .callout(_, let title, let body): [sentence(title)] + read(body)
            case .code, .rule: []
            }
        }
    }
    return read(TextBlock.read(text)).filter { !$0.isEmpty }.joined(separator: "\n")
}
