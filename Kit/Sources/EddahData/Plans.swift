import EddahCore
import Foundation
import GRDB

/// A plan while it is edited. Nothing is stored until `save`.
public struct PlanDraft: Hashable, Sendable, Identifiable {
  public struct Day: Hashable, Sendable, Identifiable {
    public var day: PlanDay
    public var items: [PlanItem]
    public var id: Int { day.weekday }
  }
  public var plan: Plan
  public var id: String { plan.id }
  /// Sunday to Saturday.
  public var days: [Day]

  /// The first thing that is missing, or nil.
  public enum Problem: Hashable, Sendable { case noName, noTraining, emptyDay(weekday: Int) }
  public var problem: Problem? {
    if plan.name.trimmingCharacters(in: .whitespaces).isEmpty { return .noName }
    if days.allSatisfy({ $0.day.type == .rest }) { return .noTraining }
    return days.first { $0.day.type == .resistance && $0.items.isEmpty }.map { .emptyDay(weekday: $0.id) }
  }
}

/// What happened in a period, for the end of a cycle, a month or a year.
public struct Report: Hashable, Sendable {
  public struct Lift: Hashable, Sendable, Identifiable {
    public let exercise: String
    /// The heaviest set of the first and of the last session.
    public let first, last: Weight
    public let sessions: Int
    public var id: String { exercise }
  }
  public let trainingDays, resistanceSessions, sets, cardioSeconds: Int
  /// With weights in two sessions or more, the most trained first.
  public let lifts: [Lift]
}

extension Store {
  public static let ramadanPlan = "ramadan-home"

  // MARK: Editing

  public func draft(of plan: String) throws -> PlanDraft {
    try db.read { db in
      guard let row = try Plan.fetchOne(db, key: plan) else { throw Failure.notFound }
      let days = try PlanDay.filter(Column("plan_id") == plan).order(Column("weekday")).fetchAll(db)
      return PlanDraft(plan: row, days: try days.map { .init(day: $0, items: try Self.items(of: $0.id!, db)) })
    }
  }

  /// An empty one, or a copy of `plan`.
  public func newDraft(name: String, copying plan: String? = nil) throws -> PlanDraft {
    let id = "my-" + UUID().uuidString.prefix(8).lowercased()
    let position = try db.read { try Int.fetchOne($0, sql: "SELECT max(position) FROM plan") ?? -1 } + 1
    var draft = try plan.map { try self.draft(of: $0) } ?? PlanDraft(
      plan: Plan(id: id, name: name, status: "mine", weeks: 12, position: position),
      days: (1...7).map { .init(day: PlanDay(planId: id, weekday: $0, type: .rest), items: []) })
    draft.plan = Plan(id: id, name: name, status: "mine", weeks: draft.plan.weeks, position: position)
    for i in draft.days.indices { (draft.days[i].day.id, draft.days[i].day.planId) = (nil, id) }
    return draft
  }

  /// All or nothing. Sessions are not touched.
  public func save(_ draft: PlanDraft) throws {
    try db.write { db in
      var plan = draft.plan
      plan.name = plan.name.trimmingCharacters(in: .whitespaces)
      try plan.save(db)
      for source in draft.days {
        var day = source.day
        day.planId = plan.id
        if day.type == .rest { (day.name, day.cardioProgram, day.cardioMinutes) = (nil, nil, nil) }
        if day.type == .cardio { day.name = nil }
        try day.save(db)
        try PlanItem.filter(Column("plan_day_id") == day.id!).deleteAll(db)
        guard day.type == .resistance else { continue }
        for (position, item) in source.items.enumerated() {
          var row = item
          (row.id, row.planDayId, row.position) = (nil, day.id!, position)
          try row.insert(db)
        }
      }
    }
  }

  /// Not the one in use.
  public func delete(plan id: String) throws {
    try db.write { db in
      guard try Self.setting(.activePlan, String.self, db) != id, try Self.setting(.ramadan, Ramadan.self, db)?.plan != id else { throw Failure.planInUse }
      _ = try Plan.deleteOne(db, key: id)
    }
  }

