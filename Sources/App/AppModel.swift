import EddahCore
import EddahData
import Foundation
import Observation
import UIKit

/// The time of the app. Only the tests move it.
enum Now {
  fileprivate(set) static var offset: TimeInterval = 0
  static var date: Date { Date().addingTimeInterval(offset) }
}

/// Everything the screens show. It is read again from the database after every change, so what is on the
/// screen is always what is stored.
@MainActor @Observable
final class AppModel {
  enum Screen { case welcome, home, warmup(Int64), session, summary(SessionSummary)
    case cardioSetup(WeekDay), cardio, cardioResult, cardioSummary(CardioSummary)
  }

  let store: Store
  let content: Content
  private let backups: BackupService
  @ObservationIgnored private let bell = Bell.shared
  @ObservationIgnored private let coach = Coach.shared

  var screen = Screen.home
  var tab = HomeScreen.Tab.today
  var failure: String?

  private(set) var week: [WeekDay] = []
  private(set) var cycle: (week: Int, of: Int)?
  private(set) var warmup: [WarmupMove] = []
  /// The day on the start screen. nil is today.
  private(set) var chosenDay: Int?
  private(set) var items: [PlanItem] = []

  private(set) var plans: [Plan] = []
  private(set) var activePlan: String?
  /// The weeks of the plan are over, and the user has to choose what comes next.
  private(set) var cycleIsOver = false
  private(set) var isLightWeek = false
  private(set) var ramadan: Ramadan?
  /// The year to propose it for.
  private(set) var ramadanProposal: Int?
  /// After a break. It counts as accepted when the user just starts.
  private(set) var comeback: Comeback?
  private(set) var lastSession: Date?
  private(set) var favorites: Set<String> = []
  private(set) var lastUsed: [String] = []

  private(set) var cardioLevels = CardioLevels.suggested
  /// The one of the last time.
  private(set) var cardioMachine = CardioMachine.treadmill
  private(set) var silentCoach = false

  private(set) var open: OpenSession?
  /// Of the exercise that is next.
  private(set) var profile: ExerciseProfile?
  private(set) var suggestion: Suggestion?
  /// Explain the buttons before the very first set.
  private(set) var isNew = false
  var keepsForgottenSession = false
  /// Grows with every change, for the screens that ask the database themselves.
  private var changes = 0

  private(set) var backup: BackupService.Status?
  private(set) var backupFolder: String?
  private(set) var copiesPhotos = true
  /// Another folder can have the same name.
  private(set) var folderChoices = 0
  /// Instead of the picker, only in Tests/EddahUITests.
  let testFolder: URL?

  init() throws {
    let files = FileManager.default, environment = ProcessInfo.processInfo.environment
    var folder = try files.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    // Used by Tests/EddahUITests: its own history, and a day that does not change.
    if let test = environment["EDDAH_TEST"] {
      folder.append(path: "test-" + test)
      if environment["EDDAH_FRESH"] != nil { try? files.removeItem(at: folder) }
      if let date = environment["EDDAH_NOW"].flatMap({ try? Date($0, strategy: .iso8601) }) { Now.offset = date.timeIntervalSinceNow }
    } else { folder.append(path: "Eddah") }
    try files.createDirectory(at: folder, withIntermediateDirectories: true)

    let content = try Content()
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .autoupdatingCurrent
    let store = try Store(path: folder.appending(path: "eddah.sqlite").path, loadTypes: content.loadTypes, calendar: calendar)
    try store.addPlans(from: content.file("plans.json"))
    self.content = content
    self.store = store
    backups = try BackupService(store: store, home: folder)
    testFolder = environment["EDDAH_FOLDER"].map { URL(filePath: $0) }
    try read()
    let isTest = environment["EDDAH_TEST"] != nil && environment["EDDAH_WELCOME"] == nil
    if !isTest, isNew, try store.setting(.welcomed, as: Bool.self) == nil { screen = .welcome }
  }

  // MARK: Reading

