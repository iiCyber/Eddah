import EddahCore
@testable import EddahData
import Foundation
import GRDB
import Testing

@Suite struct ContentTests {
  @Test func plansAreComplete() throws {
    let store = try makeStore()
    #expect(try store.plans().map(\.id) == ["full-body", "upper-lower", "legs-push-pull", "ramadan-home"])
    #expect(try store.setting(.activePlan, as: String.self) == "full-body")
    for plan in try store.plans() { #expect(try store.days(of: plan.id).count == 7) }
    let first = try store.items(of: store.day(1))
    #expect(first.count == 7 && first[0].exerciseId == "machine-hack-squat" && first[0].target == SetTarget(sets: 4, min: 8, max: 12) && first[0].restSeconds == 120)
    #expect(try store.days(of: "full-body")[1].cardioProgram == "intervals")
  }

  @Test func plansAreOnlyAddedOnce() throws {
    let store = try makeStore()
    try store.delete(plan: "upper-lower")
    try store.addPlans(from: contentFile("plans.json"))
    #expect(try store.plans().count == 3)
  }

  @Test func everyExerciseHasALoadType() throws {
    struct Texts: Decodable { struct Text: Decodable { let name: String }; let exercises: [String: Text] }
    let texts = try JSONDecoder().decode(Texts.self, from: contentFile("exercises-ar.json")).exercises
    #expect(Set(loadTypes.keys) == Set(texts.keys) && texts.count == 684)
  }
}

@Suite struct LibraryTests {
  @Test func favoritesAndLastUsed() throws {
    let store = try makeStore()
    #expect(try store.favorites().isEmpty && store.lastUsed(limit: 5).isEmpty)
    try store.setFavorite(true, "pull-ups")
    try store.setFavorite(true, "push-up")
    try store.setFavorite(false, "push-up")
    #expect(try store.favorites() == ["pull-ups"])
    // Liking an exercise does not change how its weight works.
    #expect(try store.profile(of: "pull-ups").load.type == .bodyweight)
    try store.start(day: store.day(1), at: sunday)
    try store.log(LoggedSet(Weight(50), 10), for: store.openSession()!.current!.id!, at: after(minutes: 3))
    try store.logCardio("assault-bike", name: "أسولت بايك", CardioResult(seconds: 1200, effort: .talk), at: after(minutes: 50))
    #expect(try store.lastUsed(limit: 5) == ["assault-bike", "machine-hack-squat"])
    #expect(try store.lastUsed(limit: 1) == ["assault-bike"])
  }

  @Test func cardioAfterwardsCountsForTheWeek() throws {
    let store = try makeStore()
    // Also while a session is open.
    try store.start(day: store.day(1), at: sunday)
    let session = try store.logCardio("freestyle-swim", name: "سباحة حرة", CardioResult(seconds: 1800, distanceKm: 1), at: after(minutes: 60))
    let summary = try store.cardioSummary(of: session.id!)
    #expect(summary.secondsThisWeek == 1800 && summary.log.exerciseId == "freestyle-swim" && summary.session.planId == nil)
    #expect(session.startedAt == after(minutes: 30))
    #expect(try store.openSession()?.session.kind == .resistance)
  }
}

@Suite struct SessionTests {
  @Test func aSetIsOnTheDiskAtOnce() throws {
    let folder = try temporaryFolder(), path = folder.appendingPathComponent("db.sqlite").path
    let store = try makeStore(path)
    #expect(try store.db.read { try Int.fetchOne($0, sql: "PRAGMA synchronous") } == 2)
    try store.start(day: store.day(1), at: sunday)
    for minute in 1...5 {
      let open = try store.openSession()!
      try store.log(LoggedSet(Weight(50), 10), for: open.current!.id!, at: after(minutes: Double(minute)))
    }
    // What a killed app leaves behind: the files as they are now, without closing anything.
    let copy = try temporaryFolder()
    for end in ["", "-wal"] { try FileManager.default.copyItem(atPath: path + end, toPath: copy.appendingPathComponent("db.sqlite").path + end) }
    let later = try makeStore(copy.appendingPathComponent("db.sqlite").path), open = try later.openSession()
    #expect(open == (try store.openSession()))
    #expect(open?.sets.count == 5)
    #expect(open?.current?.exerciseId == "machine-chest-press" && open?.currentSet == 2)
    #expect(open?.session.restEnds == after(minutes: 7))
  }

