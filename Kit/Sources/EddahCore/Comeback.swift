import Foundation

/// Training again after a break. docs/SPEC.md section 5.4.
public struct Comeback: Hashable, Codable, Sendable {
  public enum Kind: String, Codable, Sendable { case short, long }

  public struct Relief: Hashable, Sendable {
    public var fraction: Double
    public var fewerSets: Int
    public var calibrates: Bool
    public init(fraction: Double, fewerSets: Int, calibrates: Bool) {
      self.fraction = fraction
      self.fewerSets = fewerSets
      self.calibrates = calibrates
    }
  }

  public var kind: Kind
  /// The first day back.
  public var start: Date

  public init(kind: Kind, start: Date) {
    self.kind = kind
    self.start = start
  }

  /// What to offer today, or nil. Days of the calendar count, not hours.
  public static func needed(lastSession: Date?, today: Date, afterRamadan: Bool = false, calendar: Calendar) -> Comeback? {
    guard let lastSession else { return nil }
    let days = Self.days(from: lastSession, to: today, calendar)
    if afterRamadan || days > 28 { return Comeback(kind: .long, start: today) }
    return days >= 10 ? Comeback(kind: .short, start: today) : nil
  }

  /// What applies to an exercise today. `lastDone` is its last session before today.
  public func relief(today: Date, lastDone: Date?, calendar: Calendar) -> Relief? {
    switch kind {
    case .short:
      // Once per exercise.
      if let lastDone, Self.days(from: start, to: lastDone, calendar) >= 0 { return nil }
      return Relief(fraction: 0.10, fewerSets: 0, calibrates: false)
    case .long:
      switch Self.days(from: start, to: today, calendar) {
      case ..<7: return Relief(fraction: 0.20, fewerSets: 1, calibrates: true)
      case ..<14: return Relief(fraction: 0.10, fewerSets: 0, calibrates: true)
      default: return nil
      }
    }
  }

  static func days(from a: Date, to b: Date, _ calendar: Calendar) -> Int {
    calendar.dateComponents([.day], from: calendar.startOfDay(for: a), to: calendar.startOfDay(for: b)).day ?? 0
  }
}
