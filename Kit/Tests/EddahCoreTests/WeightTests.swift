import EddahCore
import Foundation
import Testing

@Suite struct WeightTests {
  @Test func standardSteps() {
    let dumbbell = LoadProfile.standard(.dumbbell), plates = LoadProfile.standard(.plates)
    #expect(dumbbell.above(10) == 12.5 && dumbbell.below(10) == 7.5)
    #expect(plates.above(0) == 5 && plates.below(0) == nil)
    #expect(LoadProfile.standard(.stack, unit: .lb).above(50) == 60)
    #expect(LoadProfile.standard(.barbell).below(20) == nil)
  }

  @Test func weightsBetweenTwoSteps() {
    let dumbbell = LoadProfile.standard(.dumbbell)
    #expect(dumbbell.above(11) == 12.5 && dumbbell.below(11) == 10 && dumbbell.roundedDown(11) == 10)
    #expect(dumbbell.roundedDown(12.5) == 12.5)
    #expect(dumbbell.roundedDown(1) == 2.5)
    #expect(dumbbell.above(1) == 2.5)
  }

  @Test func everyStepUpComesBackDown() {
    for type in LoadType.allCases {
      for unit in WeightUnit.allCases {
        let profile = LoadProfile.standard(type, unit: unit)
        var value = profile.roundedDown(0)
        for _ in 0..<60 {
          let next = profile.above(value)!
          #expect(next > value && profile.below(next) == value && profile.roundedDown(next) == next)
          value = next
        }
      }
    }
  }

  @Test func listsEnd() {
    let list = LoadProfile(type: .dumbbell, scale: .list([4, 6, 8, 12]))
    #expect(list.above(8) == 12 && list.above(12) == nil && list.below(4) == nil)
    #expect(list.above(9) == 12 && list.roundedDown(11) == 8 && list.roundedDown(20) == 12 && list.roundedDown(1) == 4)
  }

  @Test func poundsKeepTheirNumber() {
    let weight = Weight(50, .lb)
    #expect(abs(weight.kilograms - 22.6796185) < 1e-9)
    #expect(weight.converted(to: .lb).value == 50)
    #expect(LoadProfile.standard(.stack, unit: .lb).adopt(weight) == 50)
    #expect(LoadProfile.standard(.stack).adopt(weight) == 20)
  }

  @Test func assistanceRunsTheOtherWay() {
    let machine = LoadProfile.standard(.assisted)
    #expect(machine.harder(30) == 25 && machine.easier(30) == 35 && machine.harder(0) == nil)
    #expect(machine.lightened(30, by: 0.1) == 35)
    #expect(LoadProfile.standard(.plates).lightened(50, by: 0.1) == 45)
    #expect(LoadProfile.standard(.plates).lightened(50, by: 0.2) == 40)
  }
}
