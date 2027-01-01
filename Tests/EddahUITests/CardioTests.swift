import XCTest

/// Runs on the machines. Time passes by starting the app again later.
final class CardioTests: XCTestCase {
  override func setUp() { continueAfterFailure = false }

  private func chooseStart(_ app: XCUIApplication, program: String) {
    app.wait("program-\(program)").tap()
    app.buttons["start-cardio"].tap()
  }

  /// Monday: the levels once, the phases, a restart in the middle, the end, and the result.
  func testIntervalsWithARestart() throws {
    var app = start(fresh: true, now: "2027-01-04T15:00:00Z")
    XCTAssertEqual(app.text("day"), "كارديو فترات")
    XCTAssertEqual(app.wait("start").label, "ابدأ الكارديو")
    app.buttons["start"].tap()
    app.wait("program-intervals")
    XCTAssertTrue(app.buttons["program-intervals"].isSelected)
    save("40-cardio-setup")
    app.buttons["start-cardio"].tap()
    app.wait("strong-speed-up").tap()
    XCTAssertEqual(app.text("strong-speed"), "8.5")
    save("41-levels")
    app.swipeUp()
    app.buttons["save-levels"].tap()
    app.wait("cardio-clock")
    allowNotifications()
    XCTAssertEqual(app.wait("cardio-phase").label, "مستوى خفيف")
    XCTAssertEqual(app.text("cardio-level"), "5")
    save("42-intervals")

    // The next phase by hand, and a pause.
    app.buttons["skip"].tap()
    XCTAssertTrue(app.staticTexts["مستوى قوي"].waitForExistence(timeout: 5))
    XCTAssertEqual(app.text("cardio-level"), "8.5")
    app.buttons["pause"].tap()
    XCTAssertTrue(app.buttons["كمّل"].waitForExistence(timeout: 5))
    let paused = app.text("cardio-clock")
    sleep(3)
    XCTAssertEqual(app.text("cardio-clock"), paused)
    app.buttons["pause"].tap()
    XCTAssertTrue(app.buttons["وقّف مؤقتًا"].waitForExistence(timeout: 5))

    // Closed for six and a half minutes: two rounds further.
    app.terminate()
    app = start(fresh: false, now: "2027-01-04T15:06:30Z")
    XCTAssertEqual(app.wait("start").label, "كمّل الكارديو")
    app.buttons["start"].tap()
    app.wait("cardio-clock")
    save("43-after-a-restart")

    // The program ended while the app was closed.
    app.terminate()
    app = start(fresh: false, now: "2027-01-04T15:50:00Z")
    app.wait("start").tap()
    app.wait("result-title")
    XCTAssertFalse(app.buttons["continue-cardio"].exists)
    let minutes = Int(app.number("minutes").prefix { $0.isNumber }) ?? 0
    // 34, without the five that were skipped.
    XCTAssertTrue((29...31).contains(minutes), "\(minutes)")
    for _ in 0..<3 { app.buttons["distance-up"].tap() }
    XCTAssertTrue(app.number("distance").hasPrefix("0.3 "), app.number("distance"))
    save("44-result")
    app.swipeUp()
    app.wait("effort-broken").tap()
    app.buttons["save-cardio"].tap()
    app.wait("cardio-summary-title")
    save("45-cardio-summary")
    app.buttons["done"].tap()
    app.wait("summary")
    save("46-cardio-done")
  }

  /// The climb on the elliptical changes its phase by itself. The machine is remembered.
  func testClimbAndFree() throws {
    let app = start(fresh: true, now: "2027-01-06T15:00:00Z")
    app.wait("start").tap()
    app.wait("machine-elliptical").tap()
    app.buttons["program-climb"].tap()
    app.buttons["start-cardio"].tap()
    app.wait("light-grade")
    XCTAssertFalse(app.buttons["light-speed-up"].exists)
    app.swipeUp()
    // The first voice after an installation takes long to load. The screen must not wait for it.
    let tapped = Date()
    app.buttons["save-levels"].tap()
    app.wait("cardio-clock")
    XCTAssertLessThan(Date().timeIntervalSince(tapped), 20)
    allowNotifications()
    XCTAssertEqual(app.text("cardio-level"), "4")
    app.buttons["skip"].tap()
    app.buttons["skip"].tap()
    XCTAssertEqual(app.wait("cardio-level").label, "8")
    save("47-climb")
    // Three minutes, with the real clock.
    let next = app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND label == %@", "cardio-level", "10")).firstMatch
    XCTAssertTrue(next.waitForExistence(timeout: 200))
    app.buttons["end-cardio"].tap()
    sleep(1)
    app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "أنهِ الجلسة", "end-cardio")).firstMatch.tap()
    app.wait("result-title")
    XCTAssertTrue(app.number("peak").hasPrefix("10 "), app.number("peak"))
    app.swipeUp()
    app.buttons["continue-cardio"].tap()
    app.wait("cardio-clock")
    app.buttons["end-cardio"].tap()
    sleep(1)
    app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "أنهِ الجلسة", "end-cardio")).firstMatch.tap()
    app.wait("result-title")
    app.swipeUp()
    app.buttons["delete-cardio"].tap()
    sleep(1)
    app.buttons["احذفها"].firstMatch.tap()

    // Nothing was kept, except the machine.
    XCTAssertEqual(app.wait("start").label, "ابدأ الكارديو")
    app.buttons["start"].tap()
    app.wait("machine-elliptical")
    XCTAssertTrue(app.buttons["machine-elliptical"].isSelected)
    app.swipeUp()
    chooseStart(app, program: "free")
    app.wait("cardio-clock")
    XCTAssertFalse(app.buttons["skip"].exists)
    save("48-free")
  }
}
