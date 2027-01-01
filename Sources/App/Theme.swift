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
