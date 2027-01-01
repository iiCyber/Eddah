import XCTest

/// Trains like the user does, and closes the app in the middle.
final class SessionTests: XCTestCase {
  override func setUp() { continueAfterFailure = false }

  /// The short way to the summary.
  func testAnEarlyEnd() throws {
    let app = start(fresh: true)
    app.wait("start").tap()
    app.wait("skip-all").tap()
    app.wait("feel-right").tap()
    allowNotifications()
    app.wait("rest-clock")
    app.buttons["list"].tap()
    app.wait("end-session")
    app.swipeUp()
    app.buttons["end-session"].tap()
    sleep(1)
    save("14-end-question")
    app.buttons.matching(NSPredicate(format: "label == %@", "أنهِ الجلسة")).allElementsBoundByIndex.last!.tap()
    app.wait("summary-title")
    save("15-summary-one-set")
    app.buttons["done"].tap()
    app.wait("summary").tap()
    app.wait("summary-title")
  }

  func testSessionSurvivesARestart() throws {
    var app = start(fresh: true)
    XCTAssertEqual(app.wait("start").label, "ابدأ بالإحماء")
    XCTAssertEqual(app.text("day"), "فل بودي 2")
    // No folder was chosen, and the app says so.
    app.wait("backup-warning")
    save("01-today")
    app.buttons["day-1"].tap()
    XCTAssertEqual(app.text("day"), "فل بودي 1")
    XCTAssertEqual(app.buttons["start"].label, "سوّه اليوم")
    app.buttons["day-2"].tap()
    XCTAssertEqual(app.text("day"), "كارديو فترات")
    save("02-cardio-day")
    app.buttons["day-3"].tap()

    app.buttons["start"].tap()
    app.wait("player")
    XCTAssertEqual(app.wait("move").label, "جمبنق جاك")
    sleep(4)
    save("03-warmup")
    app.buttons["skip"].tap()
    XCTAssertEqual(app.wait("move").label, "دوران الذراعين")
    app.buttons["pause"].tap()
    XCTAssertEqual(app.buttons["pause"].label, "كمّل")
    app.buttons["edit-warmup"].tap()
    sleep(1)
    save("04-warmup-editor")
    app.navigationBars.buttons["إلغاء"].tap()
    app.wait("skip-all").tap()

    // The first exercise.
    XCTAssertEqual(app.wait("exercise").label, "ديدليفت روماني بالدمبل")
    XCTAssertTrue(app.number("weight").hasPrefix("2.5 "), app.number("weight"))
    app.wait("explanation")
    for _ in 0..<7 { app.buttons["weight-up"].tap() }
    XCTAssertTrue(app.number("weight").hasPrefix("20 "), app.number("weight"))
    save("05-first-set")
    app.buttons["warmup-set"].tap()
    XCTAssertFalse(app.buttons["warmup-set"].waitForExistence(timeout: 2))
    // The warm-up is not a set.
    XCTAssertEqual(app.number("set-1"), "الحين")
    for _ in 0..<7 { app.buttons["weight-up"].tap() }
    app.buttons["amount-up"].tap()
    XCTAssertTrue(app.number("amount").hasPrefix("11 "), app.number("amount"))
    app.buttons["feel-easy"].tap()
    allowNotifications()
    app.wait("rest-clock")
    XCTAssertEqual(app.text("reason"), "المجموعة كانت سهلة، فزدنا درجة.")
    save("06-rest")

    // The app is killed during the rest. One minute later it is at the same place.
    app.terminate()
    app = start(fresh: false, now: "2027-01-05T15:01:10Z")
    XCTAssertEqual(app.wait("start").label, "كمّل التمرين")
    save("07-open-session")
    app.buttons["start"].tap()
    app.wait("rest-clock")
    XCTAssertEqual(app.text("exercise"), "ديدليفت روماني بالدمبل")
    XCTAssertEqual(app.number("set-1"), "20 كجم، 11 عدّة")
    app.buttons["end-rest"].tap()
    XCTAssertTrue(app.wait("weight").exists)
    XCTAssertTrue(app.number("weight").hasPrefix("22.5 "), app.number("weight"))
    XCTAssertFalse(app.staticTexts["explanation"].exists)

    // Hard: one step down. A corrected set changes the proposal.
    app.buttons["feel-hard"].tap()
    app.wait("end-rest").tap()
    XCTAssertTrue(app.wait("weight").exists)
    XCTAssertTrue(app.number("weight").hasPrefix("20 "), app.number("weight"))
    app.wait("set-2").tap()
    app.wait("delete-set")
    sleep(1)
    save("08-edit-set")
    app.buttons["delete-set"].tap()
    XCTAssertTrue(app.wait("weight").exists)
    sleep(1)
    XCTAssertTrue(app.number("weight").hasPrefix("22.5 "), app.number("weight"))
    XCTAssertEqual(app.number("set-2"), "الحين")

    // A note stays with the exercise.
    app.buttons["options"].tap()
    app.wait("note").tap()
    app.typeText("note 3")
    save("09-options")
    app.buttons["close"].tap()
    XCTAssertTrue(app.staticTexts["note 3"].waitForExistence(timeout: 10))
    app.buttons["options"].tap()
    app.wait("postpone").tap()
    sleep(1)
    XCTAssertEqual(app.text("exercise"), "إنكلاين دمبل برس")
    save("10-set")

    app.buttons["options"].tap()
    app.wait("replace-incline-push-up").tap()
    app.wait("اليوم بس").tap()
    sleep(1)
    XCTAssertEqual(app.text("exercise"), "ضغط واليدين مرفوعة")
    XCTAssertFalse(app.buttons["weight"].exists)
    app.buttons["feel-right"].tap()
    app.wait("end-rest").tap()

    app.buttons["list"].tap()
    app.wait("end-session")
    sleep(1)
    save("11-session-list")
    app.swipeUp()
    app.buttons["end-session"].tap()
    sleep(1)
    app.buttons.matching(NSPredicate(format: "label == %@", "أنهِ الجلسة")).allElementsBoundByIndex.last!.tap()
    app.wait("summary-title")
    sleep(1)
    save("12-summary-early")
    XCTAssertTrue(app.staticTexts["ما كمّلته"].exists)
    app.buttons["done"].tap()
    XCTAssertEqual(app.wait("summary").label, "الملخص")
    // The light cardio of this day is still to come.
    XCTAssertEqual(app.buttons["start"].label, "ابدأ الكارديو")
    save("13-today-done")
  }