  /// Uses another plan. Its cycle starts with its first session.
  public func activate(plan id: String) throws {
    try db.write { db in
      guard try Plan.exists(db, key: id) else { throw Failure.notFound }
      guard try Self.setting(.activePlan, String.self, db) != id else { return }
      try Self.set(.activePlan, id, db)
      try Self.set(.cycleStart, Date?.none, db)
      try Self.set(.lightWeek, Date?.none, db)
      // Chosen by hand, so there is nothing to go back to.
      if var mode = try Self.setting(.ramadan, Ramadan.self, db) { mode.plan = nil; try Self.set(.ramadan, mode, db) }
    }
  }

  // MARK: The cycle

  /// All weeks of the plan are over, and the user has not decided yet.
  public func cycleIsOver(at now: Date) throws -> Bool {
    try db.read { db in
      guard try Self.setting(.ramadan, Ramadan.self, db) == nil, let start = try Self.setting(.cycleStart, Date.self, db),
            let id = try Self.setting(.activePlan, String.self, db), let plan = try Plan.fetchOne(db, key: id) else { return false }
      let days = calendar.dateComponents([.day], from: weekStart(of: start), to: weekStart(of: now)).day ?? 0
      return days / 7 >= plan.weeks
    }
  }
  public func isLightWeek(at now: Date) throws -> Bool { try db.read { try self.isLightWeek(now, $0) } }
  func isLightWeek(_ now: Date, _ db: Database) throws -> Bool {
    try Self.setting(.lightWeek, Date.self, db).map { weekStart(of: $0) == weekStart(of: now) } ?? false
  }

  /// Starts again with the same plan, now or after a week with half of the sets.
  public func repeatCycle(lightWeekFirst: Bool, at now: Date) throws {
    try db.write { db in
      try Self.set(.lightWeek, lightWeekFirst ? now : nil, db)
      try Self.set(.cycleStart, lightWeekFirst ? calendar.date(byAdding: .day, value: 7, to: weekStart(of: now)) : now, db)
    }
  }

  public func report(from start: Date, to end: Date) throws -> Report {
    try db.read { db in
      let range: StatementArguments = ["start": start, "end": end]
      let within = "s.ended_at IS NOT NULL AND s.started_at >= :start AND s.started_at < :end"
      let lifted = try Date.fetchAll(db, sql: "SELECT s.started_at FROM session s WHERE \(within) AND EXISTS (SELECT 1 FROM set_log WHERE session_id = s.id AND NOT is_warmup)", arguments: range)
      let ran = try Date.fetchAll(db, sql: "SELECT s.started_at FROM session s WHERE \(within) AND EXISTS (SELECT 1 FROM cardio_log WHERE session_id = s.id)", arguments: range)
      let sets = try Int.fetchOne(db, sql: "SELECT count(*) FROM set_log l JOIN session s ON s.id = l.session_id WHERE \(within) AND NOT l.is_warmup", arguments: range) ?? 0
      let seconds = try Int.fetchOne(db, sql: "SELECT coalesce(sum(c.seconds), 0) FROM cardio_log c JOIN session s ON s.id = c.session_id WHERE \(within)", arguments: range) ?? 0
      // SQLite gives the other columns of the row with the maximum.
      let tops = try Row.fetchAll(db, sql: """
        SELECT l.exercise_id, l.weight, l.weight_unit, max(l.weight_kg) FROM set_log l JOIN session s ON s.id = l.session_id
        WHERE \(within) AND NOT l.is_warmup AND l.weight IS NOT NULL GROUP BY l.exercise_id, s.id ORDER BY s.started_at, s.id
        """, arguments: range)
      let lifts = Dictionary(grouping: tops) { $0["exercise_id"] as String }.compactMap { exercise, rows -> Report.Lift? in
        guard rows.count >= 2, let first = rows.first, let last = rows.last else { return nil }
        func weight(_ row: Row) -> Weight { Weight(row["weight"], WeightUnit(rawValue: row["weight_unit"]) ?? .kg) }
        return .init(exercise: exercise, first: weight(first), last: weight(last), sessions: rows.count)
      }
      return Report(trainingDays: Set((lifted + ran).map { calendar.startOfDay(for: $0) }).count, resistanceSessions: lifted.count, sets: sets,
                    cardioSeconds: seconds, lifts: lifts.sorted { ($1.sessions, $0.exercise) < ($0.sessions, $1.exercise) })
    }
  }