  private func read() throws {
    let now = Now.date
    week = try store.week(at: now)
    cycle = try store.cycle(at: now)
    warmup = try store.setting(.warmup) ?? content.warmup
    items = try day?.plan.id.map { try store.items(of: $0) } ?? []
    open = try store.openSession()
    profile = try open?.current.map { try store.profile(of: $0.exerciseId) }
    suggestion = try open?.current.map { try store.suggestion(for: $0, at: now) }
    cardioLevels = try store.setting(.cardioLevels) ?? .suggested
    cardioMachine = try store.setting(.cardioMachine) ?? .treadmill
    silentCoach = try store.setting(.silentCoach) ?? false
    isNew = try !store.hasLoggedSets()
    plans = try store.plans()
    activePlan = try store.setting(.activePlan)
    cycleIsOver = try store.cycleIsOver(at: now)
    isLightWeek = try store.isLightWeek(at: now)
    ramadan = try store.setting(.ramadan)
    ramadanProposal = try store.ramadanProposal(at: now)
    comeback = try store.comebackOffer(at: now)
    lastSession = try store.lastResistanceSession()
    favorites = try store.favorites()
    lastUsed = try store.lastUsed(limit: 12)
    changes += 1
  }

  /// Runs a change and shows what is stored after it. Nothing fails silently.
  @discardableResult
  private func change(_ body: () throws -> Void) -> Bool {
    var worked = true
    do { try body() } catch { worked = false; report(error) }
    do { try read() } catch { worked = false; report(error) }
    return worked
  }
  private func report(_ error: any Error) { failure = "ما انحفظ آخر تغيير.\n\(error)" }

  /// The day can be another one by now, and a rest can be over.
  func cameBack() {
    change {}
    followCardio()
    if case .cardio = screen { showCardio() }
    if case .home = screen { Task { await saveBackup() } }
  }

  var today: WeekDay? { week.first(where: \.isToday) }
  var day: WeekDay? { chosenDay.flatMap { id in week.first { $0.id == id } } ?? today }
  var forgotten: OpenSession? { keepsForgottenSession ? nil : open.flatMap { $0.isForgotten(at: Now.date) ? $0 : nil } }

  // MARK: The day

  func choose(_ day: WeekDay) { chosenDay = day.isToday ? nil : day.id; change {} }

  func begin(_ day: Int64) {
    let started = change {
      if let comeback { try store.answer(comeback: comeback) }
      try store.start(day: day, at: Now.date)
    }
    if started { chosenDay = nil; screen = .session }
  }
  func resume() {
    keepsForgottenSession = true
    if open?.session.kind == .cardio { showCardio() } else { screen = .session }
  }

  func setWarmup(_ moves: [WarmupMove]?) { change { try store.set(.warmup, to: moves) } }

  /// Ends the session with what is there.
  func finish(at end: Date = Now.date) {
    let id = open?.session.id
    var summary: SessionSummary?
    let worked = change {
      try store.finish(at: end)
      // One without sets is gone.
      do { summary = try id.map { try store.summary(of: $0, at: end) } } catch Store.Failure.notFound {}
    }
    guard worked else { return }
    bell.cancel()
    keepsForgottenSession = false
    screen = summary.map(Screen.summary) ?? .home
    Task { await saveBackup() }
  }

  func showSummary(of session: Int64) {
    change { screen = .summary(try store.summary(of: session, at: Now.date)) }
  }

  // MARK: Plans

  func draft(of plan: String) -> PlanDraft? { _ = changes; return try? store.draft(of: plan) }
  func newDraft(name: String, copying plan: String? = nil) -> PlanDraft? {
    var draft: PlanDraft?
    change { draft = try store.newDraft(name: name, copying: plan) }
    return draft
  }
  func save(_ draft: PlanDraft) -> Bool { changePlan { try store.save(draft) } }
  func activate(plan: String) { changePlan { try store.activate(plan: plan) } }
  func delete(plan: String) { changePlan { try store.delete(plan: plan) } }
  /// At the end of a day of a plan.
  func add(_ exercise: String, to weekday: Int, of plan: String) -> Bool {
    changePlan {
      var draft = try store.draft(of: plan)
      guard let i = draft.days.firstIndex(where: { $0.id == weekday }) else { throw Store.Failure.notFound }
      draft.days[i].items.append(newItem(exercise))
      try store.save(draft)
    }
  }
  func newItem(_ exercise: String) -> PlanItem {
    PlanItem(planDayId: 0, position: 0, exerciseId: exercise, target: content.target(of: exercise), restSeconds: 90)
  }

