import XCTest

/// Goes through the sample deck as a person would. Pictures of each screen are kept with the results.
final class StudyTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        app.launchArguments = ["-sampleOnly", "-newCards", "20", "-readAloud", "NO", "-highlights", "NO"]
        // TEST_RUNNER_OPEN=1 opens a foldable iPhone, 0 closes it
        if let open = ProcessInfo.processInfo.environment["OPEN"] {
            XCUIDevice.shared.hinge?.angle = open == "1" ? 180 : 0
            Thread.sleep(forTimeInterval: 2.5)
        }
        if ProcessInfo.processInfo.environment["BIG"] == "1" {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXL"]
        }
        app.launch()
    }
    private func picture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Taps a choice, after scrolling it out from behind the button at the bottom.
    private func choose(_ name: String) {
        let choice = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch, check = app.buttons["Check"]
        for _ in 0..<6 where check.exists && check.frame.width > 100 && choice.frame.maxY > check.frame.minY { app.swipeUp(velocity: .slow) }
        choice.tap()
    }

    func testStudyTheWholeSample() {
        XCTAssertTrue(app.staticTexts["10 new"].waitForExistence(timeout: 15))
        picture("home")
        app.buttons["Start"].tap()
        XCTAssertTrue(app.staticTexts["10 cards left"].waitForExistence(timeout: 5))
        var seen: Set<String> = []
        for turn in 1...10 {
            let show = app.buttons["Show answer"], check = app.buttons["Check"]
            if show.waitForExistence(timeout: 2) {
                if seen.insert("card").inserted { picture("question") }
                show.tap()
            } else if check.exists {
                choose("Venus")
                choose("Mercury")
                check.tap()
                XCTAssertEqual(app.staticTexts["verdict"].label, "Right")
            } else {
                choose("Mercury")
                picture("choice")
            }
            XCTAssertTrue(app.buttons["Easy"].waitForExistence(timeout: 3))
            picture("answer \(turn)")
            // Longer than the guard against double taps
            Thread.sleep(forTimeInterval: 0.6)
            app.buttons["Easy"].tap()
            if turn == 1 {
                XCTAssertTrue(app.staticTexts["9 cards left"].waitForExistence(timeout: 3))
                Thread.sleep(forTimeInterval: 0.6)
                app.buttons["Undo"].tap()
                XCTAssertTrue(app.staticTexts["10 cards left"].waitForExistence(timeout: 3))
                break
            }
        }
    }

    func testAnswerAllThenStatistics() {
        XCTAssertTrue(app.buttons["Start"].waitForExistence(timeout: 15))
        app.buttons["Start"].tap()
        for turn in 1...10 {
            let show = app.buttons["Show answer"], check = app.buttons["Check"]
            if show.waitForExistence(timeout: 2) { show.tap() } else {
                let several = check.exists
                if several { choose("Venus") }
                choose("Mercury")
                if several { check.tap() }
                XCTAssertEqual(app.staticTexts["verdict"].label, "Right")
            }
            XCTAssertTrue(app.buttons["Easy"].waitForExistence(timeout: 3))
            picture("answer \(turn)")
            Thread.sleep(forTimeInterval: 0.6)
            app.buttons["Easy"].tap()
        }
        XCTAssertTrue(app.staticTexts["You answered 10 cards."].waitForExistence(timeout: 5))
        picture("done")
        app.buttons["Back to courses"].tap()
        XCTAssertTrue(app.staticTexts["Done for today"].waitForExistence(timeout: 5))
        app.buttons["Statistics"].tap()
        XCTAssertTrue(app.staticTexts["Answers in the last 14 days"].waitForExistence(timeout: 5))
        picture("statistics")
    }

    func testSetAsideUndoAndBringBack() {
        XCTAssertTrue(app.buttons["Start"].waitForExistence(timeout: 15))
        app.buttons["Start"].tap()
        XCTAssertTrue(app.staticTexts["10 cards left"].waitForExistence(timeout: 5))
        func setAside() {
            Thread.sleep(forTimeInterval: 0.6)
            app.buttons["Card options"].tap()
            app.buttons["Set aside"].tap()
            XCTAssertTrue(app.staticTexts["9 cards left"].waitForExistence(timeout: 5))
        }
        setAside()
        Thread.sleep(forTimeInterval: 0.6)
        app.buttons["Undo"].tap()
        XCTAssertTrue(app.staticTexts["10 cards left"].waitForExistence(timeout: 5))
        setAside()
        // Straight back into the deck: what was just saved is there
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Start"].waitForExistence(timeout: 5))
        app.buttons["Start"].tap()
        XCTAssertTrue(app.staticTexts["9 cards left"].waitForExistence(timeout: 5))
        app.buttons["Close"].tap()
        XCTAssertTrue(app.staticTexts["9 new"].waitForExistence(timeout: 5))
        app.buttons["Statistics"].tap()
        let row = app.buttons["set aside"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        for _ in 0..<6 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.buttons["Bring back"].waitForExistence(timeout: 5))
        picture("set aside")
        app.buttons["Bring back"].tap()
        XCTAssertTrue(app.staticTexts["No cards are set aside."].waitForExistence(timeout: 5))
    }

    func testUnitsExamDateAndPractice() {
        XCTAssertTrue(app.buttons["Units and exam date"].waitForExistence(timeout: 15))
        app.buttons["Units and exam date"].tap()
        let exam = app.switches["Exam date"]
        XCTAssertTrue(exam.waitForExistence(timeout: 5))
        exam.switches.firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'new card' AND label CONTAINS 'a day until'")).firstMatch.waitForExistence(timeout: 5))
        picture("course")
        exam.switches.firstMatch.tap()
        // One unit alone, and a card that is forgotten in it
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Trees'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Show answer"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Trees"].exists)
        app.buttons["Show answer"].tap()
        Thread.sleep(forTimeInterval: 0.6)
        app.buttons["Again"].tap()
        Thread.sleep(forTimeInterval: 0.6)
        app.buttons["Close"].tap()
        XCTAssertTrue(app.staticTexts["1 of 10 cards started"].waitForExistence(timeout: 5))
        app.buttons["Units and exam date"].tap()
        app.buttons["Practise 1 weak card"].tap()
        XCTAssertTrue(app.buttons["Show answer"].waitForExistence(timeout: 5))
        app.buttons["Show answer"].tap()
        XCTAssertFalse(app.buttons["Easy"].exists)
        picture("practice")
        Thread.sleep(forTimeInterval: 0.6)
        app.buttons["Got it"].tap()
        XCTAssertTrue(app.staticTexts["You answered 1 card."].waitForExistence(timeout: 5))
    }

    func testAddAndEditACard() {
        XCTAssertTrue(app.buttons["More"].waitForExistence(timeout: 15))
        app.buttons["More"].tap()
        app.buttons["New card"].tap()
        let front = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == 'What do you want to remember?'")).firstMatch
        XCTAssertTrue(front.waitForExistence(timeout: 5))
        front.tap()
        front.typeText("Highest mountain?")
        let back = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == 'The answer'")).firstMatch
        back.tap()
        back.typeText("Everest")
        app.buttons["Add"].tap()
        XCTAssertTrue(app.staticTexts["1 card added."].waitForExistence(timeout: 5))
        picture("new card")
        app.buttons["Close"].tap()
        XCTAssertTrue(app.staticTexts["1 new"].waitForExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'My cards'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Highest mountain?"].waitForExistence(timeout: 5))
        app.buttons["Card options"].tap()
        app.buttons["Edit card"].tap()
        let text = app.textViews.firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.tap()
        text.typeText(" in Asia")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Show answer"].waitForExistence(timeout: 5))
        app.buttons["Show answer"].tap()
        picture("edited")
    }
}
