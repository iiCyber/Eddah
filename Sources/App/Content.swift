import EddahCore
import EddahData
import Foundation
import Player3D

/// The files of `content/`, and the exercises of the 3D project.
struct Content {
  enum Tool: String, Decodable, CaseIterable { case dumbbell, barbell, machine, cable, smith, bodyweight, kettlebell, band, suspension, cardio, other }
  enum Place: String, Decodable { case gym, home, out }
  /// Groups of muscles, for the filter.
  enum Part: String, CaseIterable { case chest, back, shoulders, legs, arms, core }

  struct Text: Decodable {
    let name: String
    let tool: Tool
    let place: Place
    /// Seconds instead of reps.
    let timed: Bool?
    let start, move, breath: String?
  }
  struct Mistake: Decodable { let title, text, fix: String }
  struct Review: Decodable {
    struct Source: Decodable, Hashable { let name, url: String }
    let sources: [Source]
    let date: String
    let notes: String?
  }
  /// One card of the library.
  struct Entry: Identifiable {
    let id, name: String
    let tool: Tool
    let place: Place
    /// Of its main muscles.
    let parts: Set<Part>
    let info: String
    fileprivate let key: String
    func matches(_ query: String) -> Bool { Search.matches(key, query) }
  }

  let library: ExerciseLibrary
  let exercises: [String: Exercise]
  let texts: [String: Text]
  let muscles: [String: String]
  let substitutes: [String: [String]]
  let loadTypes: [String: LoadType]
  let warmup: [WarmupMove]
  let reviews: [String: Review]
  /// The 85 of the plans first.
  let entries: [Entry]
  /// By the English label of the 3D project.
  private let mistakes: [String: Mistake]
  private let folder: URL

  init() throws {
    guard let folder = Bundle.main.resourceURL else { throw CocoaError(.fileNoSuchFile) }
    self.folder = folder
    func read<T: Decodable>(_ name: String, _ type: T.Type = T.self) throws -> T {
      try JSONDecoder().decode(T.self, from: Data(contentsOf: folder.appending(path: name)))
    }
    struct Texts: Decodable { let exercises: [String: Text] }
    struct Mistakes: Decodable { let mistakes: [String: Mistake] }
    struct Reviews: Decodable { let reviews: [String: Review] }
    struct Core: Decodable { let core: [String]; let substitutes: [String: [String]] }
    library = ExerciseLibrary(folder: folder.appending(path: "Data3D"))
    let catalog = try library.exercises(), texts = try read("exercises-ar.json", Texts.self).exercises
    let core = try read("core-exercises.json", Core.self), first = Set(core.core)
    exercises = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0) })
    self.texts = texts
    muscles = try read("muscles-ar.json")
    substitutes = core.substitutes
    loadTypes = try read("load-types.json")
    mistakes = try read("mistakes-ar.json", Mistakes.self).mistakes
    reviews = try read("reviews.json", Reviews.self).reviews
    warmup = try WarmupMove.all(from: Data(contentsOf: folder.appending(path: "warmup.json")))
    entries = (catalog.filter { first.contains($0.id) } + catalog.filter { !first.contains($0.id) }).compactMap { exercise in
      guard let text = texts[exercise.id] else { return nil }
      let parts = exercise.muscles.filter { $0.share >= 0.85 }.compactMap { Self.part(of: $0.name) }
      return Entry(id: exercise.id, name: text.name, tool: text.tool, place: text.place, parts: Set(parts),
                   info: [parts.first?.name, text.tool == .other ? nil : text.tool.name].compactMap { $0 }.joined(separator: "، "),
                   key: Search.key(text.name + " " + exercise.name))
    }
  }

  func file(_ name: String) throws -> Data { try Data(contentsOf: folder.appending(path: name)) }
  func picture(_ exercise: String) -> String { folder.appending(path: "Pictures/\(exercise).webp").path }
  func name(_ exercise: String) -> String { texts[exercise]?.name ?? exercises[exercise]?.name ?? exercise }
  func mistake(_ mistake: Exercise.Mistake) -> Mistake { mistakes[mistake.label] ?? Mistake(title: mistake.label, text: "", fix: "") }
  func isCardio(_ exercise: String) -> Bool { loadTypes[exercise] == .cardio }

  /// What a plan starts with for it.
  func target(of exercise: String) -> SetTarget {
    texts[exercise]?.timed == true ? SetTarget(sets: 2, min: 30, max: 60, unit: .seconds) : SetTarget(sets: 3, min: 10, max: 12)
  }

  /// docs/SPEC.md section 9: less than 0.35 is not mentioned.
  func muscles(of exercise: String, main: Bool) -> [String] {
    (exercises[exercise]?.muscles ?? []).filter { main ? $0.share >= 0.85 : (0.35..<0.85).contains($0.share) }.map { muscles[$0.name] ?? $0.name }
  }

  private static func part(of muscle: String) -> Part? {
    switch muscle {
    case "Chest": .chest
    case "Lats", "Upper Back", "Lower Back", "Traps", "Neck": .back
    case "Front Delts", "Side Delts", "Rear Delts": .shoulders
    case "Biceps", "Triceps", "Forearms": .arms
    case "Core", "Obliques": .core
    case "Quads", "Hamstrings", "Glutes", "Adductors", "Abductors", "Calves", "Tibialis", "Hip Flexors": .legs
    default: nil
    }
  }
}

extension Content.Part {
  var name: String {
    switch self {
    case .chest: "الصدر"
    case .back: "الظهر"
    case .shoulders: "الأكتاف"
    case .legs: "الرجلين"
    case .arms: "الذراعين"
    case .core: "البطن"
    }
  }
}

extension Content.Tool {
  var name: String {
    switch self {
    case .dumbbell: "دمبل"
    case .barbell: "بار"
    case .machine: "جهاز"
    case .cable: "كيبل"
    case .smith: "سميث"
    case .bodyweight: "وزن الجسم"
    case .kettlebell: "كتل بل"
    case .band: "مطاط"
    case .suspension: "حبال معلّقة"
    case .cardio: "جهاز كارديو"
    case .other: "غيرها"
    }
  }
}
