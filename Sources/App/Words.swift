import EddahCore
import EddahData
import SwiftUI

extension Weight {
  /// As it is written on the equipment.
  var text: String { "\(number(value)) \(unit.name)" }
  /// Kilograms first, docs/SPEC.md section 5.1.
  var inKilograms: String { unit == .kg ? text : "\(number(kilograms, digits: 1)) كجم (\(text))" }
}

extension WeightUnit { var name: String { self == .kg ? "كجم" : "باوند" } }

extension LoadType {
  static let forWeights: [LoadType] = [.dumbbell, .plates, .stack, .barbell, .assisted, .bodyweight]
  var name: String {
    switch self {
    case .dumbbell: "دمبل"
    case .barbell: "بار حديد"
    case .plates: "جهاز أقراص"
    case .stack: "جهاز دبابيس أو كيبل"
    case .assisted: "جهاز مساعدة"
    case .bodyweight: "وزن الجسم"
    case .cardio: "كارديو"
    }
  }
  /// What the number means, after the unit.
  var meaning: String {
    switch self {
    case .dumbbell: "للدمبل الواحد"
    case .barbell: "مع البار"
    case .plates: "بدون وزن الجهاز"
    case .assisted: "مساعدة"
    case .bodyweight: "زيادة على وزنك"
    case .stack, .cardio: ""
    }
  }
}

extension Feel {
  var name: String { switch self { case .easy: "سهلة"; case .right: "مناسبة"; case .hard: "صعبة" } }
}

extension AmountUnit {
  func text(_ n: Int) -> String {
    self == .reps ? count(n, "عدّة", "عدّتين", "عدّات", "عدّة") : count(n, "ثانية", "ثانيتين", "ثواني", "ثانية")
  }
  var name: String { self == .reps ? "عدّات" : "ثانية" }
}

func exercises(_ n: Int) -> String { count(n, "تمرين واحد", "تمرينين", "تمارين", "تمرين") }
func sets(_ n: Int) -> String { count(n, "مجموعة", "مجموعتين", "مجموعات", "مجموعة") }
func minutes(_ n: Int) -> String { count(n, "دقيقة", "دقيقتين", "دقايق", "دقيقة") }

extension PlanItem { var target: String { ltr(min == max ? "\(sets) × \(min)" : "\(sets) × \(min)-\(max)") + (unit == .seconds ? " ث" : "") } }

extension PlanDay {
  static let weekdays = ["أحد", "اثنين", "ثلاثاء", "أربعاء", "خميس", "جمعة", "سبت"]
  var shortName: String { Self.weekdays[weekday - 1] }
  var title: String {
    switch type {
    case .rest: "راحة"
    case .resistance: name ?? "مقاومة"
    case .cardio: switch cardioProgram { case "intervals": "كارديو فترات"; case "steady": "كارديو ثابت"; default: name ?? "كارديو" }
    }
  }
}
