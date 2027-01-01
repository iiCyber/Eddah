import EddahCore
@testable import EddahData
import Foundation
import Testing

@Suite struct ProgressTests {
  /// One exercise, one session for each entry.
  private func store(_ exercise: String, _ sessions: [[LoggedSet]], calibrated: Int?) throws -> Store {
    let store = try makeStore()
    var day = try store.items(of: store.day(1))
    day = [PlanItem(planDayId: 0, position: 0, exerciseId: exercise, target: SetTarget(sets: 3, min: 8, max: 12), restSeconds: 60)]
    try store.setItems(day, of: store.day(1))
    for (i, sets) in sessions.enumerated() {
      try store.start(day: store.day(1), at: after(days: i * 2))
      for (j, set) in sets.enumerated() { try store.log(set, for: store.openSession()!.exercises[0].id!, at: after(days: i * 2, minutes: Double(j + 1))) }
      try store.finish(at: after(days: i * 2, minutes: 30))
    }
    var profile = try store.profile(of: exercise)
    profile.calibratedAt = calibrated.map { after(days: $0 * 2, minutes: 30) }
    try store.save(profile)
    return store
  }
  private func set(_ weight: Double?, _ amount: Int, warmup: Bool = false) -> LoggedSet {
    LoggedSet(weight.map { Weight($0) }, amount, .right, isWarmup: warmup)
  }

  @Test func theHeaviestSetOfEachSessionIsDrawn() throws {
    let store = try store("machine-hack-squat", [[set(80, 5, warmup: true), set(40, 12), set(45, 8), set(45, 9)], [set(50, 8)]], calibrated: nil)
    let progress = try store.progress(of: "machine-hack-squat")
    #expect(progress.measure == .weight && progress.points.map(progress.value) == [45, 50] && progress.points[0].amount == 9)
    // No records before the calibration is over.
    #expect(!progress.isCalibrated && progress.heaviest == nil && progress.mostReps == nil)
    #expect(try store.trainedExercises() == ["machine-hack-squat"])
  }

  @Test func recordsOnlyCountAfterTheCalibration() throws {
    // 0 and 1 are the calibration. 2: more reps with 45. 3: a new weight. 4: nothing. 5: a weight in between is not a record.
    let store = try store("machine-hack-squat", [[set(40, 10)], [set(45, 9)], [set(45, 10), set(45, 11)], [set(50, 8), set(45, 12)], [set(50, 8)], [set(47.5, 12)]], calibrated: 1)
    let records = try store.records(from: sunday, to: after(days: 60))
    #expect(records.map(\.kind) == [.mostReps, .heaviest])
    #expect(records.map(\.amount) == [11, 8] && records[1].weight == Weight(50))
    #expect(try store.records(from: after(days: 5), to: after(days: 60)).count == 1)
    let progress = try store.progress(of: "machine-hack-squat")
    #expect(progress.heaviest == records[1] && progress.mostReps == records[0])
  }

  @Test func lessHelpIsBetter() throws {
    let store = try store("machine-assisted-pull-up", [[set(40, 8)], [set(40, 8)], [set(35, 8), set(40, 8)], [set(45, 8)]], calibrated: 1)
    let progress = try store.progress(of: "machine-assisted-pull-up")
    #expect(progress.lessIsBetter && progress.points.map(progress.value) == [40, 40, 35, 45])
    #expect(try store.records(from: sunday, to: after(days: 60)).map(\.weight) == [Weight(35)])
  }

  @Test func withoutAWeightTheRepsCount() throws {
    let store = try store("push-up", [[set(nil, 10), set(nil, 12)], [set(nil, 12)], [set(nil, 15)]], calibrated: nil)
    let progress = try store.progress(of: "push-up")
    #expect(progress.measure == .amount(.reps) && progress.points.map(progress.value) == [12, 12, 15])
    #expect(progress.mostReps?.amount == 15 && progress.heaviest == nil)
  }

  @Test func cardioByWeek() throws {
    let store = try makeStore()
    try store.logCardio("treadmill-run", name: "سير", CardioResult(seconds: 1800), at: after(days: -8))
    try store.logCardio("treadmill-run", name: "سير", CardioResult(seconds: 1200), at: after(minutes: 60))
    try store.logCardio("elliptical", name: "إلبتكال", CardioResult(seconds: 600), at: after(days: 6))
    let weeks = try store.cardioWeeks(6, at: after(days: 3))
    #expect(weeks.map(\.minutes) == [0, 0, 0, 30, 0, 30] && weeks.count == 6)
  }

  @Test func aMonth() throws {
    let store = try makeStore()
    try store.train(1, at: sunday)
    try store.logCardio("elliptical", name: "إلبتكال", CardioResult(seconds: 600), at: after(minutes: 90))
    try store.train(3, at: after(days: 2))
    for (day, weight) in [(-10, 80.0), (-9, 81), (1, 80), (21, 79), (22, 78)] { try store.log(BodyLog(loggedAt: after(days: day), weightKg: weight)) }
    let month = try store.month(of: sunday)
    #expect(month.trainingDays == 2 && !month.hasRamadan && month.records.isEmpty)
    // From the average before the month to the last week of it.
    #expect(month.bodyChange == 78.5 - 80.5)
    #expect(try store.bodyWeeks().map(\.kilograms) == [80.5, 80, 78.5])
    #expect(try store.month(of: after(days: -10)).bodyChange == nil)
    try store.startRamadan(.pause, at: after(days: 40))
    #expect(try store.month(of: after(days: 41)).hasRamadan && !store.month(of: sunday).hasRamadan)
    try store.deleteBodyLog(store.bodyLogs()[0].id!)
    #expect(try store.bodyLogs().count == 4 && store.bodyLogs()[0].weightKg == 79)
  }

  /// docs/SPEC.md section 14: about 260 sessions, and the screens stay fast.
  @Test func aWholeYear() throws {
    let store = try makeStore()
    for week in 0..<52 {
      for (offset, weekday) in [(0, 1), (2, 3), (4, 5)] { try store.train(weekday, at: after(days: week * 7 + offset), weight: 40 + Double(week / 4) * 2.5) }
      for offset in [1, 3] { try store.logCardio("elliptical", name: "إلبتكال", CardioResult(seconds: 2400), at: after(days: week * 7 + offset)) }
      try store.log(BodyLog(loggedAt: after(days: week * 7), weightKg: 80 - Double(week) / 20))
    }
    let now = after(days: 355), clock = ContinuousClock()
    var progress: ExerciseProgress?, month: MonthSummary?
    let time = try clock.measure {
      _ = try store.week(at: now)
      _ = try store.trainedExercises()
      progress = try store.progress(of: "machine-hack-squat")
      _ = try store.cardioWeeks(6, at: now)
      month = try store.month(of: now)
      _ = try store.bodyWeeks()
      _ = try store.report(from: sunday, to: now)
      _ = try store.backup(at: now).encoded()
    }
    #expect(progress!.points.count >= 52 && month!.trainingDays > 15)
    #expect(try store.db.read { try Session.fetchCount($0) } == 260)
    print("A year: \(time)")
    #expect(time < .seconds(3))
  }
}
