import SwiftUI

/// A card's Markdown, drawn.
struct CardTextView: View {
    let blocks: [TextBlock]
    var size: Font = .body
    /// The first line is the answer itself, so it is larger than the details under it
    private var leads = false

    init(_ text: String, size: Font = .body, leads: Bool = false) {
        blocks = TextBlock.read(text)
        self.size = size
        self.leads = leads
    }
    private init(blocks: [TextBlock], size: Font) {
        self.blocks = blocks
        self.size = size
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { at, block in
                if leads, at == 0, blocks.count > 1, case .paragraph(let text) = block { Text(Inline.read(text)).font(.title3).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true) }
                else { draw(block) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func draw(_ block: TextBlock) -> some View {
        switch block {
        case .paragraph(let text): words(text)
        case .heading(let text): Text(Inline.read(text)).font(.headline).foregroundStyle(Palette.text)
        case .item(_, _, let text) where Aside(text) != nil: aside(text, Aside(text)!)
        case .item(let depth, let mark, let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(mark).font(size).foregroundStyle(Palette.muted)
                words(text)
            }
            .padding(.leading, CGFloat(depth) * 18)
        case .table(let rows): table(rows)
        case .code(let text):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(text).font(.system(.callout, design: .monospaced)).foregroundStyle(Palette.text).padding(12)
            }
            .background(Palette.track, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        case .callout(let kind, let title, let body): callout(kind, title, body)
        case .rule: Divider()
        }
    }

    private func words(_ text: String) -> some View {
        Text(Inline.read(text)).font(size).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
    }

    /// A list item that starts with "Example" or "Exam trap" stands out in its own colour.
    private enum Aside {
        case example, warning, tip
        init?(_ text: String) {
            let start = text.replacingOccurrences(of: "*", with: "").lowercased()
            if start.hasPrefix("example") { self = .example }
            else if start.hasPrefix("exam trap") { self = .warning }
            else if start.hasPrefix("memory help") || start.hasPrefix("memory tip") { self = .tip }
            else { return nil }
        }
    }
    private func aside(_ text: String, _ kind: Aside) -> some View {
        let (symbol, ink, soft): (String, Color, Color) = switch kind {
        case .example: ("quote.bubble.fill", Palette.violetInk, Palette.violetSoft)
        case .warning: ("exclamationmark.triangle.fill", Palette.orangeInk, Palette.orangeSoft)
        case .tip: ("lightbulb.fill", Palette.greenInk, Palette.greenSoft)
        }
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.subheadline).foregroundStyle(ink).accessibilityHidden(true)
            words(text)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func table(_ rows: [[String]]) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { at, row in
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                        Text(Inline.read(cell)).font(.subheadline.weight(at == 0 ? .semibold : .regular)).foregroundStyle(Palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
                .background(at == 0 ? Palette.track : .clear)
                if at < rows.count - 1 { Divider() }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.edge, lineWidth: 1.5))
    }

    private func callout(_ kind: String, _ title: String, _ body: [TextBlock]) -> some View {
        let (symbol, ink, soft): (String, Color, Color) = switch kind {
        case "tip", "hint", "important": ("lightbulb.fill", Palette.greenInk, Palette.greenSoft)
        case "success", "check", "done": ("checkmark.circle.fill", Palette.greenInk, Palette.greenSoft)
        case "warning", "caution", "attention": ("exclamationmark.triangle.fill", Palette.orangeInk, Palette.orangeSoft)
        case "danger", "error", "bug", "failure", "fail", "missing": ("xmark.octagon.fill", Palette.redInk, Palette.redSoft)
        case "example": ("list.bullet.rectangle.fill", Palette.violetInk, Palette.violetSoft)
        case "quote", "cite": ("quote.opening", Palette.muted, Palette.track)
        default: ("info.circle.fill", Palette.blueInk, Palette.blueSoft)
        }
        return VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: symbol).accessibilityHidden(true)
                    Text(Inline.read(title))
                }
                .font(.subheadline.bold()).foregroundStyle(ink)
            }
            if !body.isEmpty { AnyView(CardTextView(blocks: body, size: .callout)) }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Bold, italic, code, links, coloured words and blanks inside a line.
