import Foundation

public enum Grade: Int, CaseIterable, Codable, Sendable { case again = 1, hard, good, easy }
public enum LearningState: Int, Codable, Sendable { case new = 0, learning, review, relearning }

public struct Traces: Equatable, Sendable {
    public var stability: Double
    public var stabilityFast: Double
}

/// A card's schedule. One written by another FSRS version has no traces.
public struct FsrsState: Equatable, Sendable {
    public var due: Millis
    public var interval: Double
    public var stability: Double
    public var difficulty: Double
    public var state: LearningState
    public var reps: Double
    public var lapses: Double
    public var learningSteps: Double
    public var lastReview: Millis?
    public var fsrs7: Traces?

    public init(due: Millis, interval: Double = 0, stability: Double = 0, difficulty: Double = 0, state: LearningState = .new,
                reps: Double = 0, lapses: Double = 0, learningSteps: Double = 0, lastReview: Millis? = nil, fsrs7: Traces? = nil) {
        self.due = due; self.interval = interval; self.stability = stability; self.difficulty = difficulty; self.state = state
        self.reps = reps; self.lapses = lapses; self.learningSteps = learningSteps; self.lastReview = lastReview; self.fsrs7 = fsrs7
    }
}

public struct ScheduleSettings: Equatable, Sendable {
    public var retention = 0.9
    public var fuzz = true
    public var maximumInterval = 36525.0
    /// In minutes
    public var learningSteps: [Double] = [1, 10]
    public var relearningSteps: [Double] = [10]
    /// FSRS-7's recall correction; 1 for none
    public var calibration = 1.0

    public init() {}

    /// Steps such as "1m 10m"; nil when one of them cannot be read.
    public static func steps(_ text: String) -> [Double]? {
        var minutes: [Double] = []
        for token in text.split(whereSeparator: { $0 == "," || $0.isWhitespace }) {
            let number = token.dropLast()
            guard let unit = token.last, let first = number.first, first != "0", number.count <= 6,
                  number.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Double(String(number)) else { return nil }
            switch unit {
            case "m": minutes.append(value)
            case "h": minutes.append(value * 60)
            case "d": minutes.append(value * 1440)
            default: return nil
            }
        }
        return minutes
    }
}

public enum ScheduleError: Error, Equatable { case invalidMemory }
