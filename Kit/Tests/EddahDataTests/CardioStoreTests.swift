import EddahCore
@testable import EddahData
import Foundation
import Testing

@Suite struct CardioStoreTests {
  @Test func aRunSurvivesARestart() throws {
    let path = try temporaryFolder().appendingPathComponent("db.sqlite").path
    var run = steady(.intervals, at: sunday)
    do {
      let store = try makeStore(path)
      try store.startCardio(run, name: "فترات", day: store.day(2), at: sunday)
      run.skip(at: after(minutes: 2))
      try store.update(run)
    }
    let store = try makeStore(path), open = try store.openSession()!
    #expect(open.cardio == run && open.session.weekday == 2 && open.current == nil)
    #expect(open.cardio?.current(at: after(minutes: 2.5))?.index == 1)
    #expect(!open.isForgotten(at: after(minutes: 200)) && open.isForgotten(at: after(minutes: 300)))

    try store.finishCardio(CardioResult(seconds: 1900), at: after(minutes: 40))
    #expect(try store.openSession() == nil && store.setting(.cardioRun, as: CardioRun.self) == nil)
    #expect(throws: Store.Failure.noOpenSession) { try store.update(run) }
    #expect(throws: Store.Failure.noOpenSession) { try store.finishCardio(CardioResult(seconds: 1), at: sunday) }
  }

  @Test func cardioAfterTheWeightsFillsTheSmallCircle() throws {
    let store = try makeStore()
    try store.train(1, at: sunday)
    try store.startCardio(steady(.light, at: after(minutes: 90)), day: store.day(1), at: after(minutes: 90))
    let session = try store.finishCardio(CardioResult(seconds: 900), at: after(minutes: 105))
    let day = try store.week(at: after(minutes: 110))[0]
    #expect(day.lifted && day.ranCardio && day.cardioSession == session.id && day.session != session.id)
    #expect(try store.history(of: "machine-hack-squat").count == 1)
  }

  @Test func onlyTheSameMachineAndProgramIsCompared() throws {
    let store = try makeStore()
    func run(_ program: CardioProgram, _ machine: CardioMachine, day: Int, km: Double?) throws -> CardioSummary {
      try store.startCardio(steady(program, on: machine, at: after(days: day)), at: after(days: day))
      let session = try store.finishCardio(CardioResult(seconds: 1200, distanceKm: km), at: after(days: day, minutes: 20))
      return try store.cardioSummary(of: session.id!)
    }
    #expect(try run(.steady, .treadmill, day: -1, km: 3).previous == nil)
    #expect(try run(.climb, .treadmill, day: 0, km: 2).previous == nil)
    #expect(try run(.steady, .elliptical, day: 1, km: 5).previous == nil)
    let last = try run(.steady, .treadmill, day: 2, km: 3.5)
    // Saturday was another week.
    #expect(last.previous?.distanceKm == 3 && last.secondsThisWeek == 3600)
  }

  @Test func cancelLeavesNothing() throws {
    let store = try makeStore(), before = try store.content()
    try store.startCardio(steady(.free, at: sunday), at: sunday)
    try store.cancelCardio()
    #expect(try store.content() == before)
  }
}
