import EddahCore
@testable import EddahData
import Foundation
import Testing

@Suite struct TodayTests {
  @Test func weekStartsOnSundayAndRemembersWhatWasDone() throws {
    let store = try makeStore()
    var week = try store.week(at: after(days: 2))
    #expect(week.map(\.plan.weekday) == Array(1...7))
    #expect(week.map(\.plan.type) == [.resistance, .cardio, .resistance, .cardio, .resistance, .rest, .rest])
    #expect(week.map(\.isToday) == [false, false, true, false, false, false, false])
    #expect(riyadh.component(.day, from: week[0].date) == 3 && week[0].hasCardioAfter && !week[1].hasCardioAfter)
    #expect(week.allSatisfy { !$0.isDone })

    // The day of Sunday is done on Tuesday.
    try store.train(1, at: after(days: 2))
    week = try store.week(at: after(days: 6))
    #expect(week.map(\.isDone) == [true, false, false, false, false, false, false])
    #expect(!week[0].ranCardio && week[1].session == nil)
    #expect(try store.summary(of: week[0].session!, at: after(days: 6)).sets == 23)
    // A new week is empty again.
    #expect(try store.week(at: after(days: 7)).allSatisfy { !$0.isDone })
    #expect(try store.week(at: after(days: -1)).allSatisfy { !$0.isDone })
  }

  @Test func weeksOfTheCycle() throws {
    let store = try makeStore()
    #expect(try store.cycle(at: after(days: 100))! == (1, 12))
    // It starts on a Thursday, and the next Sunday is week 2.
    try store.train(5, at: after(days: 4))
    #expect(try store.cycle(at: after(days: 6))! == (1, 12))
    #expect(try store.cycle(at: after(days: 7))! == (2, 12))
    #expect(try store.cycle(at: after(days: 400))! == (12, 12))
    try store.train(1, at: after(days: 7))
    #expect(try store.cycle(at: after(days: 8))! == (2, 12))
  }

  @Test func finishedExerciseStaysUntilTheUserGoesOn() throws {
    let store = try makeStore()
    try store.start(day: store.day(3), at: sunday)
    let first = try store.openSession()!.current!
    #expect(try store.openSession()!.mayWarmUp && !store.hasLoggedSets())
    try store.log(LoggedSet(Weight(5), 10, nil, isWarmup: true), for: first.id!, at: sunday)
    #expect(try !store.openSession()!.mayWarmUp && !store.hasLoggedSets())
    for i in 1...4 {
      #expect(try store.openSession()!.justFinished == nil)
      try store.log(LoggedSet(Weight(20), 12, .easy), for: first.id!, at: after(minutes: Double(i) * 3))
    }
    #expect(try store.openSession()!.justFinished?.id == first.id)
    #expect(try store.openSession()!.current?.id != first.id)
    // Still calibrating: the last set was easy.
    #expect(try store.nextTime(for: first, at: after(minutes: 13)).weight == Weight(22.5))
    try store.endRest()
    #expect(try store.openSession()!.justFinished == nil)
  }

  @Test func summaryShowsWhatIsLeftAndWhatComesNext() throws {
    let store = try makeStore()
    let session = try store.start(day: store.day(3), at: sunday)
    let first = try store.openSession()!.exercises[0]
    for i in 1...4 { try store.log(LoggedSet(Weight(20), 11), for: first.id!, at: after(minutes: Double(i) * 3)) }
    let second = try store.openSession()!.current!
    try store.log(LoggedSet(Weight(10), 9, .hard), for: second.id!, at: after(minutes: 15))
    // Half way to another one: only the other one is missing.
    try store.replace(second.id!, with: "machine-chest-press", at: after(minutes: 16))
    let before = try store.nextTime(for: first, at: after(minutes: 20))
    try store.finish(at: after(minutes: 20))

    let summary = try store.summary(of: session.id!, at: after(minutes: 20))
    #expect(summary.sets == 5 && summary.duration == 1200 && summary.done.count == 2)
    #expect(summary.items[0].next == before && before.weight == Weight(20))
    #expect(summary.items.first { $0.exercise.id == second.id }?.next?.weight == Weight(7.5))
    #expect(!summary.unfinished.contains { $0.exercise.id == second.id })
    #expect(summary.unfinished.first { $0.exercise.exerciseId == "machine-chest-press" }?.left == 3)
    #expect(summary.unfinished.count == 6)
  }

  @Test func summaryGroupsSetsAlsoWithoutWeight() throws {
    let store = try makeStore()
    let session = try store.start(day: store.day(1), at: sunday)
    let squat = try store.openSession()!.exercises[0], plank = try store.openSession()!.exercises[6]
    for (i, weight) in [40.0, 40, 45, 40].enumerated() { try store.log(LoggedSet(Weight(weight), 10), for: squat.id!, at: after(minutes: Double(i))) }
    for i in 0..<2 { try store.log(LoggedSet(nil, 40), for: plank.id!, at: after(minutes: 10 + Double(i))) }
    try store.finish(at: after(minutes: 20))
    let items = try store.summary(of: session.id!, at: after(minutes: 20)).items
    #expect(items[0].groups.map(\.count) == [2, 1, 1])
    #expect(items[6].groups.map(\.count) == [2])
    #expect(items[1].groups.isEmpty)
  }

  @Test func nextTimeMatchesTheNextSession() throws {
    let store = try makeStore()
    for week in 0..<4 {
      for weekday in [1, 3, 5] {
        let now = after(days: week * 7 + weekday - 1)
        try store.start(day: store.day(weekday), at: now)
        for exercise in try store.openSession()!.exercises {
          let promised = try store.history(of: exercise.exerciseId).isEmpty ? nil : store.suggestion(for: exercise, at: now)
          if let promised, let said = said[exercise.exerciseId] { #expect(promised.weight == said.weight && promised.reason == said.reason, "\(exercise.exerciseId)") }
          let type = loadTypes[exercise.exerciseId]!
          let weight = type == .bodyweight ? nil : promised?.weight ?? Weight(20)
          for i in 0..<exercise.sets {
            try store.log(LoggedSet(weight, exercise.max - (week + i) % 3, [.easy, .right, .hard][(week + i) % 3]), for: exercise.id!, at: now.addingTimeInterval(Double(i) * 100))
          }
          said[exercise.exerciseId] = try store.nextTime(for: exercise, at: now)
        }
        try store.finish(at: now.addingTimeInterval(3600))
      }
    }
  }
  private var said: [String: Suggestion] {
    get { box.value }
    nonmutating set { box.value = newValue }
  }
  private final class Box { var value: [String: Suggestion] = [:] }
  private let box = Box()

  @Test func warmupCanBeChanged() throws {
    let store = try makeStore()
    var moves = try WarmupMove.all(from: contentFile("warmup.json"))
    #expect(moves.count == 7 && moves.map(\.seconds).reduce(0, +) == 300 && moves.allSatisfy { !$0.cue.isEmpty })
    moves.removeFirst()
    moves[0].seconds = 60
    try store.set(.warmup, to: moves)
    #expect(try store.setting(.warmup) == moves)
  }
}
