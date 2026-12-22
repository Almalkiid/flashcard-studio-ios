import Foundation

// Finds the questions in a note, translated from the plugin's src/cards/parse.ts.

public enum CardKind: String, Sendable {
    case singleLineBasic = "SingleLineBasic", singleLineReversed = "SingleLineReversed", multiLineBasic = "MultiLineBasic",
         multiLineReversed = "MultiLineReversed", cloze = "Cloze", callout = "Callout"
    /// Cards drawn on a picture. The app finds them, so it never mistakes their lines for other cards, but does not ask them.
    case imageOcclusion = "ImageOcclusion", imageCloze = "ImageCloze"
}

public struct CardSyntax: Equatable, Sendable {
    public var singleLine = "::"
    public var singleLineReversed = ":::"
    public var multiLine = "?"
    public var multiLineReversed = "??"
    public var clozePatterns = ["==[123;;]answer[;;hint]==", "{{[123;;]answer[;;hint]}}"]
    public var calloutTypes = ["flashcard", "question", "card"]
    public init() {}

    public static let highlight = "==[123;;]answer[;;hint]=="
    public static let curly = "{{[123;;]answer[;;hint]}}"
}

struct FoundQuestion {
    var kind: CardKind, text: String, first: Int, last: Int
}

let metadataCallout = "> [!sr|card-metadata]"
let commentStart = "<!--SR:"

struct NoteReader {
    let syntax: CardSyntax
    let cloze: ClozeReader

    init(_ syntax: CardSyntax) {
        self.syntax = syntax
        cloze = ClozeReader(syntax.clozePatterns)
    }