  @Test func restAndForgottenSessions() throws {
    let store = try makeStore()
    try store.start(day: store.day(1), at: sunday)
    let exercise = try store.openSession()!.current!.id!
    try store.log(LoggedSet(Weight(25), 10, nil, isWarmup: true), for: exercise, at: after(minutes: 1))
    #expect(try store.openSession()?.session.restEnds == nil && store.openSession()?.currentSet == 1)
    try store.log(LoggedSet(Weight(50), 10), for: exercise, at: after(minutes: 2))
    try store.extendRest(by: 30)
    #expect(try store.openSession()?.session.restEnds == after(minutes: 4.5))
    try store.endRest()
    let open = try store.openSession()!
    #expect(open.session.restEnds == nil && open.lastActivity == after(minutes: 2))
    #expect(!open.isForgotten(at: after(minutes: 242)) && open.isForgotten(at: after(minutes: 243)))
  }

  @Test func onlyOneSessionIsOpen() throws {
    let store = try makeStore()
    try store.start(day: store.day(1), at: sunday)
    #expect(throws: Store.Failure.sessionIsOpen) { try store.startCardio(steady(at: sunday), at: sunday) }
    try store.finish(at: after(minutes: 1))
    #expect(try store.openSession() == nil)
    #expect(try store.db.read { try Session.fetchCount($0) } == 0)  // nothing was done
    #expect(throws: Store.Failure.noOpenSession) { try store.finish(at: sunday) }
  }

  @Test func postponeSkipAndFinishEarly() throws {
    let store = try makeStore()
    try store.start(day: store.day(1), at: sunday)
    let first = try store.openSession()!.current!
    try store.postpone(first.id!)
    #expect(try store.openSession()?.exercises.last?.exerciseId == first.exerciseId)
    let second = try store.openSession()!.current!
    try store.skip(second.id!)
    #expect(try store.openSession()?.current?.exerciseId == "lat-pulldown")
    try store.log(LoggedSet(Weight(60, .lb), 10), for: store.openSession()!.current!.id!, at: after(minutes: 5))
    try store.finish(at: after(minutes: 6))
    #expect(try store.history(of: "lat-pulldown").first?.sets == [LoggedSet(Weight(60, .lb), 10)])
    #expect(try store.history(of: "lat-pulldown").first?.plannedSets == 4)
  }

  @Test func changingASetChangesTheSuggestion() throws {
    let store = try makeStore()
    try store.start(day: store.day(1), at: sunday)
    let exercise = try store.openSession()!.current!
    #expect(try store.suggestion(for: exercise, at: sunday).reason == .firstTime)
    var set = try store.log(LoggedSet(Weight(50), 10, .easy), for: exercise.id!, at: sunday)
    #expect(try store.suggestion(for: exercise, at: sunday).weight == Weight(55))
    set.feel = .hard
    set.load = Weight(100, .lb)
    try store.update(set)
    #expect(try store.openSession()?.sets.first?.weightKg == 45.359237)
    #expect(try store.suggestion(for: exercise, at: sunday).weight == Weight(40))
    try store.deleteSet(set.id!)
    #expect(try store.suggestion(for: exercise, at: sunday).reason == .firstTime)
  }

  @Test func replaceTodayKeepsTheSetsWhereTheyWere() throws {
    let store = try makeStore()
    try store.start(day: store.day(1), at: sunday)
    let hack = try store.openSession()!.current!
    try store.log(LoggedSet(Weight(50), 10), for: hack.id!, at: after(minutes: 1))
    try store.replace(hack.id!, with: "machine-leg-press", at: after(minutes: 2))
    let press = try store.openSession()!.current!
    #expect(press.exerciseId == "machine-leg-press" && press.originalExerciseId == "machine-hack-squat" && press.sets == 3)
    try store.log(LoggedSet(Weight(80), 10), for: press.id!, at: after(minutes: 3))
    // And back to the original.
    try store.replace(press.id!, with: "machine-hack-squat", at: after(minutes: 4))
    #expect(try store.openSession()?.current?.id == hack.id)
    try store.finish(at: after(minutes: 5))
    #expect(try store.history(of: "machine-hack-squat").first?.sets.count == 1)
    #expect(try store.history(of: "machine-leg-press").first?.sets.count == 1)
    #expect(try store.items(of: store.day(1))[0].exerciseId == "machine-hack-squat")
  }

