import EddahCore
import Foundation
import GRDB

/// The database of the app. Every change is one transaction that is on the disk when the call returns.
public final class Store: Sendable {
  public let db: any DatabaseWriter
  private let loadTypes: [String: LoadType]
  public let calendar: Calendar

  public enum Failure: Error, Equatable { case noOpenSession, sessionIsOpen, notFound, planInUse, unknownWeekday(String) }

  /// `path` nil is a database in memory, for tests.
  public init(path: String?, loadTypes: [String: LoadType] = [:], calendar: Calendar = .current,
              migrator: DatabaseMigrator = Schema.migrator) throws {
    var configuration = Configuration()
    configuration.prepareDatabase { db in
      // A set that was logged has to survive an empty battery.
      try db.execute(sql: "PRAGMA synchronous = FULL")
      try db.execute(sql: "PRAGMA fullfsync = ON")
    }
    db = try path.map { try DatabasePool(path: $0, configuration: configuration) } ?? DatabaseQueue(configuration: configuration)
    self.loadTypes = loadTypes
    self.calendar = calendar
    try migrator.migrate(db)
    // Tells the backups of this history from those of another one in the same folder.
    try db.write { db in
      if try Self.setting(.historyID, String.self, db) == nil {
        try Self.set(.historyID, String(UUID().uuidString.prefix(8)).lowercased(), db)
      }
    }
  }

  // MARK: Settings

  public enum SettingKey: String, Sendable, CaseIterable {
    case historyID = "history_id", activePlan = "active_plan", cycleStart = "cycle_start", warmup, comeback
    case comebackDeclined = "comeback_declined", lightWeek = "light_week"
    case ramadan, ramadanPast = "ramadan_past", ramadanDeclined = "ramadan_declined", afterRamadan = "after_ramadan"
    case cardioLevels = "cardio_levels", cardioRun = "cardio_run", cardioMachine = "cardio_machine", silentCoach = "silent_coach", welcomed
  }

  public func setting<T: Codable>(_ key: SettingKey, as type: T.Type = T.self) throws -> T? {
    try db.read { try Self.setting(key, type, $0) }
  }
  public func set<T: Codable & Sendable>(_ key: SettingKey, to value: T?) throws { try db.write { try Self.set(key, value, $0) } }

  static func setting<T: Codable>(_ key: SettingKey, _ type: T.Type, _ db: Database) throws -> T? {
    try String.fetchOne(db, sql: "SELECT value FROM setting WHERE key = ?", arguments: [key.rawValue])
      .flatMap { try JSONDecoder().decode([T].self, from: Data($0.utf8)).first }
  }
  static func set<T: Codable>(_ key: SettingKey, _ value: T?, _ db: Database) throws {
    guard let value else { return try db.execute(sql: "DELETE FROM setting WHERE key = ?", arguments: [key.rawValue]) }
    let text = String(decoding: try JSONEncoder().encode([value]), as: UTF8.self)
    try db.execute(sql: "INSERT INTO setting VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", arguments: [key.rawValue, text])
  }

  // MARK: Plans

  private struct PlanFile: Decodable {
    struct Plan: Decodable { let id, name_ar, status: String; let weeks: Int; let week: [String: Day] }
    struct Day: Decodable {
      struct After: Decodable { let type: String; let minutes: Int }
      let type: PlanDay.Kind
      let name_ar, program: String?
      let minutes: Int?
      let after: After?
      let items: [Item]?
    }
    struct Item: Decodable {
      let exercise: String
      let name_ar: String?
      let sets, min, max, rest_seconds: Int
      let unit: AmountUnit
    }
    let plans: [Plan]
  }

