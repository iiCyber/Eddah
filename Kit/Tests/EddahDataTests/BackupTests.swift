import EddahCore
@testable import EddahData
import Foundation
import GRDB
import Testing

private func service(_ store: Store, _ folder: URL? = nil) async throws -> BackupService {
  let service = try BackupService(store: store, home: temporaryFolder())
  if let folder { _ = try await service.choose(folder) }
  return service
}
private func names(_ folder: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".json") }.sorted() }

@Suite struct BackupTests {
  @Test func restoreGivesExactlyTheSame() async throws {
    let folder = try temporaryFolder(), old = try makeFullStore(), before = try old.content()
    let status = try await service(old, folder).save(at: after(days: 16))
    #expect(status == .done(after(days: 16)))

    // A new installation.
    let new = try makeStore(), fresh = try BackupService(store: new, home: temporaryFolder())
    #expect(try new.content() != before)
    let copies = try await fresh.choose(folder)
    #expect(copies.count == 1 && !copies[0].isOurs)
    let file = try await fresh.read(copies[0]), summary = try Store.summary(of: file)
    #expect(summary.sessions == 7 && summary.sets == 138 && summary.cardio == 1 && summary.photos == 1 && summary.firstSession == sunday && summary.plans.count == 4)
    _ = try await fresh.restore(file, at: after(days: 17))
    #expect(try new.content() == before)
    #expect(try new.profile(of: "lat-pulldown") == old.profile(of: "lat-pulldown"))
    #expect(try new.history(of: "machine-hack-squat") == old.history(of: "machine-hack-squat"))
    // And it goes on with the same history.
    #expect(try await fresh.copies().first?.isOurs == true)
  }

  @Test func anOpenSessionSurvivesToo() throws {
    let store = try makeStore(), new = try makeStore()
    try store.start(day: store.day(1), at: sunday)
    try store.log(LoggedSet(Weight(50), 10), for: store.openSession()!.current!.id!, at: sunday)
    try new.start(day: new.day(3), at: sunday)
    try new.restore(BackupFile(store.backup(at: sunday).encoded()))
    #expect(try new.openSession() == store.openSession())
  }

