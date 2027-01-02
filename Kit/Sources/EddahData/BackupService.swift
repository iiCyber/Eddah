import EddahCore
import Foundation
import GRDB

/// Copies the database into the folder of the user, and says so when it cannot.
public actor BackupService {
  public enum Status: Equatable, Sendable {
    /// No folder was chosen yet. Shown like a failure.
    case noFolder
    case neverDone
    case done(Date)
    /// `last` is the last copy that worked.
    case failed(Problem, last: Date?)
    /// Saved by hand, and trained since then.
    case outdated(last: Date)

    /// The start screen shows a warning.
    public var needsAttention: Bool { if case .done = self { false } else { true } }
  }

  public enum Problem: String, Codable, Equatable, Sendable {
    case folder, writing, photos

    public var text: String {
      switch self {
      case .folder: "ما قدرنا نوصل لمجلد النسخ الاحتياطي. اختره من جديد."
      case .writing: "ما انحفظت النسخة الاحتياطية. تأكد من المساحة والمجلد."
      case .photos: "السجل انحفظ، لكن بعض الصور ما انحفظت."
      }
    }
  }

  /// A backup in the folder.
  public struct Copy: Equatable, Sendable {
    public let date: Date
    /// From this history, and not from another installation that used the same folder.
    public let isOurs: Bool
    public let fileName: String
  }

  // Not in the database: it belongs to this phone and must not be restored on another one.
  private struct State: Codable {
    var folder: BackupFolder?
    var lastSuccess: Date?
    var fingerprint: String?
    var problem: Problem?
    var includesPhotos = true
    // Optional, because version 1.0.0 did not write them.
    /// The fingerprint of the last file that the user saved. Used without a folder.
    var savedByHand: String?
    var isOutdated: Bool?
  }

  /// A whole copy in one file.
  public struct HandCopy: Sendable {
    public let name: String
    public let data: Data
    public let made: Date
    fileprivate let fingerprint: String
  }

  private let store: Store
  private let home: URL
  private var state: State
  private var stateFile: URL { home.appendingPathComponent("backup-state.json") }
  private var safetyFolder: URL { home.appendingPathComponent("before-restore") }
  /// Where the app keeps its photos.
  public nonisolated let photoFolder: URL

  /// `home` is a folder inside the app.
  public init(store: Store, home: URL) throws {
    self.store = store
    self.home = home
    photoFolder = home.appendingPathComponent("photos")
    try FileManager.default.createDirectory(at: photoFolder, withIntermediateDirectories: true)
    let file = home.appendingPathComponent("backup-state.json")
    // A damaged file means choosing the folder again, which the status shows.
    state = (try? JSONDecoder().decode(State.self, from: Data(contentsOf: file))) ?? State()
  }

  public var status: Status {
    guard state.folder != nil else {
      guard state.savedByHand != nil, let last = state.lastSuccess else { return .noFolder }
      return state.isOutdated == true ? .outdated(last: last) : .done(last)
    }
    if let problem = state.problem { return .failed(problem, last: state.lastSuccess) }
    return state.lastSuccess.map { .done($0) } ?? .neverDone
  }
  public var folderName: String? { state.folder?.name }
  public var includesPhotos: Bool { state.includesPhotos }

  public func setIncludesPhotos(_ value: Bool) throws {
    state.includesPhotos = value
    try saveState()
  }

  /// Returns the copies that are already there. With copies that are not ours, offer a restore before anything else.
  public func choose(_ url: URL) throws -> [Copy] {
    var folder = try BackupFolder(url)
    let copies = try folder.open(list)
    state.folder = folder
    (state.fingerprint, state.problem, state.lastSuccess, state.savedByHand, state.isOutdated) = (nil, nil, nil, nil, nil)
    try saveState()
    return copies
  }

  // MARK: Saving

  /// After every session and every change of a plan, and when the app opens. Without changes it only
  /// checks the folder, so a folder that is gone is noticed.
  @discardableResult
  public func save(at now: Date) -> Status {
    guard var folder = state.folder else {
      // Only the user can save it now, so find out whether that is needed.
      if let saved = state.savedByHand {
        state.isOutdated = (try? store.backup(at: now).fingerprint(withSettings: false)) != saved
        try? saveState()
      }
      return status
    }
    do {
      let file = try store.backup(at: now), fingerprint = try file.fingerprint(), data = try file.encoded()
      let history = try historyID()
      var photosFailed = false
      try folder.open { url in
        let isSaved = fingerprint == state.fingerprint && state.lastSuccess.map {
          FileManager.default.fileExists(atPath: url.appendingPathComponent(Self.fileName($0, history)).path) } == true
        if !isSaved {
          let target = url.appendingPathComponent(Self.fileName(now, history))
          try SharedFile.write(data, to: target)
          guard try SharedFile.read(target) == data else { throw CocoaError(.fileWriteUnknown) }
          state.lastSuccess = now
          state.fingerprint = fingerprint
          removeExpired(in: url)
        }
        if state.includesPhotos { photosFailed = !copyPhotos(from: photoFolder, to: url.appendingPathComponent("photos")) }
      }
      state.folder = folder
      state.problem = photosFailed ? .photos : nil
    } catch BackupFolder.Failure.unreachable { state.problem = .folder } catch { state.problem = .writing }
    do { try saveState() } catch { state.problem = .writing }
    return status
  }

  private func removeExpired(in url: URL) {
    guard let ours = try? list(url).filter(\.isOurs) else { return }
    let expired = BackupRetention.expired(ours.map(\.date), calendar: store.calendar)
    for copy in ours where expired.contains(copy.date) { try? FileManager.default.removeItem(at: url.appendingPathComponent(copy.fileName)) }
  }

  /// Copies what is missing. Photos never change, and none is deleted.
  private func copyPhotos(from source: URL, to target: URL) -> Bool {
    do {
      let files = FileManager.default
      let names = try files.contentsOfDirectory(atPath: source.path).filter { !$0.hasPrefix(".") }
      guard !names.isEmpty else { return true }
      try files.createDirectory(at: target, withIntermediateDirectories: true)
      for name in names where !files.fileExists(atPath: target.appendingPathComponent(name).path) {
        try SharedFile.write(SharedFile.read(source.appendingPathComponent(name)), to: target.appendingPathComponent(name))
      }
      return true
    } catch { return false }
  }

  // MARK: Saving by hand

  /// For a phone on which iOS gives the app no folder, because of how it was signed.
  public func handCopy(at now: Date) throws -> HandCopy {
    var file = try store.backup(at: now)
    let fingerprint = try file.fingerprint(withSettings: false)
    if state.includesPhotos {
      var photos: [String: Data] = [:]
      for name in try store.photoNames() { photos[name] = try? Data(contentsOf: photoFolder.appendingPathComponent(name)) }
      if !photos.isEmpty { file.photos = photos }
    }
    return HandCopy(name: Self.fileName(now, try historyID()), data: try file.encoded(), made: now, fingerprint: fingerprint)
  }

  /// iOS said that the file is saved.
  public func saved(_ copy: HandCopy) throws {
    guard state.folder == nil else { return }
    (state.savedByHand, state.lastSuccess, state.isOutdated) = (copy.fingerprint, copy.made, false)
    try saveState()
  }

  // MARK: Restoring

  /// Newest first.
  public func copies() throws -> [Copy] {
    guard var folder = state.folder else { throw BackupFolder.Failure.unreachable }
    return try folder.open(list)
  }

  public func read(_ copy: Copy) throws -> BackupFile {
    guard var folder = state.folder else { throw BackupFolder.Failure.unreachable }
    return try folder.open { try BackupFile(SharedFile.read($0.appendingPathComponent(copy.fileName))) }
  }

  /// A file that the user picked.
  public nonisolated func read(_ url: URL) throws -> BackupFile {
    #if canImport(Darwin)
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    #endif
    return try BackupFile(SharedFile.read(url))
  }

  /// Saves what is there now inside the app, and then replaces it. Returns how many photos could not be found.
  /// `isSaved` means that the user has this file outside of the app.
  @discardableResult
  public func restore(_ file: BackupFile, at now: Date, isSaved: Bool = false) throws -> Int {
    try FileManager.default.createDirectory(at: safetyFolder, withIntermediateDirectories: true)
    try store.backup(at: now).encoded().write(to: safetyFolder.appendingPathComponent(Self.fileName(now, try historyID())), options: .atomic)
    try store.restore(file)
    // A name is never a path.
    for (name, data) in file.photos ?? [:] where !name.contains("/") && !name.hasPrefix(".") && !name.isEmpty {
      try? data.write(to: photoFolder.appendingPathComponent(name), options: .atomic)
    }
    if var folder = state.folder {
      _ = try? folder.open { copyPhotos(from: $0.appendingPathComponent("photos"), to: photoFolder) }
    }
    if isSaved && state.folder == nil {
      (state.savedByHand, state.lastSuccess, state.isOutdated) = (try store.backup(at: now).fingerprint(withSettings: false), file.created, false)
      try saveState()
    }
    return try store.photoNames().filter { !FileManager.default.fileExists(atPath: photoFolder.appendingPathComponent($0).path) }.count
  }

  /// What was there before each restore, oldest first.
  public func safetyCopies() -> [URL] {
    ((try? FileManager.default.contentsOfDirectory(at: safetyFolder, includingPropertiesForKeys: nil)) ?? [])
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
  }

  /// When a file with our kind of name was made.
  public nonisolated static func date(of fileName: String) -> Date? { parse(fileName)?.date }

  // MARK: Files

  private func historyID() throws -> String { try store.setting(.historyID) ?? "" }
  private func saveState() throws { try JSONEncoder().encode(state).write(to: stateFile, options: .atomic) }

  private func list(_ url: URL) throws -> [Copy] {
    let history = try historyID()
    return try FileManager.default.contentsOfDirectory(atPath: url.path).compactMap { name in
      Self.parse(name).map { Copy(date: $0.date, isOurs: $0.history == history, fileName: name) }
    }.sorted { ($0.date, $0.fileName) > ($1.date, $1.fileName) }
  }

  private static var utc: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
  }

  /// Eddah-20270105-183000-1a2b3c4d.json, in UTC.
  static func fileName(_ date: Date, _ history: String) -> String {
    let c = utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    func pad(_ n: Int?, _ length: Int = 2) -> String { let text = "\(n ?? 0)"; return String(repeating: "0", count: max(0, length - text.count)) + text }
    return "Eddah-\(pad(c.year, 4))\(pad(c.month))\(pad(c.day))-\(pad(c.hour))\(pad(c.minute))\(pad(c.second))-\(history).json"
  }

  static func parse(_ name: String) -> (date: Date, history: String)? {
    guard name.hasSuffix(".json") else { return nil }
    let parts = name.dropLast(5).split(separator: "-", omittingEmptySubsequences: false)
    guard parts.count == 4, parts[0] == "Eddah", parts[1].count == 8, parts[2].count == 6, let day = Int(parts[1]), let time = Int(parts[2]) else { return nil }
    let components = DateComponents(year: day / 10_000, month: day / 100 % 100, day: day % 100, hour: time / 10_000, minute: time / 100 % 100, second: time % 100)
    return utc.date(from: components).map { ($0, String(parts[3])) }
  }
}

extension Store {
  func photoNames() throws -> [String] {
    try db.read { try BodyLog.filter(Column("photo") != nil).fetchAll($0).compactMap(\.photo) }
  }
}