  /// Fills an empty database with content/plans.json. Later it does nothing, so changes by the user stay.
  public func addPlans(from file: Data) throws {
    let plans = try JSONDecoder().decode(PlanFile.self, from: file).plans
    try db.write { db in
      guard try Plan.fetchCount(db) == 0 else { return }
      for (position, source) in plans.enumerated() {
        var plan = Plan(id: source.id, name: source.name_ar, status: source.status, weeks: source.weeks, position: position)
        try plan.insert(db)
        for (key, value) in source.week.sorted(by: { $0.key < $1.key }) {
          guard let index = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"].firstIndex(of: key) else { throw Failure.unknownWeekday(key) }
          var day = PlanDay(planId: plan.id, weekday: index + 1, type: value.type, name: value.name_ar,
                            cardioProgram: value.program ?? value.after?.type, cardioMinutes: value.minutes ?? value.after?.minutes)
          try day.insert(db)
          for (position, item) in (value.items ?? []).enumerated() {
            var row = PlanItem(planDayId: day.id!, position: position, exerciseId: item.exercise, name: item.name_ar,
                               target: SetTarget(sets: item.sets, min: item.min, max: item.max, unit: item.unit), restSeconds: item.rest_seconds)
            try row.insert(db)
          }
        }
      }
      try Self.set(.activePlan, plans.first { $0.status == "approved_default" }?.id, db)
    }
  }

  public func plans() throws -> [Plan] { try db.read { try Plan.order(Column("position")).fetchAll($0) } }
  public func days(of plan: String) throws -> [PlanDay] {
    try db.read { try PlanDay.filter(Column("plan_id") == plan).order(Column("weekday")).fetchAll($0) }
  }
  public func items(of day: Int64) throws -> [PlanItem] { try db.read { try Self.items(of: day, $0) } }
  static func items(of day: Int64, _ db: Database) throws -> [PlanItem] {
    try PlanItem.filter(Column("plan_day_id") == day).order(Column("position")).fetchAll(db)
  }

  /// Replaces the exercises of a day. Sessions are not touched.
  public func setItems(_ items: [PlanItem], of day: Int64) throws {
    try db.write { db in
      try PlanItem.filter(Column("plan_day_id") == day).deleteAll(db)
      for (position, item) in items.enumerated() {
        var row = item
        (row.id, row.planDayId, row.position) = (nil, day, position)
        try row.insert(db)
      }
    }
  }

  // MARK: Exercises

  public func profile(of exercise: String) throws -> ExerciseProfile { try db.read { try self.profile(exercise, $0) } }
  private func profile(_ exercise: String, _ db: Database) throws -> ExerciseProfile {
    try ExerciseProfile.fetchOne(db, key: exercise)
      ?? ExerciseProfile(exerciseId: exercise, load: .standard(loadTypes[exercise] ?? .stack))
  }
  public func save(_ profile: ExerciseProfile) throws {
    try db.write { var row = profile; try row.save($0) }
  }

  /// The earlier sessions of an exercise, oldest first, whatever plan they came from.
  public func history(of exercise: String, limit: Int = 1000) throws -> [PastSession] {
    try db.read { try Self.history(exercise, limit: limit, $0) }
  }
  private static func history(_ exercise: String, limit: Int, including session: Int64? = nil, _ db: Database) throws -> [PastSession] {
    let sessions = try Row.fetchAll(db, sql: """
      SELECT s.id, s.started_at, e.mode, e.sets FROM session s
      LEFT JOIN session_exercise e ON e.session_id = s.id AND e.exercise_id = :exercise
      WHERE (s.ended_at IS NOT NULL OR s.id = :session) AND s.id IN (SELECT session_id FROM set_log WHERE exercise_id = :exercise)
      ORDER BY s.started_at DESC, s.id DESC LIMIT :limit
      """, arguments: ["exercise": exercise, "limit": limit, "session": session])
    return try sessions.reversed().map { row in
      let sets = try SetLog.filter(Column("session_id") == row["id"] as Int64 && Column("exercise_id") == exercise)
        .order(Column("position")).fetchAll(db).map(\.logged)
      let mode = (row["mode"] as String?).flatMap(SessionMode.init) ?? .normal
      return PastSession(date: row["started_at"], mode: mode, plannedSets: row["sets"] ?? sets.filter { !$0.isWarmup }.count, sets: sets)
    }
  }

  // MARK: Sessions

  public func lastResistanceSession() throws -> Date? { try db.read(Self.lastResistanceSession) }
  static func lastResistanceSession(_ db: Database) throws -> Date? {
    try Date.fetchOne(db, sql: """
      SELECT started_at FROM session s WHERE ended_at IS NOT NULL
      AND EXISTS (SELECT 1 FROM set_log WHERE session_id = s.id AND NOT is_warmup) ORDER BY started_at DESC LIMIT 1
      """)
  }

