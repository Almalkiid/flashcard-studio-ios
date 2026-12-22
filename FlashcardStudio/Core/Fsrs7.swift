import Foundation

// FSRS-7: two memory traces and times in parts of a day, translated from ts-fsrs 6.0.1 (MIT) and srs-kit 1.0.1
// (BSD-3-Clause), both by Open Spaced Repetition, and from the plugin's own scheduler around them.

struct Fsrs7Memory: Equatable {
    var stability = 0.0, stabilityFast = 0.0, difficulty = 0.0
}

struct Fsrs7Model {
    static let w: [Double] = [
        0.1104, 2.2395, 3.9221, 11.7841, 6.1686, 0.6457, 3.6807, 1.9795, 0, 1.3826, 0.7024, 0.5999, 0.8146, 0.6398, 1, 1.3207, 0.6707,
        3.8668, 0.4416, 0.0934, 1.8631, 0.6162, 1.0869, 0.1567, 0.0801, 0.2421, 0.9464, 0.1433, 0.7145, 0, 0.5667, 0.3734, 0.5333, 0.3048,
    ]
    private static let sMin = 1e-4, sMax = 36500.0, minT = 1.0 / 86400

    private struct Fast {
        let decay: Double, scale: Double
        init(_ s: Double) {
            decay = -clamp(w[23] * pow(s, w[33] - 0.3), 0.01, 0.95)
            scale = (exp(min(log(w[25]) / decay, 60)) - 1) / s
        }
        func at(_ days: Double) -> (recall: Double, slope: Double) {
            let base = 1 + scale * max(days, 0)
            return (pow(base, decay), decay * pow(base, decay - 1) * scale)
        }
    }

    private struct Curve {
        let fast: Fast, decay: Double, scale: Double, fastWeight: Double, slowWeight: Double

        init(_ memory: Fsrs7Memory) {
            let s = clamp(memory.stability, sMin, sMax), sFast = clamp(memory.stabilityFast, sMin, sMax)
            let d = clamp(memory.difficulty, 1, 10)
            fast = Fast(sFast)
            decay = -clamp(w[24], 0.01, 0.95)
            scale = (pow(w[26], 1 / decay) - 1) * exp((d - 5) * (w[32] - 0.3)) / s
            fastWeight = w[27] * pow(sFast, -w[29])
            slowWeight = w[28] * pow(s, w[30]) * exp((d - 5) * (w[31] - 0.5))
        }

        func at(_ time: Double) -> (recall: Double, slope: Double) {
            let days = max(time, 0), quick = fast.at(days), total = fastWeight + slowWeight
            let base = 1 + scale * days
            let slow = pow(base, decay), slope = decay * pow(base, decay - 1) * scale
            return ((fastWeight * quick.recall + slowWeight * slow) / total * 0.99998 + 1e-5,
                    (fastWeight * quick.slope + slowWeight * slope) / total * 0.99998)
        }
    }

    static func recall(_ memory: Fsrs7Memory, days: Double) -> Double { Curve(memory).at(days).recall }

    /// The days until recall falls to the retention asked for.
    static func interval(_ memory: Fsrs7Memory, retention: Double) -> Double {
        let target = clamp(retention, 1e-4, 0.9999)
        if target >= 0.9999 { return 0 }
        let curve = Curve(memory)
        let largest = max(clamp(memory.stability, sMin, sMax), clamp(memory.stabilityFast, sMin, sMax))
        var logT = log(largest)
        for _ in 0..<7 {
            logT = clamp(logT, log(minT), log(sMax))
            let t = clamp(exp(logT), minT, sMax)
            let (recall, slope) = curve.at(t)
            logT -= clamp((recall - target) / min(slope * t, -1e-12), -4, 4)
            if !logT.isFinite { break }
        }
        let found = logT.isFinite ? clamp(exp(logT), 0, sMax) : .nan
        if abs(curve.at(found).recall - target) <= 0.001 { return found }
        var low = 0.0, high = min(max(largest, 1), sMax)
        while curve.at(high).recall > target && high < sMax { high = min(high * 2, sMax) }
        for _ in 0..<50 {
            let middle = (low + high) / 2
            if curve.at(middle).recall > target { low = middle } else { high = middle }
        }
        return (low + high) / 2
    }

