import EddahCore
import Foundation
import Testing

private func day(_ n: Int) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + Double(n) * 86_400) }

private func session(_ n: Int, _ weight: Double?, _ reps: [Int], _ feel: Feel = .right, mode: SessionMode = .normal,
                     planned: Int? = nil, unit: WeightUnit = .kg) -> PastSession {
  PastSession(date: day(n), mode: mode, plannedSets: planned ?? reps.count,
              sets: reps.map { LoggedSet(weight.map { Weight($0, unit) }, $0, feel) })
}

private func context(_ type: LoadType = .plates, unit: WeightUnit = .kg, _ history: [PastSession] = [], calibrated: Bool = true,
                     today: ExerciseContext.Today = .normal, target: SetTarget = SetTarget(sets: 4, min: 8, max: 12)) -> ExerciseContext {
  ExerciseContext(profile: .standard(type, unit: unit), target: target, history: history, isCalibrated: calibrated, today: today)
}

@Suite struct CalibrationTests {
  /// Every row of the table in section 5.2.
  @Test(arguments: [
    (Feel.easy, 8, 55.0, Reason.calibrationEasy), (.easy, 12, 55, .calibrationEasy),
    (.right, 8, 50, .calibrationRight), (.hard, 9, 45, .calibrationHard),
    (.right, 7, 45, .belowMinimum(8)), (.hard, 7, 45, .belowMinimum(8)),
    (.easy, 7, 45, .belowMinimum(8)),  // the reps count more than the button
  ])
  func table(feel: Feel, reps: Int, weight: Double, reason: Reason) {
    let next = context(calibrated: false).nextSet(after: [LoggedSet(Weight(50), reps, feel)])
    #expect(next.weight == Weight(weight) && next.reason == reason)
  }

  @Test func continuesInTheNextSession() {
    #expect(context(.plates, [session(0, 50, [10, 10, 10, 10], .easy)], calibrated: false).firstSet().weight == Weight(55))
    #expect(context(.plates, [session(0, 50, [10, 10, 10, 6])], calibrated: false).firstSet().weight == Weight(45))
  }

  @Test func firstTimeAsksForAWeight() {
    let first = context(calibrated: false).firstSet()
    #expect(first.weight == nil && first.reason == .firstTime && first.prefill == 8 && first.sets == 4)
    #expect(context(.bodyweight, calibrated: false).firstSet().reason == .firstTimeWithoutWeight)
  }

  @Test func endsOfTheMachine() {
    var c = context(.dumbbell, calibrated: false)
    c.profile.scale = .list([10, 12])
    let easy = c.nextSet(after: [LoggedSet(Weight(12), 12, .easy)]), hard = c.nextSet(after: [LoggedSet(Weight(10), 5, .hard)])
    #expect(easy.weight == Weight(12) && easy.reason == .heaviest)
    #expect(hard.weight == Weight(10) && hard.reason == .lightest)
  }

  @Test func twoTrainingWeeks() {
    #expect(ExerciseContext.calibrationSessions(perWeek: 0) == 2)
    #expect(ExerciseContext.calibrationSessions(perWeek: 1) == 2)
    #expect(ExerciseContext.calibrationSessions(perWeek: 2) == 4)
  }
}

@Suite struct ProgressionTests {
  @Test func raisesWhenEverySetReachedTheTop() {
    let next = context(.plates, [session(0, 50, [12, 12, 12, 12])]).firstSet()
    #expect(next.weight == Weight(55) && next.reason == .reachedTop(12) && next.prefill == 8)
  }

  @Test func staysWhenOneSetIsMissingOrHard() {
    #expect(context(.plates, [session(0, 50, [12, 12, 12, 11])]).firstSet().weight == Weight(50))
    #expect(context(.plates, [session(0, 50, [12, 12], planned: 4)]).firstSet().weight == Weight(50))
    #expect(context(.plates, [session(0, 50, [12, 12, 12, 12], .hard)]).firstSet().weight == Weight(50))
    var onlyLastHard = session(0, 50, [12, 12, 12, 12])
    onlyLastHard.sets[3].feel = .hard
    #expect(context(.plates, [onlyLastHard]).firstSet().weight == Weight(50))
    var firstHard = session(0, 50, [12, 12, 12, 12])
    firstHard.sets[0].feel = .hard
    #expect(context(.plates, [firstHard]).firstSet().weight == Weight(55))
  }