  /// Starts a day of a plan. What it asks for is copied, so a later change of the plan does not matter.
  @discardableResult
  public func start(day: Int64, at now: Date) throws -> Session {
    try db.write { db in
      guard try Self.openSession(db) == nil else { throw Failure.sessionIsOpen }
      guard let day = try PlanDay.fetchOne(db, key: day), day.type != .rest,
            let plan = try Plan.fetchOne(db, key: day.planId) else { throw Failure.notFound }
      var session = Session(kind: day.type == .cardio ? .cardio : .resistance, startedAt: now, planId: plan.id,
                            planName: plan.name, dayName: day.name, weekday: day.weekday)
      try session.insert(db)
      if try Self.setting(.cycleStart, Date.self, db) == nil { try Self.set(.cycleStart, now, db) }
      // The first week back starts with the first session, not with the answer.
      if var comeback = try Self.setting(.comeback, Comeback.self, db), try Self.lastResistanceSession(db).map({ comeback.start > $0 }) ?? false {
        comeback.start = now
        try Self.set(.comeback, comeback, db)
      }
      let lightWeek = try self.isLightWeek(now, db)
      for item in try Self.items(of: day.id!, db) {
        let today = lightWeek ? .lightWeek : try self.today(item.exerciseId, now, db)
        let mode: SessionMode = switch today { case .normal: .normal; case .lightWeek: .light; case .comeback: .comeback }
        let sets = ExerciseContext(profile: .standard(.plates), target: item.target, today: today).plannedSets
        var row = SessionExercise(sessionId: session.id!, position: item.position, exerciseId: item.exerciseId,
                                  originalExerciseId: item.originalExerciseId, name: item.name, mode: mode, sets: sets,
                                  min: item.min, max: item.max, unit: item.unit, restSeconds: item.restSeconds, skipped: false)
        // A plan can name an exercise twice in a day; its sets belong together.
        if var same = try SessionExercise.filter(Column("session_id") == session.id! && Column("exercise_id") == item.exerciseId).fetchOne(db) {
          same.sets += sets
          try same.update(db)
        } else { try row.insert(db) }
      }
      return session
    }
  }

  private func today(_ exercise: String, _ now: Date, _ db: Database) throws -> ExerciseContext.Today {
    guard let comeback = try Self.setting(.comeback, Comeback.self, db) else { return .normal }
    let last = try Self.history(exercise, limit: 1, db).last?.date
    return comeback.relief(today: now, lastDone: last, calendar: calendar).map { .comeback($0) } ?? .normal
  }

  private static func openSession(_ db: Database) throws -> Session? { try Session.filter(Column("ended_at") == nil).fetchOne(db) }

  /// The open session, exactly as it was left.
  public func openSession() throws -> OpenSession? {
    try db.read { db in try Self.openSession(db).map { try OpenSession($0, db) } }
  }

  private func change<T>(_ body: (Database, inout Session) throws -> T) throws -> T {
    try db.write { db in
      guard var session = try Self.openSession(db) else { throw Failure.noOpenSession }
      let result = try body(db, &session)
      try session.update(db)
      return result
    }
  }

  private static func exercise(_ id: Int64, in session: Session, _ db: Database) throws -> SessionExercise {
    guard let row = try SessionExercise.fetchOne(db, key: id), row.sessionId == session.id else { throw Failure.notFound }
    return row
  }

  /// Saves a set and starts the rest, in one step. A warm-up has no rest.
  @discardableResult
  public func log(_ set: LoggedSet, for exercise: Int64, at now: Date) throws -> SetLog {
    try change { db, session in
      let exercise = try Self.exercise(exercise, in: session, db)
      let last = try Int.fetchOne(db, sql: "SELECT max(position) FROM set_log WHERE session_id = ?", arguments: [session.id]) ?? 0
      var row = SetLog(sessionId: session.id!, exerciseId: exercise.exerciseId, position: last + 1, set: set, unit: exercise.unit, at: now)
      try row.insert(db)
      (session.restStartedAt, session.restSeconds) = set.isWarmup ? (nil, nil) : (now, exercise.restSeconds)
      return row
    }
  }

  /// Also for a set of a session that is over.
  public func update(_ set: SetLog) throws { try db.write { try set.update($0) } }
  public func deleteSet(_ id: Int64) throws { _ = try db.write { try SetLog.deleteOne($0, key: id) } }

