import EddahCore
@testable import EddahData
import Foundation
import Testing

@Suite struct PlanTests {
  @Test func aPlanOfTheUser() throws {
    let store = try makeStore()
    var draft = try store.newDraft(name: " جدولي ")
    #expect(draft.problem == .noTraining && draft.days.map(\.id) == Array(1...7))
    draft.days[0].day.type = .resistance
    #expect(draft.problem == .emptyDay(weekday: 1))
    draft.days[0].items = try store.items(of: store.day(3)).reversed()
    draft.days[2].day.type = .cardio
    (draft.days[2].day.cardioProgram, draft.days[2].day.cardioMinutes) = ("climb", 24)
    #expect(draft.problem == nil)
    try store.save(draft)
    let stored = try store.draft(of: draft.plan.id)
    #expect(stored.plan.name == "جدولي" && stored.days[0].items.map(\.exerciseId) == draft.days[0].items.map(\.exerciseId) && stored.days[0].items.map(\.position) == Array(0..<7))
    #expect(try store.plans().last?.id == draft.plan.id)
    // Saving twice changes nothing but the numbers of the rows.
    try store.save(stored)
    #expect(try store.draft(of: draft.plan.id).days.map(\.day) == stored.days.map(\.day))

    try store.activate(plan: draft.plan.id)
    #expect(try store.week(at: sunday).map(\.plan.type) == [.resistance, .rest, .cardio, .rest, .rest, .rest, .rest])
    var rest = stored
    rest.days[0].day.type = .rest
    try store.save(rest)
    #expect(try store.items(of: rest.days[0].day.id!).isEmpty)
  }

  @Test func aCopyIsItsOwnPlan() throws {
    let store = try makeStore()
    var copy = try store.newDraft(name: "نسخة", copying: "full-body")
    copy.days[0].items.removeAll { $0.exerciseId != "machine-hack-squat" }
    try store.save(copy)
    #expect(try store.items(of: store.day(1)).count == 7 && store.items(of: store.day(1, of: copy.plan.id)).count == 1)
    #expect(try store.draft(of: copy.plan.id).days[1].day.cardioProgram == "intervals")
  }

  /// The week that is running keeps what was done, whatever is edited.
  @Test func editingDoesNotTouchSessions() throws {
    let store = try makeStore()
    try store.train(1, at: sunday)
    try store.start(day: store.day(3), at: after(days: 2))
    let open = try store.openSession()
    var draft = try store.draft(of: "full-body")
    draft.days[0].items.removeAll()
    draft.days[0].day.type = .rest
    draft.days[2].items.removeFirst(4)
    try store.save(draft)
    #expect(try store.openSession() == open && store.history(of: "machine-hack-squat").count == 1)
  }

  @Test func cyclesEndAndStartAgain() throws {
    let store = try makeStore()
    try store.train(1, at: sunday)
    #expect(try !store.cycleIsOver(at: after(days: 83)) && store.cycleIsOver(at: after(days: 84)))
    // A light week first.
    let now = after(days: 85)
    try store.repeatCycle(lightWeekFirst: true, at: now)
    #expect(try store.isLightWeek(at: now) && !store.cycleIsOver(at: now) && store.cycle(at: now)?.week == 1)
    try store.start(day: store.day(3), at: now)
    #expect(try store.openSession()!.exercises.allSatisfy { $0.mode == .light })
    try store.log(LoggedSet(Weight(20), 10), for: store.openSession()!.current!.id!, at: now)
    try store.finish(at: now)
    #expect(try !store.isLightWeek(at: after(days: 91)) && store.cycle(at: after(days: 91))?.week == 1 && store.cycle(at: after(days: 98))?.week == 2)
    try store.activate(plan: "upper-lower")
    #expect(try store.cycle(at: after(days: 98))?.week == 1 && !store.cycleIsOver(at: after(days: 400)))
  }

