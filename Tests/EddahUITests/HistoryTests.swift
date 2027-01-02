import EddahCore
import EddahData
import XCTest

/// A new phone with an old backup, and the screens that read the whole history.
final class HistoryTests: XCTestCase {
  override func setUp() { continueAfterFailure = false }

  /// One year of invented training, as a backup in a folder.
  private func folder() throws -> (url: URL, sessions: Int) {
    func file(_ name: String) throws -> Data { try Data(contentsOf: XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "json"))) }
    let types = try JSONDecoder().decode([String: LoadType].self, from: file("load-types"))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    let store = try Store(path: nil, loadTypes: types, calendar: calendar)
    try store.addPlans(from: file("plans"))
    let end = try Date("2027-01-04T15:00:00Z", strategy: .iso8601)
    var sessions = 0
    for back in stride(from: 363, through: 0, by: -1) {
      let start = end.addingTimeInterval(Double(-back) * 86_400), weekday = calendar.component(.weekday, from: start), month = Double(363 - back) / 30
      if [1, 3, 5].contains(weekday), let day = try store.days(of: "full-body").first(where: { $0.weekday == weekday })?.id {
        try store.start(day: day, at: start)
        var minute = 0.0
        while let open = try store.openSession(), let exercise = open.current {
          minute += 3
          let type = types[exercise.exerciseId] ?? .stack
          let weight: Weight? = type == .bodyweight ? nil : Weight(20 + month.rounded() * 2.5, .kg)
          try store.log(LoggedSet(weight, exercise.unit == .seconds ? 40 : 8 + Int(month * 4) % 4, .right), for: exercise.id!, at: start.addingTimeInterval(minute * 60))
        }
        try store.finish(at: start.addingTimeInterval(minute * 60))
        sessions += 1
      } else if [2, 4].contains(weekday) {
        let run = CardioRun(machine: .treadmill, program: .steady, phases: CardioProgram.steady.phases(on: .treadmill, levels: .suggested), at: start)
        try store.startCardio(run, name: "كارديو ثابت", at: start)
        try store.finishCardio(CardioResult(seconds: 1500 + Int(month) * 60, distanceKm: 3, peak: 6, effort: .talk), at: start.addingTimeInterval(2400))
        sessions += 1
      }
      if back % 7 == 0 { try store.log(BodyLog(loggedAt: start, weightKg: 80 - month * 0.5, measurements: back % 28 == 0 ? ["waist": 90 - month * 0.4] : nil)) }
    }
    let url = FileManager.default.temporaryDirectory.appending(path: "backup-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    try store.backup(at: end).encoded().write(to: url.appending(path: "Eddah-20270104-160000-1a2b3c4d.json"))
    return (url, sessions)
  }

  func testARestoreAndItsYear() throws {
    let (folder, sessions) = try folder()
    XCTAssertGreaterThan(sessions, 250)
    var app = start(fresh: true, ["EDDAH_FOLDER": folder.path, "EDDAH_WELCOME": "1"])
    app.wait("welcome")
    sleep(1)
    save("60-welcome")
    app.buttons["choose-folder"].tap()
    // It is the first thing that the app offers, and it says what is inside.
    sleep(2)
    save("61-copies")
    app.buttons.matching(identifier: "copy").allElementsBoundByIndex.last!.tap()
    app.wait("copy-title")
    save("62-copy")
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "\(sessions)")).firstMatch.exists)
    app.wait("restore-now").tap()
    app.wait("restored")
    app.buttons["restore-done"].tap()
    app.wait("start")
    XCTAssertFalse(app.descendants(matching: .any)["backup-warning"].exists)

    // A second start, with all of it.
    app.terminate()
    app = start(fresh: false, ["EDDAH_FOLDER": folder.path, "EDDAH_WELCOME": "1"])
    let began = Date()
    app.wait("tab-chart.bar.fill").tap()
    app.wait("chart")
    let opening = Date().timeIntervalSince(began)
    print("YEAR progress opened in \(opening) s")
    XCTAssertLessThan(opening, 10)
    sleep(1)
    save("63-progress")
    app.descendants(matching: .any)["chart"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    sleep(1)
    save("64-progress-point")
    app.buttons["span-all"].tap()
    app.wait("chart")
    save("65-progress-all")
    app.swipeUp()
    sleep(1)
    save("66-progress-month")
    app.wait("month-before").tap()
    XCTAssertTrue(app.text("month").contains("2026"), app.text("month"))
    app.swipeUp()
    app.wait("cycle-summary").tap()
    sleep(1)
    save("67-cycle")
    app.buttons["close"].tap()
    app.wait("year-summary").tap()
    app.wait("year-before").tap()
    XCTAssertTrue(app.text("year").contains("2026"))
    sleep(1)
    save("68-year")
    app.buttons["close"].tap()

    app.wait("body").tap()
    app.wait("save-weight")
    sleep(1)
    save("69-body")
    app.buttons["save-weight"].tap()
    app.swipeUp()
    app.wait("measures").tap()
    let waist = app.wait("measure-waist")
    waist.tap()
    waist.typeText("84.5")
    save("70-measures")
    app.buttons["save-measures"].tap()
    app.wait("measures")
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '84.5'")).firstMatch.exists)
  }

  // MARK: The real window of Files

  private func files(_ app: XCUIApplication, _ labels: [String], _ shot: String) {
    let button = app.buttons.matching(NSPredicate(format: "label IN %@", labels)).firstMatch
    if !button.waitForExistence(timeout: 30) { print("FILES", app.debugDescription) }
    save(shot)
    XCTAssertTrue(button.exists, "no \(labels)")
    XCTAssertTrue(button.isEnabled, "\(labels) is off")
    button.tap()
  }
  /// To the top of the phone's own files, wherever the window starts.
  private func toThisPhone(_ app: XCUIApplication) {
    let browse = app.tabBars.buttons.matching(NSPredicate(format: "label IN %@", ["Browse", "استعراض", "تصفح"])).firstMatch
    if browse.waitForExistence(timeout: 10) { browse.tap() }
    let phone = app.cells.matching(NSPredicate(format: "label CONTAINS 'On My iPhone' OR label CONTAINS 'iPhone'")).firstMatch
    if phone.waitForExistence(timeout: 5) { phone.tap() }
  }

  /// A phone on which iOS gives no folder: save a file by hand, and bring it back on a new phone.
  func testSavingByHand() throws {
    var app = start(fresh: true, ["EDDAH_BY_HAND": "1"])
    trainOnce(app)
    app.wait("backup-warning")
    XCTAssertFalse(app.buttons["choose-folder"].exists)
    save("90-by-hand")
    app.buttons["save-copy"].tap()
    sleep(3)
    toThisPhone(app)
    files(app, ["Save", "Move", "حفظ", "نقل"], "91-save-file")
    let warning = app.descendants(matching: .any)["backup-warning"]
    XCTAssertTrue(warning.waitForNonExistence(timeout: 20))
    save("92-saved")
    app.terminate()

    app = start(fresh: true, ["EDDAH_BY_HAND": "1", "EDDAH_WELCOME": "1"])
    app.wait("welcome")
    save("93-welcome-by-hand")
    app.wait("welcome-restore").tap()
    app.wait("choose-file").tap()
    sleep(3)
    toThisPhone(app)
    save("94-open-file")
    let file = app.cells.matching(NSPredicate(format: "label CONTAINS 'Eddah-2027'")).firstMatch
    if !file.waitForExistence(timeout: 20) { print("FILES", app.debugDescription) }
    // The list still slides in, and a tap on it is lost.
    sleep(3)
    print("FILE", file.frame, app.cells.allElementsBoundByIndex.map(\.label))
    file.tap()
    let title = app.descendants(matching: .any)["copy-title"]
    if !title.waitForExistence(timeout: 15) { save("95-not-opened"); print("FILES", app.debugDescription) }
    app.wait("copy-title")
    app.wait("restore-now").tap()
    app.wait("restored")
    app.buttons["restore-done"].tap()
    app.wait("summary")
    XCTAssertFalse(app.descendants(matching: .any)["backup-warning"].exists)
  }

  /// The folder, as it works with a certificate that fits.
  func testARealFolder() throws {
    let app = start(fresh: true)
    trainOnce(app)
    app.wait("backup-warning")
    app.buttons["choose-folder"].tap()
    sleep(3)
    toThisPhone(app)
    files(app, ["Open", "فتح"], "96-open-folder")
    XCTAssertTrue(app.descendants(matching: .any)["backup-warning"].waitForNonExistence(timeout: 20))
    save("97-folder-works")
  }

  func testSettings() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "empty-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var app = start(fresh: true, ["EDDAH_FOLDER": folder.path])
    trainOnce(app)
    app.wait("settings").tap()
    XCTAssertTrue(app.wait("backup-status").label.contains("النسخ مو مفعّل"))
    save("71-settings")
    // The warning behind the settings has the same button.
    app.buttons.matching(identifier: "choose-folder").allElementsBoundByIndex.last!.tap()
    XCTAssertTrue(app.buttons["backup-now"].waitForExistence(timeout: 15))
    XCTAssertTrue(app.wait("backup-status").label.contains("منسوخ"), app.wait("backup-status").label)
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("Eddah-") }.count, 1)
    save("72-settings-saved")
    app.swipeUp()
    app.wait("export-csv").tap()
    sleep(3)
    save("73-share")
    app.terminate()

    // The folder is gone, and nobody can miss it.
    try FileManager.default.removeItem(at: folder)
    app = start(fresh: false, ["EDDAH_FOLDER": folder.path])
    app.wait("backup-warning")
    sleep(1)
    save("74-folder-gone")
  }

  /// The largest text that is not for accessibility, and one that is.
  func testLargeText() throws {
    for (size, name) in [("UICTContentSizeCategoryXXXL", "xxxl"), ("UICTContentSizeCategoryAccessibilityL", "ax")] {
      let app = start(fresh: true, [:], ["-UIPreferredContentSizeCategoryName", size])
      app.wait("start")
      sleep(1)
      save("80-today-\(name)")
      app.buttons["start"].tap()
      app.wait("skip-all").tap()
      let right = app.wait("feel-right")
      sleep(3)
      save("81-set-\(name)")
      if !right.isHittable { app.swipeUp() }
      XCTAssertTrue(right.isHittable)
      right.tap()
      allowNotifications()
      app.wait("rest-clock")
      save("82-rest-\(name)")
      app.terminate()
    }
  }

  /// A session that was left open yesterday.
  func testAForgottenSession() throws {
    var app = start(fresh: true)
    app.wait("start").tap()
    app.wait("skip-all").tap()
    app.wait("feel-right").tap()
    allowNotifications()
    app.wait("rest-clock")
    app.terminate()
    app = start(fresh: false, now: "2027-01-06T15:00:00Z")
    let end = app.buttons["أنهها بوقت آخر مجموعة"]
    XCTAssertTrue(end.waitForExistence(timeout: 15))
    save("85-forgotten")
    end.tap()
    app.wait("summary-title")
    save("85-forgotten-summary")
    app.buttons["done"].tap()
    app.wait("start")
    XCTAssertTrue(app.buttons["day-2"].exists)
  }

  /// Another warm-up stays, and so do the weights of a machine.
  func testWarmupAndWeightSettings() throws {
    var app = start(fresh: true)
    app.wait("start").tap()
    app.wait("edit-warmup").tap()
    XCTAssertTrue(app.staticTexts["45 ثانية"].firstMatch.waitForExistence(timeout: 10))
    app.steppers.firstMatch.buttons.element(boundBy: 1).tap()
    XCTAssertTrue(app.staticTexts["50 ثانية"].firstMatch.waitForExistence(timeout: 5))
    save("86-warmup-edit")
    app.navigationBars.buttons["احفظ"].tap()
    app.wait("move")
    app.terminate()
    app = start(fresh: false)
    app.wait("start").tap()
    app.wait("edit-warmup").tap()
    XCTAssertTrue(app.staticTexts["50 ثانية"].firstMatch.waitForExistence(timeout: 10))
    app.navigationBars.buttons["إلغاء"].tap()
    app.wait("skip-all").tap()
    app.wait("feel-right")
    app.buttons["options"].tap()
    app.wait("load").tap()
    app.wait("save-load")
    sleep(1)
    save("87-weight-settings")
  }
}