  @Test func replaceAlwaysChangesThePlanAndCanGoBack() throws {
    let store = try makeStore()
    func inPlan() throws -> [String] { try [1, 5].map { try store.items(of: store.day($0))[0].exerciseId } }
    try store.start(day: store.day(1), at: sunday)
    try store.replace(store.openSession()!.current!.id!, with: "machine-leg-press", name: "ليق برس", always: true, at: sunday)
    #expect(try inPlan() == ["machine-leg-press", "machine-leg-press"])
    #expect(try store.items(of: store.day(1))[0].originalExerciseId == "machine-hack-squat")
    try store.replace(store.openSession()!.current!.id!, with: "machine-hack-squat", always: true, at: sunday)
    #expect(try inPlan() == ["machine-hack-squat", "machine-hack-squat"])
    #expect(try store.items(of: store.day(1))[0].originalExerciseId == nil)
    #expect(try store.openSession()?.exercises.count == 7)
  }

  /// Rule 1: history belongs to the exercise.
  @Test func plansNeverChangeHistory() throws {
    let store = try makeStore()
    try store.train(1, at: sunday)
    func past() throws -> [BackupFile.Table?] { let all = try store.content(); return ["session", "session_exercise", "set_log"].map { all[$0] } }
    let before = try past(), history = try store.history(of: "machine-hack-squat")
    var items = try store.items(of: store.day(1))
    items[0].sets = 2
    items.removeLast(3)
    try store.setItems(items.reversed(), of: store.day(1))
    #expect(try past() == before)
    // The same exercise in another plan goes on from here.
    #expect(throws: Store.Failure.planInUse) { try store.delete(plan: "full-body") }
    try store.activate(plan: "upper-lower")
    try store.delete(plan: "full-body")
    #expect(try past() == before && store.history(of: "machine-hack-squat") == history && history[0].sets.count == 4)
  }

  @Test func calibrationEndsAfterTwoWeeks() throws {
    let store = try makeStore()
    for week in 0..<2 {
      #expect(try store.profile(of: "machine-hack-squat").calibratedAt == nil)
      try store.train(1, at: after(days: week * 7))
      #expect(try store.profile(of: "machine-hack-squat").calibratedAt == nil)
      try store.train(5, at: after(days: week * 7 + 4))
    }
    // Twice a week, and once a week.
    #expect(try store.profile(of: "machine-hack-squat").calibratedAt != nil)
    #expect(try store.profile(of: "machine-chest-press").calibratedAt != nil)
    #expect(try store.profile(of: "front-plank-on-elbows").calibratedAt == nil)
  }

  @Test func comebackAfterAMonth() throws {
    let store = try makeStore()
    for day in [0, 4, 7, 11] { try store.train(day % 7 == 0 ? 1 : 5, at: after(days: day)) }
    #expect(try store.comebackOffer(at: after(days: 18)) == nil)
    let back = after(days: 42), offer = try store.comebackOffer(at: back)
    #expect(offer?.kind == .long)
    try store.answer(comeback: offer)
    try store.start(day: store.day(1), at: back)
    let hack = try store.openSession()!.current!, first = try store.suggestion(for: hack, at: back)
    #expect(hack.mode == .comeback && hack.sets == 3 && first.weight == Weight(40) && first.sets == 3)
  }

  @Test func lightWeekHasHalfOfTheSets() throws {
    let store = try makeStore()
    try store.set(.lightWeek, to: sunday)
    try store.start(day: store.day(1), at: sunday)
    #expect(try store.openSession()?.exercises.map(\.sets) == [2, 2, 2, 2, 2, 2, 1])
  }

  @Test func aYearIsStillFast() throws {
    let store = try makeStore(temporaryFolder().appendingPathComponent("db.sqlite").path)
    let days = [(0, 1), (2, 3), (4, 5)]
    for week in 0..<87 { for (offset, weekday) in days { try store.train(weekday, at: after(days: week * 7 + offset)) } }
    #expect(try store.db.read { try Session.fetchCount($0) } == 261)
    // The best of three: the computers of GitHub are sometimes busy with something else.
    func time(_ body: () throws -> Void) rethrows -> Duration { try (0..<3).map { _ in try ContinuousClock().measure(body) }.min()! }
    try store.start(day: store.day(1), at: after(days: 700))
    let exercise = try store.openSession()!.current!
    let suggestion = try time { _ = try store.suggestion(for: exercise, at: after(days: 700)) }
    var sessions = 0
    let history = try time { sessions = try store.history(of: "machine-hack-squat").count }
    #expect(sessions == 174)
    var size = 0
    let backup = try time { size = try store.backup(at: sunday).encoded().count }
    print("a year: suggestion \(suggestion), history \(history), backup \(backup), \(size / 1024) KB")
    #expect(suggestion < .milliseconds(100) && history < .milliseconds(500) && backup < .seconds(3))
  }
}
