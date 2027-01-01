import Foundation

/// Finds names the way people type them: without hamza, ta marbuta, vowels or capital letters.
public enum Search {
  public static func key(_ text: String) -> String {
    var result = ""
    for scalar in text.decomposedStringWithCompatibilityMapping.lowercased().unicodeScalars {
      switch scalar {
      // Vowels, and the hamza that decomposition takes off its letter.
      case "\u{0300}"..."\u{036F}", "\u{064B}"..."\u{065F}", "\u{0670}", "\u{0640}", "\u{0621}": continue
      case "\u{0671}": result += "ا"
      case "\u{0629}": result += "ه"
      case "\u{0649}": result += "ي"
      default: result += CharacterSet.alphanumerics.contains(scalar) ? String(scalar) : " "
      }
    }
    return result.split(separator: " ").joined(separator: " ")
  }

  /// Every word of `query` is in `key`, in any order. Both come from `key(_:)`.
  public static func matches(_ key: String, _ query: String) -> Bool {
    query.split(separator: " ").allSatisfy { key.contains($0) }
  }
}
