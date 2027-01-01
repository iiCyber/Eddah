import EddahCore
import Foundation
import GRDB

/// One exercise over time, for docs/SPEC.md section 10.
public struct ExerciseProgress: Hashable, Sendable {
  /// What is drawn: the weight, or the reps or seconds of an exercise that never had one.
  public enum Measure: Hashable, Sendable { case weight, amount(AmountUnit) }
  /// The best set of one session.
  public struct Point: Hashable, Sendable, Identifiable {
    public let session: Int64
    public let date: Date
    public let weight: Weight?
    public let amount: Int
    public let unit: AmountUnit
    public var id: Int64 { session }
  }
  public let exercise: String
  public let measure: Measure
  /// On an assisted machine less weight is better.
  public let lessIsBetter: Bool
  public let isCalibrated: Bool
  /// Oldest first.
  public let points: [Point]
  /// The newest of each kind.
  public let heaviest, mostReps: ExerciseRecord?

  public func value(_ point: Point) -> Double { measure == .weight ? point.weight?.kilograms ?? 0 : Double(point.amount) }
}

/// A set that was better than everything before it. Only after the calibration, docs/SPEC.md section 10.
public struct ExerciseRecord: Hashable, Sendable, Identifiable {
  public enum Kind: Hashable, Sendable { case heaviest, mostReps }
  public let exercise: String
  public let kind: Kind
  public let session: Int64
  public let date: Date
  public let weight: Weight?
  public let amount: Int
  public let unit: AmountUnit
  public struct ID: Hashable, Sendable { let session: Int64; let exercise: String }
  public var id: ID { .init(session: session, exercise: exercise) }
}

public struct CardioWeek: Hashable, Sendable, Identifiable {
  public let start: Date
  public let seconds: Int
  public var id: Date { start }
  public var minutes: Int { Int((Double(seconds) / 60).rounded()) }
}

public struct MonthSummary: Hashable, Sendable {
  public let start: Date
  public let trainingDays: Int
  public let records: [ExerciseRecord]
  /// From the last weekly average before the month, or the first in it, to the last one in it.
  public let bodyChange: Double?
  /// Part of the month was in Ramadan mode.
  public let hasRamadan: Bool
}

public struct BodyWeek: Hashable, Sendable, Identifiable {
  public let start: Date
  /// The average of the week.
  public let kilograms: Double
  public var id: Date { start }
}

extension Store {
  private struct Lift {
    let exercise: String, session: Int64, date: Date, weight: Weight?, amount: Int, unit: AmountUnit
    var kilograms: Double { weight?.kilograms ?? 0 }
  }

  /// Every working set of the sessions that are over, oldest first.
  private func lifts(of exercise: String?, _ db: Database) throws -> [Lift] {
    try Row.fetchAll(db, sql: """
      SELECT l.exercise_id, l.session_id, s.started_at, l.weight, l.weight_unit, l.amount, l.amount_unit FROM set_log l JOIN session s ON s.id = l.session_id
      WHERE s.ended_at IS NOT NULL AND NOT l.is_warmup AND (:exercise IS NULL OR l.exercise_id = :exercise) ORDER BY s.started_at, s.id, l.position
      """, arguments: ["exercise": exercise]).map { row in
      let weight = (row["weight"] as Double?).map { Weight($0, WeightUnit(rawValue: row["weight_unit"]) ?? .kg) }
      return Lift(exercise: row["exercise_id"], session: row["session_id"], date: row["started_at"], weight: weight, amount: row["amount"],
                  unit: AmountUnit(rawValue: row["amount_unit"]) ?? .reps)
    }
  }

  /// At most one for each exercise in a session: a new weight says more than more reps.
  private func records(_ lifts: [Lift], _ db: Database) throws -> [ExerciseRecord] {
    let profiles = Dictionary(uniqueKeysWithValues: try ExerciseProfile.fetchAll(db).map { ($0.exerciseId, $0) })
    var result: [ExerciseRecord] = []
    for (exercise, all) in Dictionary(grouping: lifts, by: \.exercise) {
      let hasWeight = all.contains { $0.weight != nil }, less = profiles[exercise]?.load.type == .assisted
      // Without a weight there is nothing to calibrate, but the first session cannot be a record.
      let calibrated = hasWeight ? profiles[exercise]?.calibratedAt : all.first?.date
      guard let calibrated else { continue }
      var best: Double?, most: [Int: Int] = [:]
      for session in Dictionary(grouping: all, by: \.session).values.sorted(by: { ($0[0].date, $0[0].session) < ($1[0].date, $1[0].session) }) {
        func key(_ lift: Lift) -> Int { Int((lift.kilograms * 100).rounded()) }
        let top = session.max { less ? ($1.kilograms, $0.amount) < ($0.kilograms, $1.amount) : ($0.kilograms, $0.amount) < ($1.kilograms, $1.amount) }!
        if session[0].date > calibrated, let before = best {
          func record(_ kind: ExerciseRecord.Kind, _ lift: Lift) -> ExerciseRecord {
            .init(exercise: exercise, kind: kind, session: lift.session, date: lift.date, weight: lift.weight, amount: lift.amount, unit: lift.unit)
          }
          if less ? top.kilograms < before - 0.01 : top.kilograms > before + 0.01 { result.append(record(.heaviest, top)) }
          else if let more = session.filter({ lift in most[key(lift)].map { lift.amount > $0 } ?? false })
            .max(by: { less ? ($1.kilograms, $0.amount) < ($0.kilograms, $1.amount) : ($0.kilograms, $0.amount) < ($1.kilograms, $1.amount) }) {
            result.append(record(.mostReps, more))
          }
        }
        best = best.map { less ? min($0, top.kilograms) : max($0, top.kilograms) } ?? top.kilograms
        for lift in session { most[key(lift)] = max(most[key(lift)] ?? 0, lift.amount) }
      }
    }
    return result.sorted { ($0.date, $0.exercise) < ($1.date, $1.exercise) }
  }

