import EddahCore
import Foundation
import GRDB

/// Everything in the database as JSON: every table with its columns and rows.
///
/// `schema` is the last migration. A restore rebuilds that version, fills it and then migrates it, so an old
/// backup takes exactly the same way as an old database.
public struct BackupFile: Codable, Equatable, Sendable {
  public static let currentFormat = 1

  public struct Table: Codable, Equatable, Sendable {
    var columns: [String]
    var rows: [[Value]]
  }

  enum Value: Codable, Equatable, Sendable {
    case null, int(Int64), real(Double), text(String)

    init(from decoder: any Decoder) throws {
      let value = try decoder.singleValueContainer()
      if value.decodeNil() { self = .null }
      else if let int = try? value.decode(Int64.self) { self = .int(int) }
      else if let real = try? value.decode(Double.self) { self = .real(real) }
      else { self = .text(try value.decode(String.self)) }
    }
    func encode(to encoder: any Encoder) throws {
      var value = encoder.singleValueContainer()
      switch self {
      case .null: try value.encodeNil()
      case .int(let int): try value.encode(int)
      case .real(let real): try value.encode(real)
      case .text(let text): try value.encode(text)
      }
    }
    init(_ value: DatabaseValue) throws {
      switch value.storage {
      case .null: self = .null
      case .int64(let int): self = .int(int)
      case .double(let real): self = .real(real)
      case .string(let text): self = .text(text)
      case .blob: throw Failure.unreadable
      }
    }
    var databaseValue: DatabaseValue {
      switch self {
      case .null: .null
      case .int(let int): int.databaseValue
      case .real(let real): real.databaseValue
      case .text(let text): text.databaseValue
      }
    }
  }

  public enum Failure: Error, Equatable {
    /// Not a backup, or damaged.
    case unreadable
    /// Written by a newer version of the app.
    case newer
  }

  public var format: Int
  public var created: Date
  public var schema: String
  public var tables: [String: Table]
  /// The pictures themselves, only in a file that the user saves by hand. There is no folder next to it.
  public var photos: [String: Data]?

  // MARK: Reading and writing

  private static let coders: (JSONEncoder, JSONDecoder) = {
    let encoder = JSONEncoder(), decoder = JSONDecoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    encoder.dateEncodingStrategy = .iso8601
    decoder.dateDecodingStrategy = .iso8601
    return (encoder, decoder)
  }()

  public func encoded() throws -> Data { try Self.coders.0.encode(self) }

  public init(_ data: Data) throws {
    struct Head: Decodable { let format: Int }
    guard let head = try? Self.coders.1.decode(Head.self, from: data) else { throw Failure.unreadable }
    guard head.format <= Self.currentFormat else { throw Failure.newer }
    guard let file = try? Self.coders.1.decode(Self.self, from: data) else { throw Failure.unreadable }
    self = file
  }

  init(of db: Database, migrator: DatabaseMigrator, created: Date) throws {
    format = Self.currentFormat
    self.created = created
    schema = try migrator.completedMigrations(db).last ?? ""
    tables = [:]
    for name in try Self.tableNames(db) {
      let key = try db.primaryKey(name).columns.map { "\"\($0)\"" }.joined(separator: ", ")
      let columns = try db.columns(in: name).map(\.name)
      let rows = try Row.fetchAll(db, sql: "SELECT * FROM \"\(name)\" ORDER BY \(key)")
      tables[name] = Table(columns: columns, rows: try rows.map { try $0.databaseValues.map(Value.init) })
    }
  }

  static func tableNames(_ db: Database) throws -> [String] {
    try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name <> 'grdb_migrations' ORDER BY name")
  }

  /// The same for two files with the same content, whenever they were made.
  func fingerprint(withSettings: Bool = true) throws -> String {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in try Self.coders.0.encode(withSettings ? tables : tables.filter { $0.key != "setting" }) { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
    return String(hash, radix: 16)
  }

  // MARK: Restoring

  /// This backup as a database of the newest version, in memory. It fails without touching anything else.
  func rebuilt(migrator: DatabaseMigrator) throws -> DatabaseQueue {
    guard migrator.migrations.contains(schema) else { throw schema.isEmpty ? Failure.unreadable : Failure.newer }
    let scratch = try DatabaseQueue()
    try migrator.migrate(scratch, upTo: schema)
    do {
      try scratch.write { db in
        guard try Set(Self.tableNames(db)) == Set(tables.keys) else { throw Failure.unreadable }
        try fill(db)
      }
    } catch is DatabaseError { throw Failure.unreadable }
    try migrator.migrate(scratch)
    return scratch
  }

  /// Replaces every row. Runs in the transaction of the caller.
  func fill(_ db: Database) throws {
    try db.execute(sql: "PRAGMA defer_foreign_keys = ON")
    let names = try Self.tableNames(db)
    for name in names { try db.execute(sql: "DELETE FROM \"\(name)\"") }
    for name in names {
      guard let table = tables[name], !table.rows.isEmpty else { continue }
      guard try Set(db.columns(in: name).map(\.name)) == Set(table.columns) else { throw Failure.unreadable }
      let columns = table.columns.map { "\"\($0)\"" }.joined(separator: ", ")
      let marks = Array(repeating: "?", count: table.columns.count).joined(separator: ", ")
      let insert = try db.makeStatement(sql: "INSERT INTO \"\(name)\" (\(columns)) VALUES (\(marks))")
      for row in table.rows {
        guard row.count == table.columns.count else { throw Failure.unreadable }
        try insert.execute(arguments: StatementArguments(row.map(\.databaseValue)))
      }
    }
    try db.checkForeignKeys()
  }
}

/// What is inside a backup, to show before a restore.
public struct BackupSummary: Equatable, Sendable {
  public var created: Date
  public var sessions, sets, cardio, photos: Int
  public var firstSession, lastSession: Date?
  public var plans: [String]
}

extension Store {
  /// The content of the database now.
  public func backup(at now: Date, migrator: DatabaseMigrator = Schema.migrator) throws -> BackupFile {
    try db.read { try BackupFile(of: $0, migrator: migrator, created: now) }
  }