  @Test func aimsForOneMore() {
    let next = context(.plates, [session(0, 50, [9, 9, 8, 8])]).firstSet()
    #expect(next.goal == 10 && next.prefill == 9 && next.reason == .oneMore)
    #expect(context(.plates, [session(0, 50, [12, 9, 8, 8])]).firstSet().goal == 12)
  }

  /// From 10 to 12.5 kg is 25%.
  @Test func bigJumpNeedsTwoMore() {
    let top = context(.dumbbell, [session(0, 10, [12, 12, 12, 12])]).firstSet()
    #expect(top.weight == Weight(10) && top.reason == .bigJump(14) && top.goal == 13)
    #expect(context(.dumbbell, [session(0, 10, [14, 14, 14, 13])]).firstSet().weight == Weight(10))
    #expect(context(.dumbbell, [session(0, 10, [14, 14, 14, 14])]).firstSet().weight == Weight(12.5))
    // Exactly 10% is not a big jump.
    #expect(context(.dumbbell, [session(0, 25, [12, 12, 12, 12])]).firstSet().weight == Weight(27.5))
    #expect(context(.plates, [session(0, 0, [12, 12, 12, 12])]).firstSet().reason == .bigJump(14))
  }

  @Test func lowersAfterTwoWeakSessions() {
    let weak = session(0, 50, [8, 8, 7, 7]), weakAgain = session(3, 50, [8, 7, 7, 8]), fine = session(3, 50, [8, 8, 8, 7])
    #expect(context(.plates, [weak]).firstSet().weight == Weight(50))
    #expect(context(.plates, [weak, fine]).firstSet().weight == Weight(50))
    #expect(context(.plates, [weak, fine, session(6, 50, [7, 7, 8, 8])]).firstSet().weight == Weight(50))
    let next = context(.plates, [weak, weakAgain]).firstSet()
    #expect(next.weight == Weight(45) && next.reason == .twoWeakSessions)
  }

  @Test func withinASessionOnlyTheMinimumLowers() {
    let c = context(.plates, [session(0, 50, [9, 9, 9, 9])])
    #expect(c.nextSet(after: [LoggedSet(Weight(50), 12, .easy)]).weight == Weight(50))
    #expect(c.nextSet(after: [LoggedSet(Weight(50), 8, .hard)]).weight == Weight(50))
    let low = c.nextSet(after: [LoggedSet(Weight(50), 7, .right)])
    #expect(low.weight == Weight(45) && low.reason == .belowMinimum(8))
  }

  @Test func followsTheWeightTheUserChose() {
    #expect(context(.plates, [session(0, 50, [9, 9, 9, 9])]).nextSet(after: [LoggedSet(Weight(60), 10)]).weight == Weight(60))
  }

  @Test func warmupsNeverCount() {
    var past = session(0, 50, [12, 12, 12, 12])
    past.sets.insert(LoggedSet(Weight(25), 5, nil, isWarmup: true), at: 0)
    #expect(context(.plates, [past]).firstSet().weight == Weight(55))
    let c = context(.plates, [past])
    #expect(c.nextSet(after: [LoggedSet(Weight(25), 5, nil, isWarmup: true)]) == c.firstSet())
    #expect(c.warmup(for: Weight(55)) == LoggedSet(Weight(25), 10, nil, isWarmup: true))
    #expect(context(.dumbbell).warmup(for: Weight(2.5)) == nil)
  }

  @Test func aSessionWithALowerWeightContinuesThere() {
    var past = session(0, 50, [7, 10, 10, 10])
    for i in 1...3 { past.sets[i].weight = Weight(45) }
    #expect(context(.plates, [past]).firstSet().weight == Weight(45))
  }