  @Test func reportsOnlyCountThePeriod() throws {
    let store = try makeStore()
    try store.train(1, at: after(days: -7), weight: 200)
    try store.train(1, at: sunday, weight: 50)
    try store.startCardio(steady(.light, at: after(minutes: 90)), at: after(minutes: 90))
    try store.finishCardio(CardioResult(seconds: 900), at: after(minutes: 105))
    try store.train(5, at: after(days: 4), weight: 60)
    let report = try store.report(from: sunday, to: after(days: 7))
    #expect(report.trainingDays == 2 && report.resistanceSessions == 2 && report.cardioSeconds == 900 && report.sets == 46)
    #expect(report.lifts.map(\.exercise) == ["machine-hack-squat"])
    #expect(report.lifts[0].first == Weight(50) && report.lifts[0].last == Weight(60))
    #expect(try store.report(from: after(days: 30), to: after(days: 60)).lifts.isEmpty)
  }

  // MARK: After a break

  @Test func comebackIsAskedOnce() throws {
    let store = try makeStore()
    try store.train(1, at: sunday)
    #expect(try store.comebackOffer(at: after(days: 9)) == nil)
    let offer = try store.comebackOffer(at: after(days: 12))
    #expect(offer?.kind == .short)
    // The full weight.
    try store.answer(comeback: nil)
    #expect(try store.comebackOffer(at: after(days: 13)) == nil)
    try store.train(1, at: after(days: 14))
    #expect(try store.comebackOffer(at: after(days: 15)) == nil)
    // The next break is a new question. Accepted on day 50, but the training starts on day 60.
    let long = try store.comebackOffer(at: after(days: 50))
    #expect(long?.kind == .long)
    try store.answer(comeback: long)
    #expect(try store.comebackOffer(at: after(days: 60)) == nil)
    try store.start(day: store.day(1), at: after(days: 60))
    #expect(try store.openSession()!.current!.mode == .comeback && store.openSession()!.current!.sets == 3)
  }

  @Test func ramadanAtHomeAndBack() throws {
    let store = try makeStore()
    try store.train(1, at: after(days: 21))
    // Ramadan 1448 starts on 8 February 2027.
    #expect(try store.ramadanProposal(at: after(days: 21)) == nil)
    let soon = after(days: 30), back = after(days: 65)
    #expect(try store.ramadanProposal(at: soon) == 1448)
    try store.startRamadan(.home, at: soon)
    #expect(try store.setting(.activePlan, as: String.self) == Store.ramadanPlan && store.ramadanProposal(at: soon) == nil)
    try store.train(1, of: Store.ramadanPlan, at: after(days: 35))
    // Days without training are not a break.
    #expect(try store.comebackOffer(at: after(days: 60)) == nil && !store.cycleIsOver(at: after(days: 200)))
    try store.endRamadan(at: back)
    #expect(try store.setting(.activePlan, as: String.self) == "full-body" && store.cycle(at: back)?.week == 2)
    #expect(try store.ramadans().count == 1 && store.ramadans()[0].contains(after(days: 40), now: back) && !store.ramadans()[0].contains(after(days: 70), now: back))
    let offer = try store.comebackOffer(at: back)
    #expect(offer?.kind == .long)
    try store.answer(comeback: offer)
    #expect(try store.comebackOffer(at: back) == nil)
  }

  @Test func ramadanWithoutTraining() throws {
    let store = try makeStore()
    try store.train(1, at: sunday)
    try store.startRamadan(.pause, at: after(days: 35))
    #expect(try store.setting(.activePlan, as: String.self) == "full-body" && store.comebackOffer(at: after(days: 40)) == nil)
    #expect(throws: Store.Failure.planInUse) { try store.delete(plan: "full-body") }
    try store.endRamadan(at: after(days: 66))
    #expect(try store.comebackOffer(at: after(days: 66))?.kind == .long)
    // The full weight is also an answer.
    try store.answer(comeback: nil)
    #expect(try store.comebackOffer(at: after(days: 66)) == nil)
  }

  @Test func theProposalFollowsUmmAlQura() {
    func year(_ days: Int) -> Int? { Ramadan.proposedYear(at: after(days: days), timeZone: riyadh.timeZone) }
    // 8 February is day 36.
    #expect(year(28) == nil && year(29) == 1448 && year(36) == 1448 && year(64) == 1448 && year(68) == nil)
  }
}