  public static func summary(of file: BackupFile, migrator: DatabaseMigrator = Schema.migrator) throws -> BackupSummary {
    try file.rebuilt(migrator: migrator).read { db in
      BackupSummary(created: file.created, sessions: try Session.fetchCount(db), sets: try SetLog.filter(!Column("is_warmup")).fetchCount(db),
                    cardio: try CardioLog.fetchCount(db), photos: try BodyLog.filter(Column("photo") != nil).fetchCount(db),
                    firstSession: try Date.fetchOne(db, sql: "SELECT min(started_at) FROM session"),
                    lastSession: try Date.fetchOne(db, sql: "SELECT max(started_at) FROM session"),
                    plans: try String.fetchAll(db, sql: "SELECT name FROM plan ORDER BY position"))
    }
  }

  /// Replaces everything with the backup, or changes nothing at all.
  public func restore(_ file: BackupFile, migrator: DatabaseMigrator = Schema.migrator) throws {
    let newest = try file.rebuilt(migrator: migrator).read { try BackupFile(of: $0, migrator: migrator, created: file.created) }
    try db.write { try newest.fill($0) }
  }

  // MARK: CSV

  /// Every set, for a spreadsheet. `name` gives the Arabic name of an exercise.
  public func setsCSV(name: (String) -> String) throws -> Data {
    let rows = try db.read { try SetLog.order(Column("logged_at"), Column("id")).fetchAll($0) }
    return csv(["التاريخ", "التمرين", "المعرف", "الوزن", "الوحدة", "الوزن بالكيلو", "العدات", "الثواني", "الشعور", "إحماء"], rows.map { row in
      [stamp(row.loggedAt), name(row.exerciseId), row.exerciseId, number(row.weight), row.weightUnit?.rawValue ?? "", number(row.weightKg),
       row.amountUnit == .reps ? "\(row.amount)" : "", row.amountUnit == .seconds ? "\(row.amount)" : "",
       row.feel.map { switch $0 { case .easy: "سهلة"; case .right: "مناسبة"; case .hard: "صعبة" } } ?? "", row.isWarmup ? "نعم" : ""]
    })
  }

  public func cardioCSV(name: (String) -> String) throws -> Data {
    let rows = try db.read { try CardioLog.order(Column("logged_at"), Column("id")).fetchAll($0) }
    return csv(["التاريخ", "الجهاز", "البرنامج", "الدقايق", "المسافة كم", "أعلى مستوى", "الشدة"], rows.map { row in
      [stamp(row.loggedAt), name(row.exerciseId), row.program ?? "", number((Double(row.seconds) / 6).rounded() / 10), number(row.distanceKm), number(row.peak),
       row.effort.map { switch $0 { case .talk: "أقدر أسولف"; case .broken: "كلمات متقطعة"; case .none: "ما أقدر أتكلم" } } ?? ""]
    })
  }

  private func stamp(_ date: Date) -> String {
    let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    func two(_ n: Int?) -> String { (n ?? 0) < 10 ? "0\(n ?? 0)" : "\(n ?? 0)" }
    return "\(c.year ?? 0)-\(two(c.month))-\(two(c.day)) \(two(c.hour)):\(two(c.minute))"
  }
  private func number(_ value: Double?) -> String {
    guard let value else { return "" }
    let rounded = (value * 1000).rounded() / 1000
    return rounded == rounded.rounded() ? "\(Int(rounded))" : "\(rounded)"
  }
  private func csv(_ header: [String], _ rows: [[String]]) -> Data {
    let lines = ([header] + rows).map { $0.map { field in
      field.contains(where: { ",\"\n\r".contains($0) }) ? "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : field
    }.joined(separator: ",") }
    // The mark at the start makes Excel read Arabic.
    return Data(("\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n").utf8)
  }
}
