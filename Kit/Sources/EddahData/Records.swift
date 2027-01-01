import EddahCore
import Foundation
import GRDB

public protocol StoredRow: Codable, FetchableRecord, MutablePersistableRecord, Hashable, Sendable {}
extension StoredRow {
  public static var databaseColumnDecodingStrategy: DatabaseColumnDecodingStrategy { .convertFromSnakeCase }
  public static var databaseColumnEncodingStrategy: DatabaseColumnEncodingStrategy { .convertToSnakeCase }
}

public struct Plan: StoredRow, Identifiable {
  public static let databaseTableName = "plan"
  public var id, name, status: String
  public var weeks, position: Int
}

public struct PlanDay: StoredRow, Identifiable {
  public static let databaseTableName = "plan_day"
  public enum Kind: String, Codable, Sendable { case resistance, cardio, rest }
  public var id: Int64?
  public var planId: String
  /// 1 is Sunday, like `Calendar`.
  public var weekday: Int
  public var type: Kind
  public var name, cardioProgram: String?
  /// For a cardio day, or for the light cardio after the weights.
  public var cardioMinutes: Int?
  public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct PlanItem: StoredRow, Identifiable {
  public static let databaseTableName = "plan_item"
  public var id: Int64?
  public var planDayId: Int64
  public var position: Int
  public var exerciseId: String
  public var originalExerciseId, name: String?
  public var sets, min, max: Int
  public var unit: AmountUnit
  public var restSeconds: Int
  public var target: SetTarget { SetTarget(sets: sets, min: min, max: max, unit: unit) }
  public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }

  public init(id: Int64? = nil, planDayId: Int64, position: Int, exerciseId: String, originalExerciseId: String? = nil,
              name: String? = nil, target: SetTarget, restSeconds: Int) {
    self.id = id
    self.planDayId = planDayId
    self.position = position
    self.exerciseId = exerciseId
    self.originalExerciseId = originalExerciseId
    self.name = name
    (sets, min, max, unit) = (target.sets, target.min, target.max, target.unit)
    self.restSeconds = restSeconds
  }
}

public struct Session: StoredRow, Identifiable {
  public static let databaseTableName = "session"
  public enum Kind: String, Codable, Sendable { case resistance, cardio }
  public var id: Int64?
  public var kind: Kind
  public var startedAt: Date
  public var endedAt: Date?
  public var planId, planName, dayName: String?
  public var weekday: Int?
  public var restStartedAt: Date?
  public var restSeconds: Int?
  /// From the stored start, so it is right even after the app was closed.
  public var restEnds: Date? { restStartedAt.flatMap { start in restSeconds.map { start.addingTimeInterval(Double($0)) } } }
  public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct SessionExercise: StoredRow, Identifiable {
  public static let databaseTableName = "session_exercise"
  public var id: Int64?
  public var sessionId: Int64
  public var position: Int
  public var exerciseId: String
  public var originalExerciseId, name: String?
  public var mode: SessionMode
  public var sets, min, max: Int
  public var unit: AmountUnit
  public var restSeconds: Int
  public var skipped: Bool
  public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct SetLog: StoredRow, Identifiable {
  public static let databaseTableName = "set_log"
  public var id: Int64?
  public var sessionId: Int64
  public var exerciseId: String
  public var position: Int
  public private(set) var weight: Double?
  public private(set) var weightUnit: WeightUnit?
  public private(set) var weightKg: Double?
  public var amount: Int
  public var amountUnit: AmountUnit
  public var feel: Feel?
  public var isWarmup: Bool
  public var loggedAt: Date
  public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }

  public var load: Weight? {
    get { weight.flatMap { value in weightUnit.map { Weight(value, $0) } } }
    set { (weight, weightUnit, weightKg) = (newValue?.value, newValue?.unit, newValue?.kilograms) }
  }
  public var logged: LoggedSet { LoggedSet(load, amount, feel, isWarmup: isWarmup) }

  init(sessionId: Int64, exerciseId: String, position: Int, set: LoggedSet, unit: AmountUnit, at date: Date) {
    self.sessionId = sessionId
    self.exerciseId = exerciseId
    self.position = position
    amount = set.amount
    amountUnit = unit
    feel = set.feel
    isWarmup = set.isWarmup
    loggedAt = date
    load = set.weight
  }
}

/// What the user enters at the end.
public struct CardioResult: Hashable, Sendable {
  public var seconds: Int
  public var distanceKm, peak: Double?
  public var effort: CardioLog.Effort?
  public init(seconds: Int, distanceKm: Double? = nil, peak: Double? = nil, effort: CardioLog.Effort? = nil) {
    self.seconds = seconds
    self.distanceKm = distanceKm
    self.peak = peak
    self.effort = effort
  }
}

public struct CardioLog: StoredRow, Identifiable {
  public static let databaseTableName = "cardio_log"
  /// Can talk, broken words, cannot talk.
  public enum Effort: String, Codable, Sendable { case talk, broken, none }
  public var id: Int64?
  public var sessionId: Int64
  public var exerciseId: String
  public var program: String?
  public var seconds: Int
  public var distanceKm, peak: Double?
  public var effort: Effort?
  public var loggedAt: Date
  public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }

  public init(sessionId: Int64, exerciseId: String, program: String? = nil, seconds: Int, distanceKm: Double? = nil,
              peak: Double? = nil, effort: Effort? = nil, loggedAt: Date) {
    self.sessionId = sessionId
    self.exerciseId = exerciseId
    self.program = program
    self.seconds = seconds
    self.distanceKm = distanceKm
    self.peak = peak
    self.effort = effort
    self.loggedAt = loggedAt
  }
}

public struct BodyLog: StoredRow, Identifiable {
  public static let databaseTableName = "body_log"
  public var id: Int64?
  public var loggedAt: Date
  public var weightKg: Double?
  /// Centimetres by place.
  public var measurements: [String: Double]?
  /// The name of a file in the photo folder.
  public var photo: String?
  public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }

  public init(loggedAt: Date, weightKg: Double? = nil, measurements: [String: Double]? = nil, photo: String? = nil) {
    self.loggedAt = loggedAt
    self.weightKg = weightKg
    self.measurements = measurements
    self.photo = photo
  }
}

public struct ExerciseProfile: StoredRow {
  public static let databaseTableName = "exercise_profile"
  public var exerciseId: String
  public private(set) var loadType: LoadType
  public private(set) var unit: WeightUnit
  public private(set) var step, stepFrom: Double?
  public private(set) var weights: [Double]?
  /// The user said whether the machine shows kilograms or pounds.
  public var unitConfirmed: Bool
  public var calibratedAt: Date?
  public var note: String?
  public var favorite: Bool

  public init(exerciseId: String, load: LoadProfile) {
    self.exerciseId = exerciseId
    loadType = load.type
    unit = load.unit
    unitConfirmed = false
    favorite = false
    self.load = load
  }

  public var asksForUnit: Bool { loadType.asksForUnit && !unitConfirmed }
  public var load: LoadProfile {
    get { LoadProfile(type: loadType, unit: unit, scale: weights.map { .list($0) } ?? .step(step ?? 1, from: stepFrom ?? 0)) }
    set {
      loadType = newValue.type
      unit = newValue.unit
      switch newValue.scale {
      case .step(let size, let from): (step, stepFrom, weights) = (size, from, nil)
      case .list(let values): (step, stepFrom, weights) = (nil, nil, values.sorted())
      }
    }
  }
}