  @Test func damagedAndNewerFilesChangeNothing() throws {
    let store = try makeFullStore(), before = try store.content(), good = try store.backup(at: sunday)
    let data = try good.encoded()
    #expect(throws: BackupFile.Failure.unreadable) { try BackupFile(data.dropLast(100)) }
    #expect(throws: BackupFile.Failure.unreadable) { try BackupFile(Data("{}".utf8)) }
    #expect(throws: BackupFile.Failure.newer) { try BackupFile(Data(#"{"format": 2}"#.utf8)) }
    var newer = good, orphan = good, missing = good, short = good
    newer.schema = "v999"
    orphan.tables["session"]?.rows.removeAll()
    missing.tables["set_log"] = nil
    short.tables["set_log"]?.rows[0].removeLast()
    #expect(throws: BackupFile.Failure.newer) { try store.restore(newer) }
    for file in [orphan, missing, short] { #expect(throws: BackupFile.Failure.unreadable) { try store.restore(file) } }
    #expect(try store.content() == before)
  }

  @Test func theStateBeforeARestoreIsKept() async throws {
    let store = try makeFullStore(), before = try store.content(), service = try await service(store)
    try await service.restore(makeStore().backup(at: sunday), at: after(days: 20))
    #expect(try store.content() != before)
    let copy = try #require(await service.safetyCopies().first)
    try store.restore(service.read(copy))
    #expect(try store.content() == before)
  }

  /// Rule 5: a failure is always visible.
  @Test func failuresAreVisibleAndEnd() async throws {
    let store = try makeStore(), folder = try temporaryFolder(), service = try await service(store)
    #expect(await service.status == .noFolder)
    #expect(await service.save(at: sunday) == .noFolder)
    #expect(await service.status.needsAttention)
    _ = try await service.choose(folder)
    #expect(await service.status == .neverDone)
    #expect(await service.save(at: sunday) == .done(sunday))
    #expect(await !service.status.needsAttention)

    let parent = try temporaryFolder().appendingPathComponent("away")
    try FileManager.default.removeItem(at: folder)
    // Nothing changed in the database, but the folder is gone.
    #expect(await service.save(at: after(days: 1)) == .failed(.folder, last: sunday))
    #expect(await service.status.needsAttention)
    try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
    _ = try await service.choose(parent)
    #expect(await service.save(at: after(days: 2)) == .done(after(days: 2)))
  }

  @Test func aFolderThatCannotBeWritten() async throws {
    let store = try makeStore(), folder = try temporaryFolder(), service = try await service(store, folder)
    // A folder is in the place of the file.
    let name = BackupService.fileName(sunday, try store.setting(.historyID)!)
    try FileManager.default.createDirectory(at: folder.appendingPathComponent(name).appendingPathComponent("x"), withIntermediateDirectories: true)
    #expect(await service.save(at: sunday) == .failed(.writing, last: nil))
    #expect(await service.save(at: after(minutes: 1)) == .done(after(minutes: 1)))
  }

  @Test func statusSurvivesARestart() async throws {
    let store = try makeStore(), home = try temporaryFolder(), folder = try temporaryFolder()
    let first = try BackupService(store: store, home: home)
    _ = try await first.choose(folder)
    await first.save(at: sunday)
    let second = try BackupService(store: store, home: home)
    #expect(await second.status == .done(sunday))
    #expect(await second.save(at: after(days: 1)) == .done(sunday))  // no change, no new file
    #expect(try names(folder).count == 1)
  }

  @Test func oldCopiesAreRemovedButNeverThoseOfAnotherHistory() async throws {
    let folder = try temporaryFolder(), old = try makeFullStore()
    await (try service(old, folder)).save(at: sunday)
    let first = try names(folder)
    try Data("x".utf8).write(to: folder.appendingPathComponent("notes.json"))

    // A new installation that never restored, in the same folder and month.
    let new = try makeStore(), service = try await service(new, folder)
    for day in 0..<60 {
      try new.log(BodyLog(loggedAt: after(days: day), weightKg: 70))
      #expect(await service.save(at: after(days: day)) == .done(after(days: day)))
    }
    let left = try names(folder)
    #expect(left.contains(first[0]) && left.contains("notes.json"))
    // The last ten days, and the end of January.
    #expect(left.count == 2 + 11)
    let newest = try #require(await service.copies().first { $0.isOurs })
    #expect(newest.date == after(days: 59))
  }

  @Test func photos() async throws {
    let folder = try temporaryFolder(), store = try makeFullStore(), service = try await service(store, folder)
    try Data("picture".utf8).write(to: service.photoFolder.appendingPathComponent("one.jpg"))
    #expect(await service.save(at: sunday) == .done(sunday))
    let new = try makeStore(), fresh = try await BackupTests.fresh(new, folder)
    #expect(try await fresh.restore(fresh.read(fresh.copies()[0]), at: sunday) == 0)
    #expect(try Data(contentsOf: fresh.photoFolder.appendingPathComponent("one.jpg")) == Data("picture".utf8))

    // Without photos in the folder, the missing one is counted.
    let other = try temporaryFolder()
    let without = try await BackupTests.fresh(store, other)
    try await without.setIncludesPhotos(false)
    await without.save(at: sunday)
    #expect(!FileManager.default.fileExists(atPath: other.appendingPathComponent("photos").path))
    let last = try await BackupTests.fresh(makeStore(), other)
    #expect(try await last.restore(last.read(last.copies()[0]), at: sunday) == 1)

    // A file where the photo folder should be.
    let blocked = try temporaryFolder(), third = try await BackupTests.fresh(store, blocked)
    try Data("picture".utf8).write(to: third.photoFolder.appendingPathComponent("one.jpg"))
    try Data().write(to: blocked.appendingPathComponent("photos"))
    #expect(await third.save(at: sunday) == .failed(.photos, last: sunday))
  }

  /// The way without a folder: one file that the user saves and opens.
  @Test func savingByHand() async throws {
    let store = try makeFullStore(), home = try temporaryFolder(), service = try BackupService(store: store, home: home)
    try Data("picture".utf8).write(to: service.photoFolder.appendingPathComponent("one.jpg"))
    let copy = try await service.handCopy(at: sunday)
    // Only a file that was really saved counts.
    #expect(await service.save(at: sunday) == .noFolder)
    try await service.saved(copy)
    #expect(await service.save(at: after(days: 1)) == .done(sunday))
    // A switch in the settings is no reason to ask again, a set is.
    try store.set(.silentCoach, to: true)
    #expect(await service.save(at: after(days: 1)) == .done(sunday))
    try store.log(BodyLog(loggedAt: after(days: 20), weightKg: 70))
    #expect(await service.save(at: after(days: 20)) == .outdated(last: sunday))
    #expect(await service.status.needsAttention)
    #expect(try await BackupService(store: store, home: home).status == .outdated(last: sunday))

    let file = temporary(copy.name), newHome = try temporaryFolder()
    try copy.data.write(to: file)
    let new = try BackupService(store: makeStore(), home: newHome)
    #expect(try await new.restore(new.read(file), at: after(days: 21), isSaved: true) == 0)
    #expect(try Data(contentsOf: new.photoFolder.appendingPathComponent("one.jpg")) == Data("picture".utf8))
    #expect(await new.save(at: after(days: 21)) == .done(sunday))

    // A folder takes over.
    let folder = try temporaryFolder()
    _ = try await service.choose(folder)
    #expect(await service.save(at: after(days: 22)) == .done(after(days: 22)))

    // A name that wants to leave the folder is ignored.
    var bad = try BackupFile(copy.data)
    bad.photos = ["../evil.jpg": Data("x".utf8)]
    try await new.restore(bad, at: after(days: 23))
    #expect(!FileManager.default.fileExists(atPath: newHome.appendingPathComponent("evil.jpg").path))
  }
  private func temporary(_ name: String) -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + name) }

  private static func fresh(_ store: Store, _ folder: URL) async throws -> BackupService { try await service(store, folder) }

  @Test func fileNames() {
    let name = BackupService.fileName(sunday, "ab12cd34")
    #expect(name == "Eddah-20270103-150000-ab12cd34.json")
    #expect(BackupService.parse(name)?.date == sunday && BackupService.parse(name)?.history == "ab12cd34")
    for bad in ["Eddah.json", "Eddah-1-2-3.json", "notes.txt", "Eddah-20270103-150000-ab12cd34.json.tmp"] { #expect(BackupService.parse(bad) == nil) }
  }

  @Test func csv() throws {
    let store = try makeFullStore()
    let sets = String(decoding: try store.setsCSV { $0 == "machine-hack-squat" ? "هاك, سكوات" : $0 }, as: UTF8.self)
    let lines = sets.components(separatedBy: "\r\n")
    #expect(sets.hasPrefix("\u{FEFF}التاريخ,") && lines.count == 1 + 138 + 1)
    #expect(lines[1] == "2027-01-03 18:03,\"هاك, سكوات\",machine-hack-squat,42.5,kg,42.5,10,,مناسبة,")
    let cardio = String(decoding: try store.cardioCSV { $0 }, as: UTF8.self)
    #expect(cardio.contains(",treadmill-run,steady,45,4.35,6,أقدر أسولف"))
  }
}

