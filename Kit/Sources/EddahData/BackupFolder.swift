import Foundation

/// The folder the user chose. On the iPhone it is remembered as a bookmark, which also works after a restart
/// and when the folder was moved.
public struct BackupFolder: Codable, Equatable, Sendable {
  public enum Failure: Error, Equatable { case unreachable }

  public var name: String
  private var bookmark: Data?
  private var path: String?

  /// Call it with the URL of the document picker, while that one is open.
  public init(_ url: URL) throws {
    name = url.lastPathComponent
    #if canImport(Darwin)
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    bookmark = try url.bookmarkData()
    #else
    path = url.path
    #endif
  }

  /// Opens the folder for `body`. Updates the bookmark when iOS asks for it.
  mutating func open<T>(_ body: (URL) throws -> T) throws -> T {
    #if canImport(Darwin)
    var isStale = false
    guard let bookmark, let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale) else { throw Failure.unreachable }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    #else
    guard let path else { throw Failure.unreachable }
    let url = URL(fileURLWithPath: path)
    #endif
    // A deleted folder can still be found, in the trash.
    var isFolder: ObjCBool = false
    guard !url.pathComponents.contains(".Trash"), FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue
      else { throw Failure.unreachable }
    #if canImport(Darwin)
    if isStale, let fresh = try? url.bookmarkData() { self.bookmark = fresh }
    name = url.lastPathComponent
    #endif
    return try body(url)
  }
}

/// Files in iCloud Drive are shared with the system that syncs them, so they are read and written in turns.
enum SharedFile {
  static func read(_ url: URL) throws -> Data {
    #if canImport(Darwin)
    var failure: NSError?, result: Result<Data, any Error>?
    NSFileCoordinator().coordinate(readingItemAt: url, error: &failure) { url in result = Result { try Data(contentsOf: url) } }
    if let failure { throw failure }
    return try result?.get() ?? { throw BackupFolder.Failure.unreachable }()
    #else
    return try Data(contentsOf: url)
    #endif
  }

  /// Writes a temporary file and then puts it in its place.
  static func write(_ data: Data, to url: URL) throws {
    #if canImport(Darwin)
    var failure: NSError?, result: Result<Void, any Error>?
    NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &failure) { url in
      result = Result { try data.write(to: url, options: .atomic) }
    }
    if let failure { throw failure }
    guard let result else { throw BackupFolder.Failure.unreachable }
    try result.get()
    #else
    try data.write(to: url, options: .atomic)
    #endif
  }
}