  public func extendRest(by seconds: Int) throws { try change { $1.restSeconds = $1.restSeconds.map { $0 + seconds } } }
  public func endRest() throws { try change { ($1.restStartedAt, $1.restSeconds) = (nil, nil) } }

  public func postpone(_ exercise: Int64) throws {
    try change { db, session in
      var row = try Self.exercise(exercise, in: session, db)
      row.position = 1 + (try Int.fetchOne(db, sql: "SELECT max(position) FROM session_exercise WHERE session_id = ?", arguments: [session.id]) ?? 0)
      row.skipped = false
      try row.update(db)
    }
  }
  public func skip(_ exercise: Int64, _ skipped: Bool = true) throws {
    try change { db, session in
      var row = try Self.exercise(exercise, in: session, db)
      row.skipped = skipped
      try row.update(db)
    }
  }

  /// Another exercise instead, today or in the whole plan. Sets that are already done stay with the exercise they were done with.
  public func replace(_ exercise: Int64, with other: String, name: String? = nil, always: Bool = false, at now: Date) throws {
    try change { db, session in
      var row = try Self.exercise(exercise, in: session, db)
      guard row.exerciseId != other else { return }
      let old = row, original = row.originalExerciseId ?? row.exerciseId
      let done = try SetLog.filter(Column("session_id") == session.id! && Column("exercise_id") == old.exerciseId && !Column("is_warmup")).fetchCount(db)
      let anyDone = try !SetLog.filter(Column("session_id") == session.id! && Column("exercise_id") == old.exerciseId).isEmpty(db)
      if var existing = try SessionExercise.filter(Column("session_id") == session.id! && Column("exercise_id") == other).fetchOne(db) {
        // Back to one that was already here.
        existing.skipped = false
        existing.position = row.position
        try existing.update(db)
        if anyDone { row.skipped = true; try row.update(db) } else { try row.delete(db) }
      } else {
        var new = row
        new.exerciseId = other
        new.originalExerciseId = other == original ? nil : original
        new.name = name
        if old.mode != .light {
          new.mode = try self.today(other, now, db) == .normal ? .normal : .comeback
        }
        if anyDone {
          row.skipped = true
          try row.update(db)
          new.id = nil
          new.sets = Swift.max(1, old.sets - done)
          try new.insert(db)
        } else { try new.update(db) }
      }
      if always, let plan = session.planId {
        try db.execute(sql: """
          UPDATE plan_item SET exercise_id = :new, name = :name,
            original_exercise_id = CASE WHEN coalesce(original_exercise_id, exercise_id) = :new THEN NULL ELSE coalesce(original_exercise_id, exercise_id) END
          WHERE exercise_id = :old AND plan_day_id IN (SELECT id FROM plan_day WHERE plan_id = :plan)
          """, arguments: ["new": other, "name": name, "old": old.exerciseId, "plan": plan])
      }
    }
  }

  /// Ends the open session with what is there. One without anything in it is removed.
  public func finish(at end: Date) throws {
    try db.write { db in
      guard var session = try Self.openSession(db) else { throw Failure.noOpenSession }
      session.endedAt = end
      (session.restStartedAt, session.restSeconds) = (nil, nil)
      try session.update(db)
      let exercises = try String.fetchAll(db, sql: "SELECT DISTINCT exercise_id FROM set_log WHERE session_id = ? AND NOT is_warmup AND weight IS NOT NULL", arguments: [session.id])
      for exercise in exercises { try self.finishCalibration(of: exercise, plan: session.planId, at: end, db) }
      try db.execute(sql: """
        DELETE FROM session WHERE id = ? AND id NOT IN (SELECT session_id FROM set_log) AND id NOT IN (SELECT session_id FROM cardio_log)
        """, arguments: [session.id])
    }
  }

  private func finishCalibration(of exercise: String, plan: String?, at date: Date, _ db: Database) throws {
    var profile = try profile(exercise, db)
    guard profile.calibratedAt == nil, try calibrationIsOver(exercise, plan: plan, with: nil, db) else { return }
    profile.calibratedAt = date
    try profile.save(db)
  }