  /// With a set that counts, the most trained first.
  public func trainedExercises() throws -> [String] {
    try db.read { try String.fetchAll($0, sql: """
      SELECT l.exercise_id FROM set_log l JOIN session s ON s.id = l.session_id WHERE s.ended_at IS NOT NULL AND NOT l.is_warmup
      GROUP BY l.exercise_id ORDER BY count(DISTINCT s.id) DESC, max(s.started_at) DESC, min(l.id)
      """) }
  }

  public func progress(of exercise: String) throws -> ExerciseProgress {
    try db.read { db in
      let lifts = try self.lifts(of: exercise, db), profile = try ExerciseProfile.fetchOne(db, key: exercise)
      let hasWeight = lifts.contains { $0.weight != nil }, less = profile?.load.type == .assisted
      let points = Dictionary(grouping: lifts, by: \.session).values.map { sets -> ExerciseProgress.Point in
        let top = sets.max {
          guard hasWeight else { return $0.amount < $1.amount }
          return less ? ($1.kilograms, $0.amount) < ($0.kilograms, $1.amount) : ($0.kilograms, $0.amount) < ($1.kilograms, $1.amount)
        }!
        return .init(session: top.session, date: top.date, weight: top.weight, amount: top.amount, unit: top.unit)
      }.sorted { ($0.date, $0.session) < ($1.date, $1.session) }
      let records = try self.records(lifts, db)
      return ExerciseProgress(exercise: exercise, measure: hasWeight ? .weight : .amount(lifts.last?.unit ?? .reps), lessIsBetter: less,
                              isCalibrated: hasWeight ? profile?.calibratedAt != nil : !lifts.isEmpty, points: points,
                              heaviest: records.last { $0.kind == .heaviest }, mostReps: records.last { $0.kind == .mostReps })
    }
  }

  public func records(from start: Date, to end: Date) throws -> [ExerciseRecord] {
    try db.read { db in try self.records(self.lifts(of: nil, db), db).filter { $0.date >= start && $0.date < end } }
  }

  /// Sunday to Saturday, the current week last.
  public func cardioWeeks(_ count: Int, at now: Date) throws -> [CardioWeek] {
    let this = weekStart(of: now), starts = (0..<count).reversed().map { calendar.date(byAdding: .day, value: -7 * $0, to: this)! }
    let rows = try db.read { try Row.fetchAll($0, sql: """
      SELECT s.started_at, c.seconds FROM cardio_log c JOIN session s ON s.id = c.session_id WHERE s.started_at >= ? AND s.started_at < ?
      """, arguments: [starts.first ?? this, calendar.date(byAdding: .day, value: 7, to: this)!]) }
    let seconds = Dictionary(grouping: rows) { weekStart(of: $0["started_at"]) }.mapValues { $0.reduce(0) { $0 + ($1["seconds"] as Int) } }
    return starts.map { CardioWeek(start: $0, seconds: seconds[$0] ?? 0) }
  }

  /// The month that `date` is in.
  public func month(of date: Date) throws -> MonthSummary {
    let range = calendar.dateInterval(of: .month, for: date)!, weeks = try bodyWeeks()
    let inside = weeks.filter { calendar.date(byAdding: .day, value: 6, to: $0.start)! >= range.start && $0.start < range.end }
    let before = weeks.last { calendar.date(byAdding: .day, value: 6, to: $0.start)! < range.start } ?? inside.first
    let change = inside.last.flatMap { last in before.flatMap { $0.start == last.start ? nil : last.kilograms - $0.kilograms } }
    return MonthSummary(start: range.start, trainingDays: try report(from: range.start, to: range.end).trainingDays,
                        records: try records(from: range.start, to: range.end), bodyChange: change,
                        hasRamadan: try ramadans().contains { $0.start < range.end && ($0.end ?? .distantFuture) >= range.start })
  }

  /// The first session of all.
  public func firstTraining() throws -> Date? {
    try db.read { try Date.fetchOne($0, sql: "SELECT min(started_at) FROM session WHERE ended_at IS NOT NULL") }
  }

  // MARK: The body

  /// Newest first.
  public func bodyLogs() throws -> [BodyLog] {
    try db.read { try BodyLog.order(Column("logged_at").desc, Column("id").desc).fetchAll($0) }
  }
  public func bodyWeeks() throws -> [BodyWeek] {
    let logs = try db.read { try BodyLog.filter(Column("weight_kg") != nil).fetchAll($0) }
    return Dictionary(grouping: logs) { weekStart(of: $0.loggedAt) }
      .map { BodyWeek(start: $0, kilograms: $1.compactMap(\.weightKg).reduce(0, +) / Double($1.count)) }.sorted { $0.start < $1.start }
  }
  public func deleteBodyLog(_ id: Int64) throws { _ = try db.write { try BodyLog.deleteOne($0, key: id) } }
}