  @Test func poundsStayPounds() {
    let next = context(.stack, unit: .lb, [session(0, 100, [12, 12, 12, 12], unit: .lb)]).firstSet()
    #expect(next.weight == Weight(110, .lb))
    // 50 to 60 pounds is 20%.
    #expect(context(.stack, unit: .lb, [session(0, 50, [12, 12, 12, 12], unit: .lb)]).firstSet().reason == .bigJump(14))
  }

  @Test func lessHelpIsProgress() {
    #expect(context(.assisted, [session(0, 30, [12, 12, 12, 12])]).firstSet().weight == Weight(25))
    #expect(context(.assisted, [session(0, 30, [7, 7, 7, 7]), session(3, 30, [7, 7, 7, 7])]).firstSet().weight == Weight(35))
    #expect(context(.assisted, calibrated: false).nextSet(after: [LoggedSet(Weight(30), 10, .hard)]).weight == Weight(35))
  }

  @Test func bodyweightAddsReps() {
    let c = context(.bodyweight, [session(0, nil, [14, 12, 10])], target: SetTarget(sets: 3, min: 10, max: 15))
    #expect(c.firstSet().goal == 15 && c.firstSet().weight == nil)
    #expect(c.nextSet(after: [LoggedSet(nil, 15)]).goal == 13)
  }

  @Test func secondsGrowByFiveUpTo90() {
    let target = SetTarget(sets: 2, min: 30, max: 60, unit: .seconds)
    func goal(_ seconds: [Int], planned: Int = 2) -> Int {
      context(.bodyweight, [session(0, nil, seconds, planned: planned)], target: target).firstSet().goal
    }
    #expect(goal([45, 40]) == 60 && goal([60, 59]) == 60 && goal([60], planned: 2) == 60)
    #expect(goal([60, 60]) == 65 && goal([64, 62]) == 65 && goal([65, 65]) == 70 && goal([90, 90]) == 90 && goal([120, 120]) == 90)
  }

  @Test func lightWeekHalvesTheSetsAndIsForgotten() {
    let past = session(0, 50, [12, 12, 12, 12])
    let light = context(.plates, [past], today: .lightWeek).firstSet()
    #expect(light.weight == Weight(50) && light.sets == 2)
    #expect(context(.plates, [past], today: .lightWeek, target: SetTarget(sets: 3, min: 8, max: 12)).plannedSets == 2)
    #expect(context(.plates, [past, session(7, 50, [8, 7], mode: .light)]).firstSet().weight == Weight(55))
  }

  @Test func everyReasonIsOneSentence() {
    let all: [Reason] = [.firstTime, .firstTimeWithoutWeight, .calibrationEasy, .calibrationRight, .calibrationHard, .belowMinimum(8),
      .reachedTop(12), .bigJump(14), .twoWeakSessions, .oneMore, .oneMoreRep, .sameWeight, .heaviest, .lightest, .holdLonger(65),
      .lightWeek, .comeback(percent: 10), .comebackDone]
    for reason in all { #expect(reason.text.hasSuffix(".") && reason.text.filter { $0 == "." }.count == 1) }
  }
}

@Suite struct ComebackTests {
  private let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Riyadh")!; return c }()

  @Test(arguments: [(0, nil), (9, nil), (10, .short), (28, .short), (29, .long), (200, .long)] as [(Int, Comeback.Kind?)])
  func limits(days: Int, kind: Comeback.Kind?) {
    #expect(Comeback.needed(lastSession: day(0), today: day(days), calendar: calendar)?.kind == kind)
  }