  func repeatCycle(lightWeekFirst: Bool) { changePlan { try store.repeatCycle(lightWeekFirst: lightWeekFirst, at: Now.date) } }
  /// Of the cycle that is over.
  func cycleReport() -> Report? {
    _ = changes
    return try? store.setting(.cycleStart, as: Date.self).map { try store.report(from: store.calendar.startOfDay(for: $0), to: Now.date) }
  }

  // MARK: Progress

  /// The screens ask for what they show, and again after every change.
  private func ask<T>(_ body: () throws -> T) -> T? { _ = changes; return try? body() }

  func trainedExercises() -> [String] { ask { try store.trainedExercises() } ?? [] }
  func progress(of exercise: String) -> ExerciseProgress? { ask { try store.progress(of: exercise) } }
  func cardioWeeks(_ count: Int) -> [CardioWeek] { ask { try store.cardioWeeks(count, at: Now.date) } ?? [] }
  func month(of date: Date) -> MonthSummary? { ask { try store.month(of: date) } }
  var firstTraining: Date? { ask { try store.firstTraining() } ?? nil }
  func yearReport(_ year: Int) -> (report: Report, records: Int)? {
    ask {
      let start = store.calendar.date(from: DateComponents(year: year, month: 1, day: 1))!, end = store.calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1))!
      return (try store.report(from: start, to: end), try store.records(from: start, to: end).count)
    }
  }

  func bodyLogs() -> [BodyLog] { ask { try store.bodyLogs() } ?? [] }
  func bodyWeeks() -> [BodyWeek] { ask { try store.bodyWeeks() } ?? [] }
  var photoFolder: URL { backups.photoFolder }
  func log(_ body: BodyLog) -> Bool {
    let worked = change { try store.log(body) }
    if worked { Task { await saveBackup() } }
    return worked
  }
  func delete(_ body: BodyLog) {
    guard let id = body.id, change({ try store.deleteBodyLog(id) }) else { return }
    if let photo = body.photo { try? FileManager.default.removeItem(at: photoFolder.appending(path: photo)) }
    Task { await saveBackup() }
  }
  func addPhoto(_ data: Data?) async {
    let jpeg = await Task.detached { data.flatMap(UIImage.init)?.fitting(2000).jpegData(compressionQuality: 0.85) }.value
    guard let jpeg else { failure = "ما قدرنا نقرأ هالصورة. جرّب صورة ثانية."; return }
    let name = UUID().uuidString.lowercased() + ".jpg"
    do { try jpeg.write(to: photoFolder.appending(path: name), options: .atomic) } catch { return report(error) }
    _ = log(BodyLog(loggedAt: Now.date, photo: name))
  }

  func startRamadan(_ choice: Ramadan.Choice) { changePlan { try store.startRamadan(choice, at: Now.date) } }
  func endRamadan() { changePlan { try store.endRamadan(at: Now.date) } }
  func declineRamadan() { change { try store.set(.ramadanDeclined, to: ramadanProposal) } }

  func keepFullWeight() { change { try store.answer(comeback: nil) } }

  /// Every change of a plan is also in the backup.
  @discardableResult
  private func changePlan(_ body: () throws -> Void) -> Bool {
    let worked = change(body)
    if worked { chosenDay = nil; Task { await saveBackup() } }
    return worked
  }

  // MARK: Library

  func toggleFavorite(_ exercise: String) { change { try store.setFavorite(!favorites.contains(exercise), exercise) } }

  func logCardio(_ exercise: String, _ result: CardioResult) -> Bool {
    let worked = change { try store.logCardio(exercise, name: content.name(exercise), result, at: Now.date) }
    if worked { Task { await saveBackup() } }
    return worked
  }

  // MARK: Cardio

  func startCardio(_ program: CardioProgram, on machine: CardioMachine, minutes: Int?, day: Int64?) {
    let now = Now.date
    let run = CardioRun(machine: machine, program: program, phases: program.phases(on: machine, levels: cardioLevels, minutes: minutes), at: now)
    guard change({
      try store.startCardio(run, name: program.title, day: day, at: now)
      try store.set(.cardioMachine, to: machine)
    }) else { return }
    chosenDay = nil
    screen = .cardio
    followCardio()
    if !run.isFree { coach.say(run.words(0), silent: silentCoach) }
  }

  func save(_ levels: CardioLevels, for machine: CardioMachine) -> Bool {
    var levels = levels
    if !levels.known.contains(machine) { levels.known.append(machine) }
    return change { try store.set(.cardioLevels, to: levels) }
  }

  func toggleCoach() { change { try store.set(.silentCoach, to: !silentCoach) }; followCardio() }

  /// Pause, or go on.
  func toggleCardio() { update { $0.isPaused ? $0.resume(at: $1) : $0.pause(at: $1) } }
  func skipPhase() {
    update { $0.skip(at: $1) }
    if let run = open?.cardio, let index = run.current(at: Now.date)?.index { coach.say(run.words(index), silent: silentCoach) }
  }
  /// Stops the clock. What was done is entered next.
  func endCardio() {
    update { $0.pause(at: $1) }
    keepsForgottenSession = true
    if open?.cardio != nil { screen = .cardioResult }
  }

  private func update(_ body: (inout CardioRun, Date) -> Void) {
    guard var run = open?.cardio else { return }
    body(&run, Now.date)
    change { try store.update(run) }
    followCardio()
  }

  private func showCardio() {
    guard let run = open?.cardio else { return }
    screen = run.isOver(at: Now.date) ? .cardioResult : .cardio
  }

  /// The voice and the notifications of the phases that are still to come.
  private func followCardio() {
    guard let run = open?.cardio else { return coach.stop() }
    let now = Now.date
    let calls = run.changes(after: now).map { Coach.Call(after: $0.date.timeIntervalSince(now), text: run.words($0.index)) }
    coach.follow(calls, title: run.program.title, silent: silentCoach) { [weak self] in
      if let self, case .cardio = self.screen { self.showCardio() }
    }
  }

  func finishCardio(_ result: CardioResult) {
    var summary: CardioSummary?
    guard change({ summary = try store.cardioSummary(of: store.finishCardio(result, at: Now.date).id!) }) else { return }
    leaveCardio()
    screen = summary.map(Screen.cardioSummary) ?? .home
    Task { await saveBackup() }
  }
  func cancelCardio() {
    guard change({ try store.cancelCardio() }) else { return }
    leaveCardio()
    screen = .home
  }
  private func leaveCardio() {
    coach.stop()
    keepsForgottenSession = false
  }

  func showCardioSummary(of session: Int64) { change { screen = .cardioSummary(try store.cardioSummary(of: session)) } }

  // MARK: The set

  func log(_ set: LoggedSet, for exercise: SessionExercise) {
    guard change({ try store.log(set, for: exercise.id!, at: Now.date) }) else { return }
    bell.tap()
    scheduleRest()
  }
  func update(_ set: SetLog) { change { try store.update(set) }; scheduleRest() }
  func delete(_ set: SetLog) { change { try store.deleteSet(set.id!) }; scheduleRest() }

  func extendRest() { change { try store.extendRest(by: 30) }; scheduleRest() }
  func endRest() { change { try store.endRest() }; bell.cancel() }
  /// The rest is over while the app is open.
  func restIsOver() {
    bell.ring()
    if open?.justFinished == nil { endRest() } else { bell.cancel() }
  }

  /// For when the phone is locked.
  private func scheduleRest() {
    guard let open, let next = open.current, let end = open.session.restEnds, end > Now.date else { return bell.cancel() }
    let weight = suggestion?.weight.map { "، \($0.text)" } ?? ""
    let text = open.justFinished == nil ? "المجموعة \(open.currentSet ?? 1)\(weight)" : "التالي: \(name(next))\(weight)"
    bell.schedule(after: end.timeIntervalSince(Now.date), text: text)
  }

  func nextTime(_ exercise: SessionExercise) -> Suggestion? { _ = changes; return try? store.nextTime(for: exercise, at: Now.date) }

  // MARK: The exercise

  func postpone(_ exercise: SessionExercise) { change { try store.postpone(exercise.id!) } }
  func skip(_ exercise: SessionExercise, _ skipped: Bool = true) { change { try store.skip(exercise.id!, skipped) } }

  /// The original first, when this is already a replacement.
  func substitutes(for exercise: SessionExercise) -> [String] {
    let original = exercise.originalExerciseId ?? exercise.exerciseId
    let here = Set(open?.exercises.filter { !$0.skipped }.map(\.exerciseId) ?? [])
    return ([original] + (content.substitutes[original] ?? [])).filter { $0 != exercise.exerciseId && !here.contains($0) }
  }
  func replace(_ exercise: SessionExercise, with other: String, always: Bool) {
    let worked = change { try store.replace(exercise.id!, with: other, name: nil, always: always, at: Now.date) }
    if worked && always { Task { await saveBackup() } }
  }

  func profile(of exercise: String) -> ExerciseProfile? { _ = changes; return try? store.profile(of: exercise) }
  func save(_ profile: ExerciseProfile) { change { try store.save(profile) } }

  func name(_ exercise: SessionExercise) -> String { exercise.name ?? content.name(exercise.exerciseId) }

  // MARK: Backup

  func saveBackup() async {
    backup = await backups.save(at: Now.date)
    backupFolder = await backups.folderName
    copiesPhotos = await backups.includesPhotos
  }
  /// True when copies of another history are there, and here is nothing yet: time to offer a restore.
  func chooseBackupFolder(_ url: URL) async throws -> Bool {
    let found = try await backups.choose(url)
    folderChoices += 1
    await saveBackup()
    return isNew && found.contains { !$0.isOurs }
  }
  func handCopy() async throws -> BackupService.HandCopy { try await backups.handCopy(at: Now.date) }
  func saved(_ copy: BackupService.HandCopy) async throws { try await backups.saved(copy); await saveBackup() }
  func setCopiesPhotos(_ value: Bool) {
    copiesPhotos = value
    Task {
      do { try await backups.setIncludesPhotos(value) } catch { report(error) }
      await saveBackup()
    }
  }

  /// Newest first, and what was there before each restore.
  func copies() async throws -> [BackupService.Copy] { backupFolder == nil ? [] : try await backups.copies() }
  func safetyCopies() async -> [URL] { await backups.safetyCopies() }
  func read(_ copy: BackupService.Copy) async throws -> BackupFile { try await backups.read(copy) }
  func read(_ url: URL) throws -> BackupFile { try backups.read(url) }
  func date(of copy: URL) -> Date? { BackupService.date(of: copy.lastPathComponent) }

  /// The number of photos that were not found, or nil when nothing changed.
  func restore(_ file: BackupFile, isSaved: Bool) async -> Int? {
    do {
      let missing = try await backups.restore(file, at: Now.date, isSaved: isSaved)
      bell.cancel()
      coach.stop()
      keepsForgottenSession = false
      chosenDay = nil
      change { try store.set(.welcomed, to: true) }
      await saveBackup()
      return missing
    } catch { report(error); return nil }
  }

  func finishWelcome() { change { try store.set(.welcomed, to: true) }; screen = .home }

  /// Files to share.
  func export(csv: Bool) -> [URL]? {
    let folder = FileManager.default.temporaryDirectory.appending(path: "export"), day = Now.date.formatted(.iso8601.year().month().day())
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let files: [(String, Data)] = csv
        ? [("Eddah-sets-\(day).csv", try store.setsCSV(name: content.name)), ("Eddah-cardio-\(day).csv", try store.cardioCSV(name: content.name))]
        : [("Eddah-\(day).json", try store.backup(at: Now.date).encoded())]
      return try files.map { name, data in
        let url = folder.appending(path: name)
        try data.write(to: url, options: .atomic)
        return url
      }
    } catch { failure = "ما قدرنا نجهز الملف.\n\(error.localizedDescription)"; return nil }
  }
}