    private static func firstDifficulty(_ grade: Grade) -> Double { w[4] - exp(w[5] * Double(grade.rawValue - 1)) + 1 }

    private static func stability(_ s: Double, _ d: Double, _ r: Double, _ grade: Grade, from i: Int) -> Double {
        let kept = min(s, w[i + 3] * (pow(s + 1, w[i + 4]) - 1) * exp((1 - r) * w[i + 5]))
        if grade == .again { return kept }
        let bonus = (grade == .hard ? w[i + 6] : 1) * (grade == .easy ? w[i + 7] : 1)
        return max(kept, s * (exp(w[i] - 1.5) * (11 - d) * pow(s, -w[i + 1]) * (exp((1 - r) * w[i + 2]) - 1) * bonus + 1))
    }

    static func next(_ memory: Fsrs7Memory, days: Double, _ grade: Grade) throws -> Fsrs7Memory {
        if memory == Fsrs7Memory() {
            let s = clamp(w[grade.rawValue - 1], sMin, sMax)
            return Fsrs7Memory(stability: clamp(roundTo(s, 8), sMin, sMax), stabilityFast: clamp(roundTo(s * 0.8, 8), sMin, sMax),
                               difficulty: clamp(roundTo(firstDifficulty(grade), 8), 1, 10))
        }
        guard memory.stability > 0, memory.stabilityFast > 0 else { throw ScheduleError.invalidMemory }
        let s = clamp(memory.stability, sMin, sMax), sFast = clamp(memory.stabilityFast, sMin, sMax), d = clamp(memory.difficulty, 1, 10)
        let r = recall(memory, days: days)
        let slow = stability(s, d, r, grade, from: 7)
        var fast = stability(sFast, d, Fast(sFast).at(days).recall, grade, from: 15)
        if grade == .again { fast = min(fast, slow * 0.8) }
        var change = -w[6] * Double(grade.rawValue - 3)
        if grade == .again { change *= r + 0.1 }
        let difficulty = 0.01 * firstDifficulty(.easy) + 0.99 * (d + (10 - d) * change / 9)
        return Fsrs7Memory(stability: clamp(roundTo(slow, 8), sMin, sMax), stabilityFast: clamp(roundTo(fast, 8), sMin, sMax),
                           difficulty: clamp(roundTo(difficulty, 8), 1, 10))
    }
}

struct Fsrs7 {
    private let settings: ScheduleSettings
    private let retention: Double

    init(_ settings: ScheduleSettings) {
        self.settings = settings
        retention = pow(settings.retention, 1 / settings.calibration)
    }

    static func memory(_ card: FsrsState) -> Fsrs7Memory {
        Fsrs7Memory(stability: card.fsrs7?.stability ?? card.stability, stabilityFast: card.fsrs7?.stabilityFast ?? card.stability,
                    difficulty: card.difficulty)
    }

    static func seed(_ card: FsrsState) -> String {
        "\(card.lastReview.map(jsNumber) ?? "new")_\(jsNumber(card.reps))_\(card.fsrs7.map { jsNumber($0.stability) } ?? "undefined")_\(jsNumber(card.difficulty))"
    }