  func testPoundsSecondsAndTheEndOfARest() throws {
    let app = start(fresh: true, now: "2027-01-03T15:00:00Z")
    app.wait("start").tap()
    app.wait("skip-all").tap()
    XCTAssertEqual(app.wait("exercise").label, "هاك سكوات")
    for i in 1...4 {
      app.wait("feel-right").tap()
      if i == 1 { allowNotifications() }
      if i < 4 { app.wait("end-rest").tap() }
    }
    app.wait("finished")
    save("20-finished")
    XCTAssertEqual(app.buttons["next"].label, "التالي: ضغط صدر بالجهاز")
    app.buttons["next"].tap()

    // A stack asks for its unit once.
    app.wait("unit-lb")
    save("21-unit")
    app.buttons["unit-lb"].tap()
    app.wait("step-10").tap()
    XCTAssertTrue(app.wait("weight").exists)
    for _ in 0..<9 { app.buttons["weight-up"].tap() }
    XCTAssertTrue(app.number("weight").hasPrefix("100 باوند"), app.number("weight"))
    XCTAssertTrue(app.number("weight").contains("45.4"), app.number("weight"))
    save("22-pounds")
    app.buttons["feel-right"].tap()
    app.wait("end-rest").tap()

    for _ in 0..<5 {
      let before = app.text("exercise")
      app.buttons["options"].tap()
      app.wait("skip-exercise").tap()
      expectation(for: NSPredicate(format: "label != %@", before), evaluatedWith: app.staticTexts["exercise"])
      waitForExpectations(timeout: 10)
    }
    XCTAssertEqual(app.text("exercise"), "بلانك")
    XCTAssertFalse(app.buttons["weight"].exists)
    app.buttons["stopwatch"].tap()
    sleep(4)
    save("23-stopwatch")
    app.buttons["stopwatch"].tap()
    let held = Int(app.number("amount").split(separator: " ")[0])!
    XCTAssertTrue((4...59).contains(held), "\(held)")
    app.buttons["feel-right"].tap()

    // Nothing is touched: the rest of 60 seconds ends by itself.
    app.wait("rest-clock")
    XCTAssertTrue(app.buttons["stopwatch"].waitForExistence(timeout: 75), "the rest does not end")
    app.buttons["feel-right"].tap()
    app.wait("finish").tap()
    app.wait("summary-title")
    sleep(1)
    save("24-summary")
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "45.4 كجم", "100 باوند")).firstMatch.exists, app.debugDescription)
  }
}
