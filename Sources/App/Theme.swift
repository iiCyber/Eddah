import SwiftUI

/// Colours from docs/SPEC.md section 12.
extension Color {
  init(hex: UInt32) {
    self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
  }

  static let page = Color(hex: 0xF4F8F4)
  static let stage = Color(hex: 0xBDEBD3)
  static let action = Color(hex: 0x0B7350)
  static let deepGreen = Color(hex: 0x0B5A40)
  static let ink = Color(hex: 0x15302A)
  static let inkSecondary = Color(hex: 0x46605A)
  /// Second buttons.
  static let soft = Color(hex: 0xD6F0E1)
  /// What is still to come.
  static let upcoming = Color(hex: 0xA5CDB9)
  static let rail = Color(hex: 0xCBD8D0)
  static let line = Color(hex: 0xDDE7E0)
  static let onStage = Color(hex: 0x1F5443)
  static let tile = Color(hex: 0xE1F3E8)
  static let track = Color(hex: 0xDDEAE2)
  /// Only for target muscles.
  static let muscle = Color(hex: 0xEE6A54)
  static let muscleHelper = Color(hex: 0xF6BDB1)
  static let wrongStage = Color(hex: 0xF9DAD2)
  static let wrongInk = Color(hex: 0xA93421)
}

extension Font {
  static func heading(_ size: CGFloat, heavy: Bool = false) -> Font {
    .custom(heavy ? "BalooBhaijaan2-ExtraBold" : "BalooBhaijaan2-Bold", size: size)
  }
  static func text(_ size: CGFloat) -> Font { .custom("IBMPlexSansArabic-Regular", size: size) }
  static func textMedium(_ size: CGFloat) -> Font { .custom("IBMPlexSansArabic-Medium", size: size) }
  static func textBold(_ size: CGFloat) -> Font { .custom("IBMPlexSansArabic-SemiBold", size: size) }
}

func number(_ value: Double, digits: Int = 2) -> String {
  value.formatted(.number.precision(.fractionLength(0...digits)).grouping(.never).locale(Locale(identifier: "en_US")))
}
/// Keeps 4 × 8-12 in this order inside Arabic.
func ltr(_ text: String) -> String { "\u{2066}\(text)\u{2069}" }
func clock(_ seconds: Int) -> String { ltr("\(seconds / 60):" + (seconds % 60 < 10 ? "0" : "") + "\(seconds % 60)") }

/// Arabic counts: one, two, 3 to 10, and the rest.
func count(_ n: Int, _ one: String, _ two: String, _ few: String, _ many: String) -> String {
  switch n {
  case 1: one
  case 2: two
  case 3...10: "\(n) \(few)"
  default: "\(n) \(many)"
  }
}
