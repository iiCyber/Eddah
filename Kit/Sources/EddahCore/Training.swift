import Foundation

public enum Feel: String, Codable, Sendable, CaseIterable { case easy, right, hard }

public enum AmountUnit: String, Codable, Sendable { case reps, seconds }

/// What the plan asks for.
public struct SetTarget: Hashable, Codable, Sendable {
  public var sets, min, max: Int
  public var unit: AmountUnit
  public init(sets: Int, min: Int, max: Int, unit: AmountUnit = .reps) {
    self.sets = sets
    self.min = min
    self.max = max
    self.unit = unit
  }
}

/// A set that was done. `weight` is nil without added weight.
public struct LoggedSet: Hashable, Sendable {
  public var weight: Weight?
  public var amount: Int
  public var feel: Feel?
  public var isWarmup: Bool
  public init(_ weight: Weight?, _ amount: Int, _ feel: Feel? = .right, isWarmup: Bool = false) {
    self.weight = weight
    self.amount = amount
    self.feel = feel
    self.isWarmup = isWarmup
  }
}

public enum SessionMode: String, Codable, Sendable {
  case normal
  /// Half of the sets, docs/SPEC.md section 3.
  case light
  /// A lighter session after a break, section 5.4.
  case comeback
}

/// One exercise in an earlier session. `plannedSets` is what the plan asked for on that day.
public struct PastSession: Hashable, Sendable {
  public var date: Date
  public var mode: SessionMode
  public var plannedSets: Int
  public var sets: [LoggedSet]
  public init(date: Date, mode: SessionMode = .normal, plannedSets: Int, sets: [LoggedSet]) {
    self.date = date
    self.mode = mode
    self.plannedSets = plannedSets
    self.sets = sets
  }
  public var working: [LoggedSet] { sets.filter { !$0.isWarmup } }
}
