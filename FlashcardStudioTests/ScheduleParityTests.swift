import XCTest
@testable import FlashcardCore

/// The Swift FSRS-7 against the plugin's own answers (parity/schedule.ts).
final class ScheduleParityTests: XCTestCase {
    struct Card: Decodable {
        var due: Double, interval: Double, stability: Double, difficulty: Double, state: Int, reps: Double, lapses: Double
        var learningSteps: Double, lastReview: Double?, fast: [Double]?

        var value: FsrsState {
            FsrsState(due: due, interval: interval, stability: stability, difficulty: difficulty, state: LearningState(rawValue: state)!,
                      reps: reps, lapses: lapses, learningSteps: learningSteps, lastReview: lastReview,
                      fsrs7: fast.map { Traces(stability: $0[0], stabilityFast: $0[1]) })
        }
    }
    struct Case: Decodable { var key: String, now: Double, card: Card?, answers: [Card] }
    struct Group: Decodable { var fuzz: Bool, retention: Double, learning: String, relearning: String, maximum: Double, cases: [Case] }

    func testSameAnswersAsThePlugin() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "schedule", withExtension: "json", subdirectory: "Fixtures"))
        let groups = try JSONDecoder().decode([Group].self, from: Data(contentsOf: url))
        var checked = 0, wrong = 0
        for (g, group) in groups.enumerated() {
            var settings = ScheduleSettings()
            settings.fuzz = group.fuzz
            settings.retention = group.retention
            settings.maximumInterval = group.maximum
            settings.learningSteps = try XCTUnwrap(ScheduleSettings.steps(group.learning))
            settings.relearningSteps = try XCTUnwrap(ScheduleSettings.steps(group.relearning))
            let scheduler = Scheduler(settings)
            for (c, item) in group.cases.enumerated() {
                let answers = try scheduler.answers(item.card?.value, now: item.now, key: item.key)
                for grade in Grade.allCases {
                    let ours = answers[grade]!, theirs = item.answers[grade.rawValue - 1].value
                    checked += 1
                    if !same(ours, theirs) {
                        wrong += 1
                        if wrong <= 5 { XCTFail("group \(g) case \(c) \(grade)\n ours   \(ours)\n plugin \(theirs)\n card \(String(describing: item.card))") }
                    }
                }
            }
        }
        print("schedule parity: \(checked) answers, \(wrong) different")
        XCTAssertEqual(wrong, 0)
        XCTAssertGreaterThan(checked, 10_000)
    }

    /// Dates, counts and states exactly; memory to one part in ten million.
    private func same(_ a: FsrsState, _ b: FsrsState) -> Bool {
        func near(_ x: Double, _ y: Double) -> Bool { abs(x - y) <= max(2e-8, abs(y) * 1e-7) }
        return a.due == b.due && a.interval == b.interval && a.state == b.state && a.reps == b.reps && a.lapses == b.lapses
            && a.learningSteps == b.learningSteps && a.lastReview == b.lastReview && near(a.stability, b.stability)
            && near(a.difficulty, b.difficulty) && near(a.fsrs7!.stability, b.fsrs7!.stability) && near(a.fsrs7!.stabilityFast, b.fsrs7!.stabilityFast)
    }

    func testNumbersPrintAsInTheNotes() {
        for (value, text) in [(0, "0"), (5, "5"), (0.1, "0.1"), (36525, "36525"), (2.30650001, "2.30650001"), (0.00001234, "0.00001234"),
                              (1e-7, "1e-7"), (1.5e-8, "1.5e-8"), (1e21, "1e+21"), (1766404800123, "1766404800123"), (-3.25, "-3.25"),
                              (123456789012345680000, "123456789012345680000")] as [(Double, String)] {
            XCTAssertEqual(jsNumber(value), text)
        }
    }
}
