import EddahCore
@testable import EddahData
import Foundation
import GRDB

let riyadh: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Riyadh")!; return c }()
/// Sunday, 3 January 2027, 18:00 in Riyadh.
let sunday = riyadh.date(from: DateComponents(year: 2027, month: 1, day: 3, hour: 18))!
func after(days: Int = 0, minutes: Double = 0) -> Date { sunday.addingTimeInterval(Double(days) * 86_400 + minutes * 60) }

private let content = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../content").standardized
func contentFile(_ name: String) throws -> Data { try Data(contentsOf: content.appendingPathComponent(name)) }
let loadTypes = try! JSONDecoder().decode([String: LoadType].self, from: contentFile("load-types.json"))

func temporaryFolder() throws -> URL {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent("eddah-" + UUID().uuidString)
  try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  return url
}

func makeStore(_ path: String? = nil) throws -> Store {
  let store = try Store(path: path, loadTypes: loadTypes, calendar: riyadh)
  try store.addPlans(from: contentFile("plans.json"))
  return store
}

extension Store {
  func day(_ weekday: Int, of plan: String = "full-body") throws -> Int64 { try days(of: plan).first { $0.weekday == weekday }!.id! }

  /// Does a whole day of the plan with invented numbers.
  func train(_ weekday: Int, of plan: String = "full-body", at start: Date, weight: Double = 50, reps: Int = 10, feel: Feel = .right) throws {
    try self.start(day: day(weekday, of: plan), at: start)
    var minute = 0.0
    while let open = try openSession(), let exercise = open.current {
      minute += 3
      let type = loadTypes[exercise.exerciseId] ?? .stack
      let load: Weight? = type == .bodyweight ? nil : Weight(weight, type == .stack ? .lb : .kg)
      try log(LoggedSet(load, exercise.unit == .seconds ? 40 : reps, feel), for: exercise.id!, at: start.addingTimeInterval(minute * 60))
    }
    try finish(at: start.addingTimeInterval(minute * 60))
  }

  func content() throws -> [String: BackupFile.Table] { try backup(at: sunday).tables }
}

func steady(_ program: CardioProgram = .steady, on machine: CardioMachine = .treadmill, at start: Date) -> CardioRun {
  CardioRun(machine: machine, program: program, phases: program.phases(on: machine, levels: .suggested), at: start)
}

/// A bit of everything, invented.
func makeFullStore() throws -> Store {
  let store = try makeStore()
  for week in 0..<2 { for (offset, weekday) in [(0, 1), (2, 3), (4, 5)] { try store.train(weekday, at: after(days: week * 7 + offset), weight: 42.5) } }
  try store.startCardio(steady(at: after(days: 15)), name: "كارديو", at: after(days: 15))
  try store.finishCardio(CardioResult(seconds: 2700, distanceKm: 4.35, peak: 6, effort: .talk), at: after(days: 15, minutes: 45))
  try store.log(BodyLog(loggedAt: after(days: 15), weightKg: 70.1, measurements: ["waist": 80.5], photo: "one.jpg"))
  var profile = try store.profile(of: "lat-pulldown")
  profile.load = LoadProfile(type: .stack, unit: .lb, scale: .list([12.5, 25, 37.5]))
  (profile.note, profile.favorite, profile.unitConfirmed) = ("الكرسي على \"الدرجة 3\"، \n🙂", true, true)
  try store.save(profile)
  try store.set(.comeback, to: Comeback(kind: .long, start: after(days: 15)))
  return store
}