  // MARK: Ramadan

  /// The year, when it is time to propose it and the user did not say no.
  public func ramadanProposal(at now: Date) throws -> Int? {
    guard try setting(.ramadan, as: Ramadan.self) == nil, let year = Ramadan.proposedYear(at: now, timeZone: calendar.timeZone) else { return nil }
    return try setting(.ramadanDeclined, as: Int.self) == year ? nil : year
  }

  public func startRamadan(_ choice: Ramadan.Choice, at now: Date) throws {
    try db.write { db in
      guard try Self.setting(.ramadan, Ramadan.self, db) == nil else { return }
      let plan = try Self.setting(.activePlan, String.self, db)
      if choice == .home {
        guard try Plan.exists(db, key: Self.ramadanPlan) else { throw Failure.notFound }
        try Self.set(.activePlan, Self.ramadanPlan, db)
      }
      try Self.set(.ramadan, Ramadan(choice: choice, start: now, plan: plan), db)
    }
  }

  /// Back to the plan from before, which goes on in the same week, and to a gradual comeback.
  public func endRamadan(at now: Date) throws {
    try db.write { db in
      guard var mode = try Self.setting(.ramadan, Ramadan.self, db) else { return }
      if let plan = mode.plan, try Plan.exists(db, key: plan) {
        try Self.set(.activePlan, plan, db)
        if let start = try Self.setting(.cycleStart, Date.self, db) {
          let days = calendar.dateComponents([.day], from: weekStart(of: mode.start), to: weekStart(of: now)).day ?? 0
          try Self.set(.cycleStart, calendar.date(byAdding: .day, value: days, to: start), db)
        }
      }
      (mode.end, mode.plan) = (now, nil)
      try Self.set(.ramadanPast, (try Self.setting(.ramadanPast, [Ramadan].self, db) ?? []) + [mode], db)
      try Self.set(.ramadan, Ramadan?.none, db)
      try Self.set(.afterRamadan, true, db)
    }
  }

  /// Also the one that is on now.
  public func ramadans() throws -> [Ramadan] { try (setting(.ramadanPast) ?? []) + [setting(.ramadan)].compactMap { $0 } }

  // MARK: After a break

  /// What to offer, until the user answers or trains. Nothing during Ramadan.
  public func comebackOffer(at now: Date) throws -> Comeback? {
    try db.read { db in
      guard try Self.setting(.ramadan, Ramadan.self, db) == nil, let last = try Self.lastResistanceSession(db) else { return nil }
      let after = try Self.setting(.afterRamadan, Bool.self, db) ?? false
      if !after {
        if let accepted = try Self.setting(.comeback, Comeback.self, db), accepted.start > last { return nil }
        if try Self.setting(.comebackDeclined, Date.self, db) == last { return nil }
      }
      return Comeback.needed(lastSession: last, today: now, afterRamadan: after, calendar: calendar)
    }
  }

  /// nil is the full weight.
  public func answer(comeback: Comeback?) throws {
    try db.write { db in
      try Self.set(.comeback, comeback, db)
      try Self.set(.comebackDeclined, comeback == nil ? try Self.lastResistanceSession(db) : nil, db)
      try Self.set(.afterRamadan, Bool?.none, db)
    }
  }
}
