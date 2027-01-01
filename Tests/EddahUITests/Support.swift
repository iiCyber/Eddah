import XCTest

extension XCTestCase {
  /// Starts the app with its own history, on Tuesday, 5 January 2027 unless `now` says something else.
  func start(fresh: Bool, now: String = "2027-01-05T15:00:00Z", _ more: [String: String] = [:], _ arguments: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment = ["EDDAH_TEST": name.filter(\.isLetter), "EDDAH_NOW": now]
    if fresh { app.launchEnvironment["EDDAH_FRESH"] = "1" }
    app.launchEnvironment.merge(more) { $1 }
    app.launchArguments = arguments
    app.launch()
    return app
  }

  /// SHOTS is a folder on the Mac.
  @discardableResult
  func save(_ name: String) -> XCUIScreenshot {
    let shot = XCUIScreen.main.screenshot()
    if let folder = ProcessInfo.processInfo.environment["SHOTS"] {
      do { try shot.pngRepresentation.write(to: URL(filePath: folder).appending(path: name + ".png")) }
      catch { XCTFail("\(error)") }
    }
    return shot
  }

  /// The question of iOS about notifications.
  func allowNotifications() {
    let button = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "السماح", "سماح"])).firstMatch
    if button.waitForExistence(timeout: 8) { button.tap() }
  }
}

extension XCUIApplication {
  func text(_ id: String) -> String { staticTexts[id].firstMatch.label }
  /// Without the invisible marks that keep the order of numbers in Arabic.
  func number(_ id: String) -> String {
    let value = descendants(matching: .any)[id].firstMatch.value as? String ?? "-"
    return value.filter { !("\u{2066}"..."\u{2069}").contains($0) }
  }
  @discardableResult
  func wait(_ id: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
    let element = descendants(matching: .any)[id].firstMatch
    guard !element.waitForExistence(timeout: 30) else { return element }
    let shot = XCUIScreen.main.screenshot()
    if let folder = ProcessInfo.processInfo.environment["SHOTS"] { try? shot.pngRepresentation.write(to: URL(filePath: folder).appending(path: "00-failed-\(id).png")) }
    XCTFail("no \(id)", file: file, line: line)
    return element
  }
}

extension XCTestCase {
  /// One set, and the end.
  func trainOnce(_ app: XCUIApplication) {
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
    app.buttons.matching(NSPredicate(format: "label == %@", "أنهِ الجلسة")).allElementsBoundByIndex.last!.tap()
    app.wait("summary-title")
    app.buttons["done"].tap()
  }
}
