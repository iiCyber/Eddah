import EddahCore
import Foundation
import GRDB

/// A day of this week, and what was done of it.
public struct WeekDay: Hashable, Sendable, Identifiable {
  public let plan: PlanDay
  public let date: Date
  public let isToday: Bool
  /// The sessions of this week that belong to this day, also when it was done on another date.
  public let lifted, ranCardio: Bool
  /// The last session with weights of this day, for its summary.
  public let session: Int64?
  public let cardioSession: Int64?
  public var id: Int { plan.weekday }
  public var isDone: Bool { plan.type == .cardio ? ranCardio : lifted }
  /// The light cardio that comes after the weights.
  public var hasCardioAfter: Bool { plan.type == .resistance && plan.cardioProgram != nil }
}

/// A session on a machine, and what it can be compared with.
public struct CardioSummary: Hashable, Sendable {
  public let session: Session
  public let log: CardioLog
  /// All cardio from Sunday on, whatever the machine.
  public let secondsThisWeek: Int
  /// The last time with the same machine and the same program.
  public let previous: CardioLog?
}

/// What a session was, for the screen at its end.
public struct SessionSummary: Hashable, Sendable {
  public struct Item: Hashable, Sendable, Identifiable {
    public let exercise: SessionExercise
    public let sets: [SetLog]
    /// The first set of the next time. nil when nothing was done.
    public let next: Suggestion?
    public var id: Int64 { exercise.id ?? 0 }
    public var left: Int { max(0, exercise.sets - sets.count) }
    /// Sets in a row with the same weight, or without one.
    public var groups: [[SetLog]] {
      sets.reduce(into: []) { groups, set in
        if let last = groups.last, last[0].load == set.load { groups[groups.count - 1].append(set) } else { groups.append([set]) }
      }
    }
  }
  public let session: Session
  public let items: [Item]
  public var done: [Item] { items.filter { !$0.sets.isEmpty } }
  /// An exercise that was replaced half way is not missing, its replacement is.
  public var unfinished: [Item] {
    let replaced = Set(items.map { $0.exercise.originalExerciseId })
    return items.filter { $0.left > 0 && !($0.exercise.skipped && replaced.contains($0.exercise.exerciseId)) }
  }
  public var sets: Int { items.map(\.sets.count).reduce(0, +) }
  public var duration: TimeInterval { (session.endedAt ?? session.startedAt).timeIntervalSince(session.startedAt) }
}

public struct WarmupMove: Codable, Hashable, Sendable, Identifiable {
  public var exercise, name, cue: String
  public var seconds: Int
  public var id: String { exercise }
  enum CodingKeys: String, CodingKey { case exercise, name = "name_ar", cue = "cue_ar", seconds }
  public init(exercise: String, name: String, cue: String, seconds: Int) {
    self.exercise = exercise
    self.name = name
    self.cue = cue
    self.seconds = seconds
  }
  /// content/warmup.json
  public static func all(from file: Data) throws -> [WarmupMove] {
    struct File: Decodable { let moves: [WarmupMove] }
    return try JSONDecoder().decode(File.self, from: file).moves
  }
}

extension Store {
  /// The Sunday of a week, whatever day the phone starts its weeks with.
  private func sunday(before date: Date) -> Date {
    let start = calendar.startOfDay(for: date)
    return calendar.date(byAdding: .day, value: 1 - calendar.component(.weekday, from: start), to: start)!
  }

  /// The active plan, from Sunday to Saturday.
  public func week(at now: Date) throws -> [WeekDay] {
    guard let plan: String = try setting(.activePlan) else { return [] }
    let sunday = sunday(before: now), end = calendar.date(byAdding: .day, value: 7, to: sunday)!
    let today = calendar.component(.weekday, from: now)
    return try db.read { db in
      let sessions = try Row.fetchAll(db, sql: """
        SELECT id, weekday, EXISTS (SELECT 1 FROM set_log WHERE session_id = s.id AND NOT is_warmup) AS lifted,
          EXISTS (SELECT 1 FROM cardio_log WHERE session_id = s.id) AS ran
        FROM session s WHERE ended_at IS NOT NULL AND plan_id = ? AND started_at >= ? AND started_at < ? ORDER BY started_at
        """, arguments: [plan, sunday, end])
      return try PlanDay.filter(Column("plan_id") == plan).order(Column("weekday")).fetchAll(db).map { day in
        let ours = sessions.filter { $0["weekday"] == day.weekday }
        return WeekDay(plan: day, date: calendar.date(byAdding: .day, value: day.weekday - 1, to: sunday)!, isToday: day.weekday == today,
                       lifted: ours.contains { $0["lifted"] }, ranCardio: ours.contains { $0["ran"] },
                       session: ours.last { $0["lifted"] }?["id"], cardioSession: ours.last { $0["ran"] }?["id"])
      }
    }
  }

  /// The week of the training cycle, from 1. It starts with the first session.
  public func cycle(at now: Date) throws -> (week: Int, of: Int)? {
    guard let id: String = try setting(.activePlan), let plan = try db.read({ try Plan.fetchOne($0, key: id) }) else { return nil }
    let start: Date = try setting(.cycleStart) ?? now
    let days = calendar.dateComponents([.day], from: sunday(before: start), to: sunday(before: now)).day ?? 0
    return (min(plan.weeks, max(0, days / 7) + 1), plan.weeks)
  }

  public func cardioSummary(of session: Int64) throws -> CardioSummary {
    try db.read { db in
      guard let row = try Session.fetchOne(db, key: session),
            let log = try CardioLog.filter(Column("session_id") == session).order(Column("id").desc).fetchOne(db) else { throw Failure.notFound }
      let sunday = sunday(before: row.startedAt), end = calendar.date(byAdding: .day, value: 7, to: sunday)!
      let seconds = try Int.fetchOne(db, sql: """
        SELECT coalesce(sum(c.seconds), 0) FROM cardio_log c JOIN session s ON s.id = c.session_id WHERE s.started_at >= ? AND s.started_at < ?
        """, arguments: [sunday, end]) ?? 0
      let previous = try CardioLog.filter(Column("exercise_id") == log.exerciseId && Column("program") == log.program && Column("logged_at") < log.loggedAt)
        .order(Column("logged_at").desc).fetchOne(db)
      return CardioSummary(session: row, log: log, secondsThisWeek: seconds, previous: previous)
    }
  }

  public func hasLoggedSets() throws -> Bool { try db.read { try !SetLog.filter(!Column("is_warmup")).isEmpty($0) } }

  /// What the exercise starts with next time, if the session ended now.
  public func nextTime(for exercise: SessionExercise, at now: Date) throws -> Suggestion {
    try db.read { try self.nextTime(exercise, now, $0) }
  }

  public func summary(of session: Int64, at now: Date) throws -> SessionSummary {
    try db.read { db in
      guard let row = try Session.fetchOne(db, key: session) else { throw Failure.notFound }
      let sets = try SetLog.filter(Column("session_id") == session && !Column("is_warmup")).order(Column("position")).fetchAll(db)
      let exercises = try SessionExercise.filter(Column("session_id") == session).order(Column("position"), Column("id")).fetchAll(db)
      return SessionSummary(session: row, items: try exercises.map { exercise in
        let own = sets.filter { $0.exerciseId == exercise.exerciseId }
        return .init(exercise: exercise, sets: own, next: own.isEmpty ? nil : try self.nextTime(exercise, now, db))
      })
    }
  }
}