  /// `session` also counts when it is still open.
  private func calibrationIsOver(_ exercise: String, plan: String?, with session: Int64?, _ db: Database) throws -> Bool {
    let perWeek = try Int.fetchOne(db, sql: """
      SELECT count(DISTINCT d.id) FROM plan_item i JOIN plan_day d ON d.id = i.plan_day_id WHERE i.exercise_id = ? AND d.plan_id = ?
      """, arguments: [exercise, plan]) ?? 0
    let sessions = try Int.fetchOne(db, sql: """
      SELECT count(DISTINCT session_id) FROM set_log WHERE exercise_id = ? AND NOT is_warmup AND weight IS NOT NULL
      AND session_id IN (SELECT id FROM session WHERE ended_at IS NOT NULL OR id = ?)
      """, arguments: [exercise, session]) ?? 0
    return sessions >= ExerciseContext.calibrationSessions(perWeek: perWeek)
  }

  func nextTime(_ exercise: SessionExercise, _ now: Date, _ db: Database) throws -> Suggestion {
    let profile = try profile(exercise.exerciseId, db), id = exercise.exerciseId
    let plan = try Session.fetchOne(db, key: exercise.sessionId)?.planId
    let comeback = try Self.setting(.comeback, Comeback.self, db)?.relief(today: now, lastDone: now, calendar: calendar)
    let calibrated = try profile.calibratedAt != nil || calibrationIsOver(id, plan: plan, with: exercise.sessionId, db)
    return ExerciseContext(profile: profile.load, target: SetTarget(sets: exercise.sets, min: exercise.min, max: exercise.max, unit: exercise.unit),
                           history: try Self.history(id, limit: 12, including: exercise.sessionId, db), isCalibrated: calibrated,
                           today: comeback.map { .comeback($0) } ?? .normal).firstSet()
  }

  /// Starts a session on a machine. `day` is the day of the plan it belongs to, also for the light cardio after the weights.
  @discardableResult
  public func startCardio(_ run: CardioRun, name: String? = nil, day: Int64? = nil, at now: Date) throws -> Session {
    try db.write { db in
      guard try Self.openSession(db) == nil else { throw Failure.sessionIsOpen }
      var session = Session(kind: .cardio, startedAt: now, dayName: name)
      if let day {
        guard let day = try PlanDay.fetchOne(db, key: day), let plan = try Plan.fetchOne(db, key: day.planId) else { throw Failure.notFound }
        (session.planId, session.planName, session.weekday) = (plan.id, plan.name, day.weekday)
        if try Self.setting(.cycleStart, Date.self, db) == nil { try Self.set(.cycleStart, now, db) }
      }
      try session.insert(db)
      try Self.set(.cardioRun, run, db)
      return session
    }
  }

  /// Pause, go on, or the next phase.
  public func update(_ run: CardioRun) throws {
    try db.write { db in
      guard try Self.openSession(db)?.kind == .cardio else { throw Failure.noOpenSession }
      try Self.set(.cardioRun, run, db)
    }
  }

  /// Saves the result and ends the session in one step.
  @discardableResult
  public func finishCardio(_ result: CardioResult, at end: Date) throws -> Session {
    try db.write { db in
      guard var session = try Self.openSession(db), session.kind == .cardio, let run = try Self.setting(.cardioRun, CardioRun.self, db) else { throw Failure.noOpenSession }
      var log = CardioLog(sessionId: session.id!, exerciseId: run.machine.exercise, program: run.program.rawValue, seconds: result.seconds,
                          distanceKm: result.distanceKm, peak: result.peak, effort: result.effort, loggedAt: end)
      try log.insert(db)
      session.endedAt = end
      try session.update(db)
      try Self.set(.cardioRun, CardioRun?.none, db)
      return session
    }
  }

  /// Throws away a session that is not finished.
  public func cancelCardio() throws {
    try db.write { db in
      guard let session = try Self.openSession(db), session.kind == .cardio else { throw Failure.noOpenSession }
      try session.delete(db)
      try Self.set(.cardioRun, CardioRun?.none, db)
    }
  }

  /// Cardio that was done without the app, on any machine or outside.
  @discardableResult
  public func logCardio(_ exercise: String, name: String, _ result: CardioResult, at end: Date) throws -> Session {
    try db.write { db in
      var session = Session(kind: .cardio, startedAt: end.addingTimeInterval(-Double(result.seconds)), dayName: name)
      session.endedAt = end
      try session.insert(db)
      var log = CardioLog(sessionId: session.id!, exerciseId: exercise, program: CardioProgram.free.rawValue, seconds: result.seconds,
                          distanceKm: result.distanceKm, peak: result.peak, effort: result.effort, loggedAt: end)
      try log.insert(db)
      return session
    }
  }