enum Inline {
    private static let colours: [(name: String, ink: Color)] = [
        ("red", Palette.redInk), ("orange", Palette.orangeInk), ("yellow", Palette.retryInk), ("green", Palette.greenInk), ("cyan", Palette.blueInk),
        ("blue", Palette.blueInk), ("purple", Palette.violetInk), ("pink", Palette.redInk), ("gray", Palette.muted), ("grey", Palette.muted),
    ]
    /// Private characters stand for the spans while the Markdown is read
    private static let firstSpan: UInt32 = 0xE210, plainSpan: Character = "\u{E22E}", endSpan: Character = "\u{E22F}"
    private static let span = try! NSRegularExpression(pattern: "<(/?)(span|font|mark|br|b|strong|i|em|u|s|sub|sup|small|div|p)\\b([^>]*)>", options: .caseInsensitive)

    private static func marked(_ text: String) -> String {
        // ==Highlighted== words are shown in colour
        let text = text.contains("==") ? text.replacingOccurrences(of: #"==(?=\S)([^=\n]+?)(?<=\S)=="#, with: "<span purple>$1</span>", options: .regularExpression) : text
        guard text.contains("<") else { return text }
        let source = text as NSString
        var out = "", at = 0
        for tag in span.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            out += source.substring(with: NSRange(location: at, length: tag.range.location - at))
            at = tag.range.location + tag.range.length
            let closes = tag.range(at: 1).length > 0, inside = source.substring(with: tag.range(at: 3)).lowercased()
            switch source.substring(with: tag.range(at: 2)).lowercased() {
            case "br": out += "\n"
            case "b", "strong": out += "**"
            case "i", "em": out += "*"
            case "span", "font":
                if closes { out.append(endSpan) }
                else if let colour = colours.firstIndex(where: { inside.contains($0.name) }) { out.unicodeScalars.append(Unicode.Scalar(firstSpan + UInt32(colour))!) }
                else { out.append(plainSpan) }
            default: break
            }
        }
        return out + source.substring(from: at)
    }

    static func read(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)
        let source = marked(text)
        let parsed = (try? AttributedString(markdown: source, options: options)) ?? AttributedString(source)
        var out = AttributedString(), spans: [Color?] = [], blank: Character?
        for run in parsed.runs {
            var piece = ""
            func flush() {
                guard !piece.isEmpty else { return }
                var part = AttributedString(piece, attributes: run.attributes)
                if run.inlinePresentationIntent?.contains(.code) == true { part.backgroundColor = Palette.track }
                if let colour = spans.last(where: { $0 != nil }) ?? nil { part.foregroundColor = colour }
                switch blank {
                case ClozeMark.open: part.foregroundColor = Palette.main; part.inlinePresentationIntent = .stronglyEmphasized
                case ClozeMark.shown: part.foregroundColor = Palette.greenInk; part.inlinePresentationIntent = .stronglyEmphasized
                case ClozeMark.hidden: part.foregroundColor = Palette.muted
                default: break
                }
                out += part
                piece = ""
            }
            for c in parsed.characters[run.range] {
                switch c {
                case ClozeMark.open, ClozeMark.hidden: flush(); blank = c; piece = "["
                case ClozeMark.shown: flush(); blank = c
                case ClozeMark.close:
                    if blank != ClozeMark.shown { piece += "]" }
                    flush()
                    blank = nil
                case endSpan: flush(); _ = spans.popLast()
                case plainSpan: flush(); spans.append(nil)
                default:
                    if let code = c.unicodeScalars.first?.value, code >= firstSpan, code < firstSpan + UInt32(colours.count) { flush(); spans.append(colours[Int(code - firstSpan)].ink) }
                    else { piece.append(c) }
                }
            }
            flush()
        }
        return out
    }
}
