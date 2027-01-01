import Foundation

/// docs/SPEC.md section 8. The calendar only proposes: the month starts when the moon is seen, so the user turns it on and off.
public struct Ramadan: Hashable, Codable, Sendable {
  public enum Choice: String, Codable, Sendable, CaseIterable {
    /// The plan for training at home.
    case home
    case pause
  }
  public var choice: Choice
  public var start: Date
  public var end: Date?
  /// What to go back to.
  public var plan: String?

  public init(choice: Choice, start: Date, end: Date? = nil, plan: String? = nil) {
    self.choice = choice
    self.start = start
    self.end = end
    self.plan = plan
  }

  /// The year to propose it for: from a week before Ramadan until its end. nil at any other time.
  public static func proposedYear(at now: Date, timeZone: TimeZone) -> Int? {
    var calendar = Calendar(identifier: .islamicUmmAlQura)
    calendar.timeZone = timeZone
    let soon = calendar.date(byAdding: .day, value: 7, to: now)!
    for date in [now, soon] where calendar.component(.month, from: date) == 9 { return calendar.component(.year, from: date) }
    return nil
  }

  public func contains(_ date: Date, now: Date) -> Bool { date >= start && date <= (end ?? now) }
}
