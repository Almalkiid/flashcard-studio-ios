import Foundation

/// Where a question is in a note, found by its text and the lines it was read at. Translated from the plugin's note-region.ts:
/// a question found more than once, and not where it was read, is never guessed.
struct Region {
    private(set) var first: Int, last: Int
    private var start: Int, end: Int
    private var pre = "", post = "", ending: String

    private static func isBreak(_ unit: UInt16) -> Bool { unit == 10 || unit == 13 }

    /// The offset of each line, and where its text ends.
    private struct Lines {
        var starts = [0], ends: [Int] = []
        init(_ text: [UInt16]) {
            var at = 0
            while at < text.count {
                if text[at] == 10 || text[at] == 13 {
                    ends.append(at)
                    if text[at] == 13, at + 1 < text.count, text[at + 1] == 10 { at += 1 }
                    starts.append(at + 1)
                }
                at += 1
            }
            ends.append(text.count)
        }
    }

    static func find(_ card: String, in note: String, readAt: ClosedRange<Int>) -> Region? {
        guard !card.isEmpty else { return nil }
        let text = Array(note.utf16), wanted = Array(card.utf16), lines = Lines(text)
        func string(_ range: Range<Int>) -> String { String(decoding: text[range], as: UTF16.self) }
        func ending(near line: Int) -> String {
            var at = min(line, lines.starts.count - 2)
            while at >= 0 {
                if lines.ends[at] < lines.starts[at + 1] { return string(lines.ends[at]..<lines.starts[at + 1]) }
                at -= 1
            }
            return "\n"
        }
        func endingAt(_ start: Int, _ end: Int) -> String {
            if end < text.count, isBreak(text[end]) { return text[end] == 13 && end + 1 < text.count && text[end + 1] == 10 ? "\r\n" : string(end..<(end + 1)) }
            if start > 0, isBreak(text[start - 1]) { return start > 1 && text[start - 2] == 13 && text[start - 1] == 10 ? "\r\n" : string((start - 1)..<start) }
            return "\n"
        }

        let count = card.lines.count
        var whole: [Region] = []
        for (line, start) in lines.starts.enumerated() {
            let end = start + wanted.count
            guard end <= text.count, end == text.count || isBreak(text[end]), text[start..<end].elementsEqual(wanted) else { continue }
            whole.append(Region(first: line, last: line + count - 1, start: start, end: end, ending: endingAt(start, end)))
        }
        if whole.count == 1 { return whole[0] }
        if whole.count > 1 { return whole.first { $0.first == readAt.lowerBound } }

        func run(_ first: Int, _ last: Int) -> Region? {
            guard first >= 0, last < lines.starts.count, last >= first else { return nil }
            let start = lines.starts[first], end = lines.ends[last]
            guard let (pre, post) = fit(string(start..<max(start, end)).plainLineEnds, card) else { return nil }
            return Region(first: first, last: last, start: start, end: end, pre: pre, post: post, ending: ending(near: first))
        }
        if let there = run(readAt.lowerBound, readAt.upperBound) { return there }
        let firstLine = card.lines[0].trimmed
        var only: Region?
        for first in 0...max(0, lines.starts.count - count) where first + count <= lines.starts.count {
            guard string(lines.starts[first]..<lines.ends[first]).trimmed.same(as: firstLine), let found = run(first, first + count - 1) else { continue }
            if only != nil { return nil }
            only = found
        }
        return only
    }

    /// The white space around the card in its run of lines; nil when the run is not the card.
    private static func fit(_ run: String, _ card: String) -> (String, String)? {
        if run.same(as: card) { return ("", "") }
        if let (before, after) = run.cut(at: card), before.trimmed.isEmpty, after.trimmed.isEmpty { return (before, after) }
        let left = run.lines, right = card.lines
        return left.count == right.count && zip(left, right).allSatisfy { $0.trimmed.same(as: $1.trimmed) } ? ("", "") : nil
    }

    /// The note with the card replaced. A line that stays the same keeps the spaces it had at its end.
    func replacing(in note: String, with new: String) -> String {
        let text = Array(note.utf16)
        func string(_ range: Range<Int>) -> String { String(decoding: text[range], as: UTF16.self) }
        let run = Array(string(start..<end).plainLineEnds.utf16)
        let onLastLine = !post.isEmpty && !post.has("\n")
        let card = String(decoding: run[pre.utf16.count..<(run.count - post.utf16.count)], as: UTF16.self)
        let old = (onLastLine ? card + post : card).lines
        var lastKept = false
        let kept = new.lines.enumerated().map { at, line -> String in
            guard at < old.count, !old[at].same(as: line), old[at].trimmedEnd.same(as: line) else { return line }
            if at == old.count - 1 { lastKept = true }
            return old[at]
        }
        let after = onLastLine && lastKept ? "" : post
        return string(0..<start) + pre + kept.joined(separator: ending) + after + string(end..<text.count)
    }
}