    func answers(_ card: FsrsState, now: Millis, seed: String) throws -> [Grade: FsrsState] {
        var last = card.lastReview
        if card.state != .new, last == nil || last! <= 0 { last = now }
        if let l = last, l > now { last = now }
        let elapsed = card.state == .new ? 0 : (now - (last ?? now)) / dayMs
        let before = Self.memory(card)
        let steps = card.state == .relearning || card.state == .review ? settings.relearningSteps : settings.learningSteps
        let at = Int(max(0, card.learningSteps.rounded(.towardZero)))
        let reps = max(0, card.reps.rounded(.towardZero)), lapses = max(0, card.lapses.rounded(.towardZero))
        let share = settings.fuzz ? firstRandom(seed + jsNumber(reps + 1)) : 0

        var memories: [Grade: Fsrs7Memory] = [:], intervals: [Double] = []
        var result: [Grade: FsrsState] = [:]
        for grade in Grade.allCases {
            let memory = try Fsrs7Model.next(before, days: elapsed, grade)
            memories[grade] = memory
            let step = step(steps, at, card.state, grade)
            let days: Double
            if let step {
                days = step.days
            } else {
                var model = Fsrs7Model.interval(memory, retention: retention)
                if settings.fuzz, model >= 2.5 {
                    model = FuzzRange(interval: model, elapsedDays: elapsed, maximum: settings.maximumInterval).pick(share)
                }
                days = steps.isEmpty ? model : max(model, 1)
            }
            intervals.append(days)
            // A step keeps its exact delay; other answers stay after the ones below them
            let scheduled = step?.days ?? min(ordered(intervals), settings.maximumInterval)
            let learning = scheduled < 1
            let whole = learning ? 0 : max(1, jsRound(scheduled))
            result[grade] = FsrsState(
                due: learning ? (now + scheduled * dayMs).rounded(.towardZero) : now + whole * dayMs,
                interval: whole,
                stability: roundTo(Fsrs7Model.interval(memory, retention: 0.9), 8),
                difficulty: roundTo(memory.difficulty, 8),
                state: !learning ? .review : card.state == .new ? .learning : card.state == .review ? .relearning : card.state,
                reps: reps + 1,
                lapses: lapses + (grade == .again && card.state == .review ? 1 : 0),
                learningSteps: learning ? step?.next ?? 0 : 0,
                lastReview: now,
                fsrs7: Traces(stability: roundTo(memory.stability, 8), stabilityFast: roundTo(memory.stabilityFast, 8)))
        }
        return result
    }

    private func step(_ steps: [Double], _ at: Int, _ state: LearningState, _ grade: Grade) -> (days: Double, next: Double)? {
        guard at < steps.count else { return nil }
        let minutes: Double, next: Double
        switch (grade, state) {
        case (.again, .review): (minutes, next) = (steps[at], 0)
        case (_, .review), (.easy, _): return nil
        case (.again, _): (minutes, next) = (steps[0], 0)
        case (.hard, _): (minutes, next) = (steps.count == 1 ? steps[0] * 1.5 : (steps[0] + steps[1]) / 2, Double(at))
        case (.good, _):
            guard at + 1 < steps.count else { return nil }
            (minutes, next) = (steps[at + 1], Double(at + 1))
        }
        let exact = jsRound(max(0, minutes) * 60) / 60
        return exact > 0 ? (exact / 1440, next) : nil
    }

    /// Keeps an answer's interval after those of the answers below it.
    private func ordered(_ candidates: [Double]) -> Double {
        func seconds(_ days: Double) -> Double { jsRound(days * 86400) }
        var day: Double?, subDay = candidates[0]
        for (i, interval) in candidates.enumerated() {
            if interval >= 1 {
                day = min(day.map { max(interval, $0 + 1) } ?? interval, settings.maximumInterval)
            } else if day == nil, i > 0 {
                let raised = max(interval, subDay)
                subDay = subDay > 0 && seconds(interval) >= seconds(candidates[i - 1]) && seconds(raised) == seconds(subDay) ? subDay + 1.0 / 86400 : raised
            }
        }
        return day ?? subDay
    }

    /// The first number of mulberry32 seeded with the FNV-1a hash of the text.
    private func firstRandom(_ seed: String) -> Double {
        var hash: UInt32 = 2_166_136_261
        for unit in seed.utf16 { hash = (hash ^ UInt32(unit)) &* 16_777_619 }
        var t = hash &+ 1_831_565_813
        t = (t ^ (t >> 15)) &* (t | 1)
        t ^= t &+ (t ^ (t >> 7)) &* (t | 61)
        return Double(t ^ (t >> 14)) / 4_294_967_296
    }
}

/// Answers cards with FSRS-7.
public struct Scheduler {
    public let settings: ScheduleSettings
    private let model: Fsrs7

    public init(_ settings: ScheduleSettings) {
        self.settings = settings
        model = Fsrs7(settings)
    }

    /// What each answer would do. `card` is nil when it was never reviewed; `key` (its note's path, or its id after a reset) seeds the fuzz.
    /// A card scheduled by an older FSRS starts both traces from its stability.
    public func answers(_ card: FsrsState?, now: Millis, key: String) throws -> [Grade: FsrsState] {
        guard let card, card.state != .new else { return try model.answers(FsrsState(due: now), now: now, seed: "new:\(key)") }
        return try model.answers(card, now: now, seed: Fsrs7.seed(card))
    }
}
