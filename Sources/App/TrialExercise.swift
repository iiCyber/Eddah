import Foundation
import Player3D

/// The only exercise of the trial. The Arabic texts are those of design/source/Exercise.dc.html,
/// they are not reviewed yet.
struct TrialExercise {
  static let id = "dumbbell-incline-bench-press"
  static let name = "إنكلاين دمبل برس"
  static let steps = [
    ("البداية", "الكرسي مائل حوالي 30 درجة، ورجولك ثابتة على الأرض."),
    ("الحركة", "نزّل الدمبل بهدوء لأعلى الصدر، والكوع مايل عن جسمك حوالي 45 درجة."),
    ("النفس", "خذ نفس وأنت تنزّل، وطلّعه وأنت تدفع."),
  ]
  static let mistakeID = "flare"
  static let mistakeTitle = "الكوع مفتوح للخارج"
  static let mistakeText = "الأحمر على المجسم يوضح مكان الغلط. فتح الكوع بالكامل يزيد الضغط على الكتف."
  static let mistakeFix = "قرّب الكوع من جسمك، ولو ما قدرت نزّل الوزن."

  let exercise: Exercise
  let library: ExerciseLibrary
  let mistake: Exercise.Mistake
  /// Arabic names. See docs/SPEC.md section 9 for the limits.
  let primary: [String], helpers: [String]

  enum Failure: Error { case missing(String) }

  static func load() throws -> TrialExercise {
    guard let resources = Bundle.main.resourceURL else { throw Failure.missing("resources") }
    let library = ExerciseLibrary(folder: resources.appending(path: "Data3D"))
    let names = try JSONDecoder().decode([String: String].self,
      from: Data(contentsOf: resources.appending(path: "muscles-ar.json")))
    guard let exercise = try library.exercises().first(where: { $0.id == id }) else { throw Failure.missing(id) }
    guard let mistake = exercise.mistakes.first(where: { $0.id == mistakeID }) else { throw Failure.missing(mistakeID) }
    func arabic(_ range: Range<Float>) -> [String] {
      exercise.muscles.filter { range.contains($0.share) }.map { names[$0.name] ?? $0.name }
    }
    return TrialExercise(exercise: exercise, library: library, mistake: mistake,
                         primary: arabic(0.85..<Float.infinity), helpers: arabic(0.35..<0.85))
  }
}