  @Test func otherCases() {
    #expect(Comeback.needed(lastSession: nil, today: day(0), calendar: calendar) == nil)
    #expect(Comeback.needed(lastSession: day(0), today: day(2), afterRamadan: true, calendar: calendar)?.kind == .long)
    // Nine days and some hours, but the tenth calendar day.
    let evening = calendar.date(bySettingHour: 23, minute: 0, second: 0, of: day(0))!
    let morning = calendar.date(bySettingHour: 6, minute: 0, second: 0, of: day(10))!
    #expect(Comeback.needed(lastSession: evening, today: morning, calendar: calendar)?.kind == .short)
  }

  @Test func shortIsOncePerExercise() {
    let comeback = Comeback(kind: .short, start: day(20))
    #expect(comeback.relief(today: day(20), lastDone: day(0), calendar: calendar)?.fraction == 0.10)
    #expect(comeback.relief(today: day(24), lastDone: day(2), calendar: calendar)?.fraction == 0.10)
    #expect(comeback.relief(today: day(24), lastDone: day(20), calendar: calendar) == nil)
  }

  @Test func longIsTwoWeeks() {
    let comeback = Comeback(kind: .long, start: day(40))
    func relief(_ n: Int) -> Comeback.Relief? { comeback.relief(today: day(n), lastDone: day(41), calendar: calendar) }
    #expect(relief(40) == .init(fraction: 0.2, fewerSets: 1, calibrates: true) && relief(46)?.fraction == 0.2)
    #expect(relief(47) == .init(fraction: 0.1, fewerSets: 0, calibrates: true) && relief(53)?.fraction == 0.1)
    #expect(relief(54) == nil)
  }

  @Test func weightsOfAComeback() {
    let past = session(0, 50, [12, 12, 12, 12])
    let long = Comeback.Relief(fraction: 0.2, fewerSets: 1, calibrates: true), short = Comeback.Relief(fraction: 0.1, fewerSets: 0, calibrates: false)
    let first = context(.plates, [past], today: .comeback(long)).firstSet()
    #expect(first.weight == Weight(40) && first.sets == 3 && first.reason == .comeback(percent: 20))
    #expect(context(.plates, [past], today: .comeback(short)).firstSet().weight == Weight(45))
    #expect(context(.plates, [past], today: .comeback(long)).nextSet(after: [LoggedSet(Weight(40), 10, .easy)]).weight == Weight(45))
    #expect(context(.plates, [past], today: .comeback(short)).nextSet(after: [LoggedSet(Weight(45), 10, .easy)]).weight == Weight(45))
    #expect(context(.plates, [past], today: .comeback(long), target: SetTarget(sets: 1, min: 8, max: 12)).plannedSets == 1)
  }

  @Test func afterAComeback() {
    let past = session(0, 50, [12, 12, 12, 12])
    // First the old weight, not more than that.
    let well = context(.plates, [past, session(20, 45, [10, 10, 10, 10], mode: .comeback)]).firstSet()
    #expect(well.weight == Weight(50) && well.reason == .comebackDone)
    #expect(context(.plates, [past, session(20, 45, [8, 8, 7, 7], mode: .comeback)]).firstSet().weight == Weight(45))
    #expect(context(.plates, [past, session(20, 45, [8, 8, 8, 8], .hard, mode: .comeback)]).firstSet().weight == Weight(45))
  }
}

@Suite struct RetentionTests {
  @Test func tenAndOnePerMonth() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Riyadh")!
    let dates = (0..<365).map(day)
    let expired = BackupRetention.expired(dates, calendar: calendar), kept = dates.filter { !expired.contains($0) }
    #expect(Set(kept.suffix(10)) == Set(dates.suffix(10)))
    let months = Set(dates.map { calendar.dateComponents([.year, .month], from: $0) })
    #expect(Set(kept.map { calendar.dateComponents([.year, .month], from: $0) }) == months)
    #expect(kept.count <= 10 + months.count)
    // Doing it every day ends the same way.
    var daily = [Date]()
    for date in dates { daily.append(date); daily.removeAll(where: BackupRetention.expired(daily, calendar: calendar).contains) }
    #expect(daily == kept)
    #expect(BackupRetention.expired([day(0)], calendar: calendar).isEmpty)
  }
}
