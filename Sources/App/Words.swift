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
  static let fullWeekdays = ["الأحد", "الاثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"]
  var fullName: String { Self.fullWeekdays[weekday - 1] }
  var shortName: String { Self.weekdays[weekday - 1] }
  var title: String {
    switch type {
    case .rest: "راحة"
    case .resistance: name ?? "مقاومة"
    case .cardio: cardioProgram.flatMap(CardioProgram.init)?.title ?? name ?? "كارديو"
    }
  }
}

extension CardioMachine {
  var name: String { self == .treadmill ? "السير" : "الإلبتكال" }
  var grade: String { self == .treadmill ? "الارتفاع" : "المقاومة" }
}

extension CardioLevel {
  var name: String { switch self { case .light: "خفيف"; case .medium: "متوسط"; case .strong: "قوي" } }
  var meaning: String {
    switch self {
    case .light: "تقدر تسولف بدون تعب"
    case .medium: "تتكلم بجمل قصيرة"
    case .strong: "بالكاد تقول كلمتين"
    }
  }
}

extension CardioLog.Effort {
  var name: String { switch self { case .talk: "أقدر أسولف"; case .broken: "كلمات متقطعة"; case .none: "ما أقدر أتكلم" } }
}

extension CardioProgram {
  var title: String {
    switch self {
    case .steady: "كارديو ثابت"
    case .intervals: "كارديو فترات"
    case .climb: "برنامج صعود"
    case .light: "كارديو خفيف"
    case .free: "كارديو حر"
    }
  }
  func about(on machine: CardioMachine) -> String {
    switch self {
    case .steady: "مستوى متوسط من أوله لآخره"
    case .intervals: "دقيقة قوي ودقيقتين خفيف، 8 مرات"
    case .climb: machine == .treadmill ? "الارتفاع يزيد وينقص كل 3 دقايق" : "المقاومة تزيد وتنقص كل 3 دقايق"
    case .light: "مستوى خفيف بعد الحديد"
    case .free: "عداد بس، وأنت تتحكم"
    }
  }
  func picture(on machine: CardioMachine) -> String {
    machine == .elliptical ? machine.exercise : self == .climb || self == .light ? "incline-treadmill-walk" : machine.exercise
  }
}

extension CardioRun {
  /// What the voice says when a phase starts. The index after the last phase is the end.
  func words(_ index: Int) -> String {
    guard phases.indices.contains(index) else { return "خلص البرنامج. هدّي السرعة شوي شوي." }
    let phase = phases[index], start = phase.level.map { "مستوى \($0.name). " } ?? ""
    let grade = "\(machine.grade) \(number(phase.setting.grade))"
    if phase.level == nil, index > 0 {
      return phases[index - 1].setting.grade == phase.setting.grade ? "اثبت على \(grade)." : "\(grade)."
    }
    return start + (phase.setting.speed.map { "السرعة \(number($0))، و\(grade)." } ?? "\(grade).")
  }
}