@Suite struct UpgradeTests {
  private static func fixture(_ name: String) throws -> Data {
    try Data(contentsOf: #require(Bundle.module.url(forResource: "Fixtures/" + name, withExtension: nil)))
  }

  /// A released version is frozen. Before 1.0 v1 may still change: then run with EDDAH_WRITE_FIXTURES=1 on Linux or a Mac.
  @Test func releasedSchemasNeverChange() throws {
    let queue = try DatabaseQueue()
    try Schema.migrator.migrate(queue, upTo: "v1")
    let sql = try queue.read { try String.fetchAll($0, sql: "SELECT sql FROM sqlite_master WHERE sql IS NOT NULL AND name NOT LIKE 'grdb_%' ORDER BY name").joined(separator: ";\n") }
    if ProcessInfo.processInfo.environment["EDDAH_WRITE_FIXTURES"] != nil {
      let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")
      try Data(sql.utf8).write(to: folder.appendingPathComponent("v1.sql"))
      try makeFullStore().backup(at: after(days: 16)).encoded().write(to: folder.appendingPathComponent("v1.json"))
    }
    #expect(try sql == String(decoding: Self.fixture("v1.sql"), as: UTF8.self))
  }

  /// Add a line for every new version.
  @Test(arguments: ["v1"])
  func everyOldBackupStillOpens(_ version: String) throws {
    let store = try makeStore(), file = try BackupFile(Self.fixture(version + ".json"))
    #expect(file.schema == version)
    try store.restore(file)
    #expect(try store.history(of: "machine-hack-squat").count == 4)
    #expect(try store.db.read { try SetLog.fetchCount($0) } == 138)
    #expect(try store.backup(at: sunday).schema == Schema.migrator.migrations.last)
  }

  /// The way of a future version, with an invented one: as a database on the phone and as a backup.
  @Test func anOlderVersionMovesUp() throws {
    var next = Schema.migrator
    next.registerMigration("invented") { db in
      try db.execute(sql: "ALTER TABLE set_log ADD COLUMN tempo TEXT NOT NULL DEFAULT 'normal'")
      try db.execute(sql: "UPDATE set_log SET amount = amount + 1")
    }
    let path = try temporaryFolder().appendingPathComponent("db.sqlite").path
    do { let old = try makeStore(path); try old.train(1, at: sunday) }
    let upgraded = try Store(path: path, loadTypes: loadTypes, calendar: riyadh, migrator: next)
    #expect(try upgraded.history(of: "machine-hack-squat")[0].sets.map(\.amount) == [11, 11, 11, 11])

    let backup = try BackupFile(makeFullStore().backup(at: sunday).encoded())
    try upgraded.restore(backup, migrator: next)
    #expect(try upgraded.history(of: "machine-hack-squat").count == 4)
    #expect(try upgraded.history(of: "machine-hack-squat")[0].sets[0].amount == 11)
    #expect(try upgraded.db.read { try String.fetchOne($0, sql: "SELECT tempo FROM set_log") } == "normal")
    // The old app refuses the new backup.
    let newer = try upgraded.backup(at: sunday, migrator: next)
    #expect(throws: BackupFile.Failure.newer) { try makeStore().restore(newer) }
  }
}
