import XCTest

/// The 3D screen: looks at its pixels.
final class MovementTests: XCTestCase {
  func testMovementAndLicences() throws {
    continueAfterFailure = false
    let app = start(fresh: true)
    let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "إنكلاين دمبل برس")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 60))
    app.swipeUp()
    row.tap()
    let player = app.descendants(matching: .any)["player"]
    XCTAssertTrue(player.waitForExistence(timeout: 60), "no player: \(app.debugDescription)")
    wait(for: [expectation(for: NSPredicate(format: "value == nil OR value == ''"), evaluatedWith: player)], timeout: 60)
    sleep(2)

    let first = Picture(save("30-correct"), in: player.frame)
    XCTAssertGreaterThan(first.share(near: [0xBD, 0xEB, 0xD3], 3), 0.4, "the background is not mint: \(first.corner)")
    XCTAssertLessThan(first.share(near: [0xBD, 0xEB, 0xD3], 3), 0.95, "nothing is drawn")
    XCTAssertGreaterThan(first.reddish, 0.002, "no muscle is coloured")
    usleep(700_000)
    XCTAssertGreaterThan(first.difference(Picture(XCUIScreen.main.screenshot(), in: player.frame)), 0.01, "it does not move")

    let speed = app.buttons["speed"]
    XCTAssertEqual(speed.label, "سرعة عادية")
    speed.tap()
    XCTAssertEqual(speed.label, "سرعة بطيئة")
    let slow = Picture(XCUIScreen.main.screenshot(), in: player.frame)
    sleep(1)
    XCTAssertGreaterThan(slow.difference(Picture(save("31-slow"), in: player.frame)), 0.005, "slow motion stands still")

    app.buttons["play"].tap()
    sleep(1)
    let paused = Picture(XCUIScreen.main.screenshot(), in: player.frame)
    sleep(1)
    XCTAssertLessThan(paused.difference(Picture(XCUIScreen.main.screenshot(), in: player.frame)), 0.001, "pause does not stop it")

    // Paused, so only the finger can change the picture.
    player.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
      .press(forDuration: 0.05, thenDragTo: player.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)))
    sleep(1)
    XCTAssertGreaterThan(paused.difference(Picture(save("32-turned"), in: player.frame)), 0.03, "the finger does not turn it")
    app.buttons["play"].tap()

    app.buttons["wrong"].tap()
    sleep(2)
    let wrong = Picture(save("33-mistake"), in: player.frame)
    XCTAssertTrue(app.staticTexts["الكوع مفتوح للخارج"].exists)
    XCTAssertGreaterThan(wrong.share(near: [0xF9, 0xDA, 0xD2], 3), 0.2, "the background is not pink: \(wrong.corner)")
    // The body once was missing after this. Look at it for a while.
    app.buttons["mistake-2"].tap()
    var bodies: [Double] = []
    for i in 1...6 {
      sleep(1)
      bodies.append(Picture(save("33-second-mistake-\(i)"), in: player.frame).greyish)
    }
    print("BODY", wrong.greyish, bodies)
    XCTAssertGreaterThan(bodies.min()!, 0.07, "the body is not drawn: \(bodies)")
    app.buttons["right"].tap()
    sleep(2)
    let back = Picture(save("34-correct-again"), in: player.frame)
    XCTAssertGreaterThan(back.share(near: [0xBD, 0xEB, 0xD3], 3), 0.4)

    app.buttons["close"].tap()
    app.swipeDown()
    app.buttons["settings"].tap()
    app.wait("backup-status")
    app.swipeUp()
    app.wait("about").tap()
    let id = app.staticTexts["bundle-id"]
    XCTAssertTrue(id.waitForExistence(timeout: 10))
    // iOS reads the title and the value as one label.
    XCTAssertTrue(id.label.hasSuffix("com.iicyber.eddah"), id.label)
    sleep(1)
    _ = save("35-about")
    for name in ["talktofit", "gym3d", "Baloo", "Plex", "GRDB"] {
      app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch.tap()
      let license = app.staticTexts["license"]
      XCTAssertTrue(license.waitForExistence(timeout: 10), name)
      XCTAssertTrue(license.label.contains("Copyright"), name)
      app.navigationBars.buttons.firstMatch.tap()
    }
    XCTAssertEqual(app.state, .runningForeground)
  }
}

/// The player's part of a screenshot, as sRGB bytes at one pixel per point.
struct Picture {
  let pixels: [UInt8]
  var corner: [Int] { pixels.prefix(3).map(Int.init) }

  init(_ shot: XCUIScreenshot, in frame: CGRect) {
    let width = Int(frame.width), height = Int(frame.height)
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let image = shot.image
    bytes.withUnsafeMutableBytes { raw in
      let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
      context.draw(image.cgImage!, in: CGRect(x: -frame.minX, y: frame.maxY - image.size.height,
                                              width: image.size.width, height: image.size.height))
    }
    pixels = bytes
  }

  private func count(_ test: (Int, Int, Int) -> Bool) -> Double {
    var hits = 0
    for i in stride(from: 0, to: pixels.count, by: 4)
      where test(Int(pixels[i]), Int(pixels[i+1]), Int(pixels[i+2])) { hits += 1 }
    return Double(hits) / Double(pixels.count / 4)
  }
  func share(near c: [Int], _ limit: Int) -> Double {
    count { abs($0 - c[0]) <= limit && abs($1 - c[1]) <= limit && abs($2 - c[2]) <= limit }
  }
  /// The skin, and some metal.
  var greyish: Double { count { r, g, b in max(r, g, b) - min(r, g, b) < 26 && b >= r && max(r, g, b) > 110 && max(r, g, b) < 235 } }
  var reddish: Double { count { r, g, b in r > g + 50 && r > b + 50 } }
  func difference(_ other: Picture) -> Double {
    var changed = 0
    for i in stride(from: 0, to: pixels.count, by: 4)
      where (0..<3).contains(where: { abs(Int(pixels[i+$0]) - Int(other.pixels[i+$0])) > 12 }) { changed += 1 }
    return Double(changed) / Double(pixels.count / 4)
  }
}
