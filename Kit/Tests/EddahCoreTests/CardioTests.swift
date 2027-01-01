import EddahCore
import Foundation
import Testing

@Suite struct CardioTests {
  let start = Date(timeIntervalSince1970: 1_800_000_000)
  func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }
  func run(_ program: CardioProgram, _ machine: CardioMachine = .treadmill) -> CardioRun {
    CardioRun(machine: machine, program: program, phases: program.phases(on: machine, levels: .suggested), at: start)
  }

  @Test func programsAreThoseOfTheSpec() {
    #expect(run(.steady).total == 45 * 60 && run(.steady).phases.map(\.level) == [.medium])
    #expect(run(.light).total == 15 * 60)
    let intervals = run(.intervals).phases
    #expect(run(.intervals).total == 34 * 60 && intervals.count == 18)
    #expect(intervals.filter { $0.level == .strong }.map(\.seconds) == Array(repeating: 60, count: 8))
    #expect(intervals.first?.seconds == 300 && intervals.last?.seconds == 300)
    #expect(run(.climb).total == 24 * 60 && run(.climb).phases.map(\.setting.grade) == [2, 4, 6, 8, 8, 6, 4, 2])
    #expect(Set(run(.climb).phases.map(\.setting.speed)).count == 1)
    #expect(run(.climb, .elliptical).phases.map(\.setting.grade) == [4, 6, 8, 10, 10, 8, 6, 4])
    #expect(run(.climb, .elliptical).phases.allSatisfy { $0.setting.speed == nil })
    #expect(CardioProgram.steady.phases(on: .treadmill, levels: .suggested, minutes: 30)[0].seconds == 1800)
  }

  @Test func levelsArePersonal() {
    var levels = CardioLevels.suggested
    levels[.elliptical, .strong] = CardioSetting(grade: 15)
    #expect(CardioProgram.intervals.phases(on: .elliptical, levels: levels)[1].setting.grade == 15)
    #expect(levels[.treadmill, .strong] == CardioLevels.suggested[.treadmill, .strong])
  }

  @Test func phasesFollowTheClock() {
    let run = run(.intervals)
    #expect(run.current(at: start)! == (0, 300))
    #expect(run.current(at: at(299))! == (0, 1))
    #expect(run.current(at: at(300))! == (1, 60))
    #expect(run.current(at: at(361))! == (2, 119))
    #expect(!run.isOver(at: at(2039)) && run.isOver(at: at(2040)) && run.current(at: at(2040)) == nil)
    // Forgotten for hours: only the program counts.
    #expect(run.seconds(at: at(20_000)) == 2040)
    // The clock of the phone was set back.
    #expect(run.seconds(at: at(-500)) == 0)
  }

  @Test func pausesDoNotCount() {
    var run = run(.intervals)
    run.pause(at: at(100))
    #expect(run.isPaused && run.current(at: at(5000))! == (0, 200) && run.changes(after: at(5000)).isEmpty)
    run.pause(at: at(6000))
    run.resume(at: at(7000))
    run.resume(at: at(7050))
    #expect(run.seconds(at: at(7100)) == 200 && run.current(at: at(7100))! == (0, 100))
  }

  @Test func skippedPartsAreNotWork() {
    var run = run(.climb)
    run.skip(at: at(60))
    #expect(run.current(at: at(60))! == (1, 180) && run.seconds(at: at(60)) == 60 && run.peak(at: at(60)) == 4)
    run.pause(at: at(90))
    run.skip(at: at(95))
    #expect(run.isPaused && run.current(at: at(99))! == (2, 180) && run.seconds(at: at(99)) == 90)
    for _ in 0..<6 { run.skip(at: at(100)) }
    #expect(run.isOver(at: at(100)) && run.seconds(at: at(100)) == 90 && run.peak(at: at(100)) == 8)
    run.skip(at: at(101))
    #expect(run.position(at: at(101)) == run.total)
  }

  @Test func changesAreKnownInAdvance() {
    var run = run(.climb)
    run.skip(at: at(10))
    let changes = run.changes(after: at(40))
    #expect(changes.map(\.index) == Array(2...8))
    #expect(changes.first!.date == at(190) && changes.last!.date == at(10 + 7 * 180))
    for change in changes.dropLast() { #expect(run.current(at: change.date)?.index == change.index) }
    #expect(run.isOver(at: changes.last!.date))
    #expect(self.run(.steady).changes(after: start).map(\.date) == [at(2700)])
  }

  @Test func freeSessionsHaveNoEnd() {
    let run = run(.free)
    #expect(run.seconds(at: at(4000)) == 4000 && !run.isOver(at: at(90_000)) && run.current(at: at(5)) == nil && run.peak(at: at(5)) == nil && run.changes(after: at(5)).isEmpty)
  }

  @Test func aStoredRunIsTheSame() throws {
    var run = run(.intervals)
    run.skip(at: at(33.25))
    #expect(try JSONDecoder().decode(CardioRun.self, from: JSONEncoder().encode(run)) == run)
  }
}