    private static let deckLine = Pattern(#"^<!--\s*anki-deck(-extra|-mixed|-none)?\s*(?::(.*?))?\s*-->\z"#, ignoringCase: true)

    func questions(_ text: String) -> [FoundQuestion] {
        let lines = text.lines
        let pictures = PictureFence.all(lines)
        var read = lines
        for picture in pictures {
            for at in picture.open...picture.close { read[at] = PictureFence.lead(lines[at]) + "\u{E1FF}" }
        }
        let pictureAt = Dictionary(uniqueKeysWithValues: pictures.map { ($0.open, $0) })
        let inline = [(syntax.singleLine, CardKind.singleLineBasic), (syntax.singleLineReversed, .singleLineReversed)]
            .sorted { $0.0.utf16.count > $1.0.utf16.count }

        var found: [FoundQuestion] = []
        var kind: CardKind?, text = "", first = 0

        func append(_ line: String) { text += (text.isEmpty ? "" : "\n") + line.trimmedEnd }
        func finish(_ last: Int) {
            if let kind, !(kind == .multiLineBasic && emptyAnswer(text, syntax.multiLine)),
               !(kind == .multiLineReversed && emptyAnswer(text, syntax.multiLineReversed)) {
                found.append(FoundQuestion(kind: kind, text: text.trimmedEnd, first: first, last: last))
            }
            kind = nil
            text = ""
        }
        /// Takes in the schedule comment under a card.
        func pickup(_ from: Int, _ source: String) -> (String, Int) {
            guard from + 1 < lines.count else { return (source, from) }
            if read[from + 1].hasPrefix(commentStart) { return (source + "\n" + lines[from + 1], from + 1) }
            if read[from + 1].hasPrefix(metadataCallout) {
                var result = source, at = from + 1
                while at < lines.count, !read[at].trimmed.isEmpty {
                    result += "\n" + lines[at]
                    if read[at].has(commentStart) { return (result, at) }
                    at += 1
                }
            }
            return (source, from)
        }
        func block(_ from: Int, _ to: Int) -> String { lines[from...to].map(\.trimmedEnd).joined(separator: "\n") }

        var i = -1
        while i + 1 < lines.count {
            i += 1
            let line = read[i], trimmed = line.trimmed
            let indentedDeckLine = i == 1 && !line.same(as: line.trimmedStart) && Self.deckLine.matches(trimmed)
            if (line.hasPrefix("<!--") && !line.hasPrefix(commentStart)) || indentedDeckLine {
                let hadText = !text.isEmpty
                while i < lines.count, !read[i].has("-->") { i += 1 }
                if !hadText { first = i + 1 }
                continue
            }
            if trimmed.isEmpty {
                finish(i - 1)
                first = i + 1
                continue
            }
            if kind == nil, let header = Callout.header(line), syntax.calloutTypes.contains(header.type.lowercased()) {
                var end = i
                while end + 1 < lines.count, Callout.isQuote(read[end + 1]) { end += 1 }
                let after = end + 1 < lines.count ? read[end + 1].trimmed : ""
                let box = Array(read[i...end])
                if Callout.isComplete(box), after != syntax.multiLine, after != syntax.multiLineReversed,
                   !box.contains(where: { line in inline.contains { Self.outsideCode(line, $0.0) } || cloze.isCloze(line) }) {
                    let (source, last) = pickup(end, block(i, end))
                    found.append(FoundQuestion(kind: .callout, text: source, first: i, last: last))
                    i = last
                    first = i + 1
                    continue
                }
            }
            if let picture = pictureAt[i] {
                if picture.leftEdge && !picture.closed {
                    kind = nil
                    text = ""
                    break
                }
                for at in i...picture.close { append(lines[at]) }
                if picture.leftEdge && kind == nil { kind = .imageCloze }
                i = picture.close
                continue
            }
            let isOcclusion = Occlusion.opens(line)
            let occlusionEnd = isOcclusion ? Occlusion.close(lines, i) : nil
            if kind == nil, let end = occlusionEnd, Occlusion.isReadable(Array(lines[(i + 1)..<end])) {
                let (source, last) = pickup(end, block(i, end))
                found.append(FoundQuestion(kind: .imageOcclusion, text: source, first: i, last: last))
                i = last
                first = i + 1
                continue
            }

            let hasEarlierLine = !text.isEmpty
            append(lines[i])
            if kind == nil { kind = inline.first { Self.outsideCode(line, $0.0) }?.1 }
            if kind == .singleLineBasic || kind == .singleLineReversed {
                let (source, last) = pickup(i, lines[i])
                found.append(FoundQuestion(kind: kind!, text: source, first: i, last: last))
                i = last
                kind = nil
                text = ""
                continue
            }
            if trimmed == syntax.multiLine && hasEarlierLine {
                kind = .multiLineBasic
            } else if trimmed == syntax.multiLineReversed && hasEarlierLine {
                kind = .multiLineReversed
            } else if line.hasPrefix("```") || line.hasPrefix("~~~"), !(isOcclusion && occlusionEnd == nil) {
                let fence = String(line.prefix { $0 == line.first })
                var close = i + 1
                while close < lines.count, !read[close].hasPrefix(fence) {
                    text += "\n" + lines[close]
                    close += 1
                }
                text += "\n" + fence
                i = min(close, lines.count - 1)
            } else if kind == nil || kind == .imageCloze, cloze.isCloze(line) {
                kind = .cloze
            }
        }
        if kind != nil, !text.isEmpty { finish(lines.count - 1) }
        return found
    }

    private func emptyAnswer(_ text: String, _ separator: String) -> Bool {
        let lines = text.lines
        guard let at = lines.firstIndex(where: { $0.trimmed == separator }) else { return false }
        return lines[(at + 1)...].allSatisfy { $0.trimmed.isEmpty }
    }

    private static func outsideCode(_ line: String, _ separator: String) -> Bool {
        guard let (before, after) = line.cut(at: separator) else { return false }
        func odd(_ text: String) -> Bool { text.utf8.filter { $0 == 96 }.count % 2 == 1 }
        return !(odd(before) && odd(after))
    }
}

enum Callout {
    private static let headerLine = Pattern(#"^ {0,3}>[ \t]?\[!([^\]|\s]+)(?:\|[^\]]*)?\]([+-])?(?:[ \t]+(.*))?\z"#)
    private static let quote = Pattern("^ {0,3}>")
    private static let quotePrefix = Pattern("^ {0,3}>[ \\t]?")
    private static let metadata = Pattern(#"^ {0,3}>[ \t]?\[!sr\|card-metadata\]"#)
    private static let scheduleOnly = Pattern(#"^(?: {0,3}>[ \t]*)?<!--SR:.*-->\s*\z"#)

    static func header(_ line: String) -> (type: String, title: String)? {
        headerLine.first(line).map { ($0[1]!, ($0[3] ?? "").trimmed) }
    }
    static func isQuote(_ line: String) -> Bool { quote.matches(line) }

    static func sides(_ text: String) -> (front: String, back: String)? {
        let lines = text.lines
        guard let header = header(lines[0]) else { return nil }
        let body = lines.dropFirst().filter { !scheduleOnly.matches($0) }.prefix { !metadata.matches($0) }
        return (header.title, body.map { quotePrefix.removing(from: $0) }.joined(separator: "\n").trimmed)
    }
    static func isComplete(_ lines: [String]) -> Bool {
        guard let card = sides(lines.joined(separator: "\n")) else { return false }
        return !card.front.isEmpty && !card.back.isEmpty
    }
}

/// An "image-cloze" block. Other code blocks are passed over, so a block shown inside one is not taken for a card.
struct PictureFence {
    let open: Int, close: Int, leftEdge: Bool, closed: Bool

    private static let leadPart = Pattern(#"^\s*(?:>\s*)*"#)
    private static let anyOpening = Pattern("^(?:(`{3,})(?!.*`)|(~{3,}))")
    private static let opening = Pattern(#"^(`{3,}|~{3,})image-cloze\s*\z"#)
    private static let closing = Pattern(#"^(`{3,}|~{3,})\s*\z"#)

    static func lead(_ line: String) -> String { leadPart.first(line)?[0] ?? "" }
    private static func rest(_ line: String) -> String { String(line.dropFirst(lead(line).count)).trimmedEnd }

    static func all(_ lines: [String]) -> [PictureFence] {
        guard lines.contains(where: { $0.has("image-cloze") }) else { return [] }
        var found: [PictureFence] = [], at = 0
        while at < lines.count {
            let rest = rest(lines[at])
            guard let match = anyOpening.first(rest), let fence = match[1] ?? match[2] else {
                at += 1
                continue
            }
            let lead = lead(lines[at])
            let (close, closed) = end(lines, at, fence, quoted: lead.contains(">"))
            if opening.matches(rest) { found.append(PictureFence(open: at, close: close, leftEdge: lead.isEmpty, closed: closed)) }
            at = close + 1
        }
        return found
    }

    private static func end(_ lines: [String], _ open: Int, _ fence: String, quoted: Bool) -> (Int, Bool) {
        for at in (open + 1)..<max(lines.count, open + 1) {
            if quoted && !lines[at].trimmedStart.hasPrefix(">") { return (at - 1, false) }
            if let mark = closing.first(rest(lines[at]))?[1], mark.first == fence.first, mark.count >= fence.count { return (at, true) }
        }
        return (lines.count - 1, false)
    }
}

/// An "image-occlusion" block.
enum Occlusion {
    private static let start = Pattern(#"^(`{3,}|~{3,})image-occlusion\s*\z"#)
    private static let fenceLine = Pattern(#"^(`{3,}|~{3,})\s*\z"#)
    private static let image = Pattern(#"^\s*image\s*:\s*\S"#, ignoringCase: true)
    private static let mask = Pattern(
        #"^\s*mask\s*:\s*[\w-]+\s+(?:rect|ellipse)(?:\s+[-+]?(?:\d+\.?\d*|\.\d+)){2}\s+([-+]?(?:\d+\.?\d*|\.\d+))\s+([-+]?(?:\d+\.?\d*|\.\d+))\s*\|"#,
        ignoringCase: true)

    static func opens(_ line: String) -> Bool { start.matches(line.trimmed) }
    static func close(_ lines: [String], _ open: Int) -> Int? {
        guard let fence = start.first(lines[open].trimmed)?[1] else { return nil }
        return lines.indices.dropFirst(open + 1).first {
            guard let mark = fenceLine.first(lines[$0].trimmed)?[1] else { return false }
            return mark.first == fence.first && mark.count >= fence.count
        }
    }
    static func isReadable(_ lines: [String]) -> Bool {
        lines.contains(where: image.matches) && lines.contains {
            guard let size = mask.first($0) else { return false }
            return (Double(size[1]!) ?? 0) > 0 && (Double(size[2]!) ?? 0) > 0
        }
    }
}