  public func setFavorite(_ favorite: Bool, _ exercise: String) throws {
    try db.write { db in var row = try self.profile(exercise, db); row.favorite = favorite; try row.save(db) }
  }
  public func favorites() throws -> Set<String> {
    try db.read { try String.fetchSet($0, sql: "SELECT exercise_id FROM exercise_profile WHERE favorite") }
  }
  /// The last exercises that were done, newest first.
  public func lastUsed(limit: Int) throws -> [String] {
    try db.read { try String.fetchAll($0, sql: """
      SELECT exercise_id FROM (SELECT exercise_id, logged_at FROM set_log UNION ALL SELECT exercise_id, logged_at FROM cardio_log)
      GROUP BY exercise_id ORDER BY max(logged_at) DESC LIMIT ?
      """, arguments: [limit]) }
  }

  @discardableResult
  public func log(_ body: BodyLog) throws -> BodyLog {
    try db.write { db in var row = body; try row.insert(db); return row }
  }

  /// The rules for one exercise of the open session. Ask again after every change of a set.
  public func suggestion(for exercise: SessionExercise, at now: Date) throws -> Suggestion {
    try db.read { db in
      let profile = try self.profile(exercise.exerciseId, db)
      let today: ExerciseContext.Today = switch exercise.mode {
      case .normal: .normal
      case .light: .lightWeek
      case .comeback: try self.today(exercise.exerciseId, now, db)
      }
      let context = ExerciseContext(profile: profile.load, target: SetTarget(sets: exercise.sets, min: exercise.min, max: exercise.max, unit: exercise.unit),
                                    history: try Self.history(exercise.exerciseId, limit: 12, db), isCalibrated: profile.calibratedAt != nil, today: today)
      let done = try SetLog.filter(Column("session_id") == exercise.sessionId && Column("exercise_id") == exercise.exerciseId)
        .order(Column("position")).fetchAll(db).map(\.logged)
      var result = context.nextSet(after: done)
      // The number of today is already lowered when the session starts.
      result.sets = exercise.sets
      return result
    }
  }
}

/// A session that is not over.
public struct OpenSession: Hashable, Sendable {
  public let session: Session
  public let exercises: [SessionExercise]
  public let sets: [SetLog]
  /// Only in a cardio session.
  public let cardio: CardioRun?

  init(_ session: Session, _ db: Database) throws {
    self.session = session
    cardio = session.kind == .cardio ? try Store.setting(.cardioRun, CardioRun.self, db) : nil
    exercises = try SessionExercise.filter(Column("session_id") == session.id).order(Column("position"), Column("id")).fetchAll(db)
    sets = try SetLog.filter(Column("session_id") == session.id).order(Column("position")).fetchAll(db)
  }

  public func working(_ exercise: SessionExercise) -> [SetLog] { sets.filter { $0.exerciseId == exercise.exerciseId && !$0.isWarmup } }
  /// The first exercise with sets left.
  public var current: SessionExercise? { exercises.first { !$0.skipped && working($0).count < $0.sets } }
  /// From 1.
  public var currentSet: Int? { current.map { working($0).count + 1 } }
  /// The exercise that was just completed, until the user goes on. It is read from what is stored, so it is also right after a restart.
  public var justFinished: SessionExercise? {
    guard session.restStartedAt != nil, let last = sets.last(where: { !$0.isWarmup }),
          let exercise = exercises.first(where: { $0.exerciseId == last.exerciseId }) else { return nil }
    return working(exercise).count >= exercise.sets ? exercise : nil
  }
  /// Propose a light set only before the very first one.
  public var mayWarmUp: Bool { sets.isEmpty }
  public var lastActivity: Date { sets.map(\.loggedAt).max() ?? cardio?.resumedAt ?? session.startedAt }
  /// Ask whether to end it at `lastActivity`.
  public func isForgotten(at now: Date) -> Bool { now.timeIntervalSince(lastActivity) > 4 * 3600 }
}
