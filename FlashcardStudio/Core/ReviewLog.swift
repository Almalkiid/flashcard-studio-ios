import Foundation

/// One answer in the review history, with the plugin's own short field names, one JSON object per line.
public struct LogEntry: Codable, Equatable, Sendable {
    /// When, in milliseconds
    public var t: Double
    /// Card id
    public var c: String
    /// 1 Again, 2 Hard, 3 Good, 4 Easy
    public var r: Int
    /// 0 learning, 1 review, 2 relearning
    public var k: Int
    /// 1 when the card was new
    public var n: Int?
    /// The new and the previous interval in days
    public var ivl: Double, li: Double
    public var s: Double?, d: Double?
    /// Time taken, in milliseconds
    public var ms: Double
    /// Deck and note
    public var dk: String, f: String

    var isNew: Bool { n == 1 && r != 0 && k != 3 }
    var isReview: Bool { k == 1 && r != 0 }

    init(card: Card, grade: Grade, before: FsrsState?, now: Millis, took: Double) {
        let after = card.schedule!
        t = now
        c = card.meta.id ?? ""
        r = grade.rawValue
        k = before?.state == .review ? 1 : before?.state == .relearning ? 2 : 0
        n = before == nil || before?.state == .new ? 1 : nil
        ivl = roundTo(max(0, (after.due - now) / dayMs), 4)
        li = before?.interval ?? 0
        s = roundTo(after.stability, 2)
        d = roundTo(after.difficulty, 2)
        ms = min(max(0, jsRound(took)), 60_000)
        dk = card.question.note.folders.joined(separator: "/")
        f = card.question.note.path
    }

    /// The line as the plugin writes it: the same order of fields, and nothing for the absent ones.
    var line: String {
        func text(_ value: String) -> String {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .withoutEscapingSlashes
            return String(decoding: (try? encoder.encode(value)) ?? Data("\"\"".utf8), as: UTF8.self)
        }
        var fields = ["\"t\":\(jsNumber(t))", "\"c\":\(text(c))", "\"r\":\(r)", "\"k\":\(k)"]
        if let n { fields.append("\"n\":\(n)") }
        fields += ["\"ivl\":\(jsNumber(ivl))", "\"li\":\(jsNumber(li))"]
        if let s { fields.append("\"s\":\(jsNumber(s))") }
        if let d { fields.append("\"d\":\(jsNumber(d))") }
        fields += ["\"ms\":\(jsNumber(ms))", "\"dk\":\(text(dk))", "\"f\":\(text(f))"]
        return "{" + fields.joined(separator: ",") + "}"
    }
}

/// The history's files: one a month for each device, so two devices never write the same file.
public enum LogFile {
    private static let marker = "flashcard-studio: review-log", fence = "```srlog"

    static func header(_ device: String) -> String {
        "---\n\(marker)\ndevice: \(device)\n---\nReview history written by Flashcard Studio. One JSON object per line. Do not edit.\n\n\(fence)\n"
    }
    public static func name(_ time: Millis, device: String) -> String { "\(Day.of(time).prefix(7)) \(device).md" }

    /// The entries in a file; a line that is not a whole entry is passed over.
    public static func read(_ text: String) -> [LogEntry] {
        let lines = text.plainLineEnds.lines
        guard lines.first == "---", lines.prefix(6).contains(marker), let start = lines.firstIndex(where: { $0.trimmed == fence }) else { return [] }
        return lines[(start + 1)...].compactMap { line in
            guard let entry = try? JSONDecoder().decode(LogEntry.self, from: Data(line.utf8)), (0...4).contains(entry.r), (0...4).contains(entry.k),
                  abs(entry.t) < 1e14 else { return nil }
            return entry
        }
    }
    public static func adding(_ entry: LogEntry, to text: String?, device: String) -> String {
        let before = text ?? header(device)
        return before + (before.hasSuffix("\n") ? "" : "\n") + entry.line + "\n"
    }
    /// Without the last line equal to the entry; nil when there is none.
    public static func removing(_ entry: LogEntry, from text: String) -> String? {
        var lines = text.lines
        guard let at = lines.lastIndex(where: { $0.trimmed == entry.line }) else { return nil }
        lines.remove(at: at)
        return lines.joined(separator: "\n")
    }
}

public struct DailyLimits: Equatable, Sendable {
    public var on = true
    public var newCards = 20
    public var reviews = 200
    public init() {}
}

/// What was done today, by the plugin's rule: a card counts once as a review, and not at all when it was new today.
struct TodayCounts {
    private(set) var newDone = 0
    private var introduced: Set<String> = [], reviewed: Set<String> = []
    private var reviewsWithoutId = 0
    var reviewsDone: Int { reviewed.count + reviewsWithoutId }

    init(_ entries: [LogEntry], since start: Millis) {
        for entry in entries.filter({ $0.t >= start }).sorted(by: { $0.t < $1.t }) { add(entry) }
    }
    mutating func add(_ entry: LogEntry) {
        if entry.isNew {
            newDone += 1
            if !entry.c.isEmpty { introduced.insert(entry.c) }
        } else if entry.isReview, !counted(entry.c) {
            if entry.c.isEmpty { reviewsWithoutId += 1 } else { reviewed.insert(entry.c) }
        }
    }
    func counted(_ id: String?) -> Bool { id.map { introduced.contains($0) || reviewed.contains($0) } ?? false }
}
