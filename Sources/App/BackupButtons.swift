import EddahData
import SwiftUI
import UniformTypeIdentifiers

/// What the signing tool did to the app.
enum Signing {
  static let expectedID = "com.iicyber.eddah"
  static var bundleID: String { Bundle.main.bundleIdentifier ?? "-" }
  static var changedID: Bool { bundleID != expectedID }

  /// The ID that the certificate gave to the app, without the team. Nil when nothing is signed, as in the simulator.
  static let signedID: String? = {
    guard let url = Bundle.main.executableURL, let file = try? FileHandle(forReadingFrom: url), let size = try? file.seekToEnd() else { return nil }
    defer { try? file.close() }
    // The signature is the end of the program, and the entitlements are plain text inside it.
    try? file.seek(toOffset: size > 2_000_000 ? size - 2_000_000 : 0)
    guard let data = try? file.readToEnd(), let key = data.range(of: Data("<key>application-identifier</key>".utf8)),
          let start = data.range(of: Data("<string>".utf8), in: key.upperBound..<data.endIndex),
          let end = data.range(of: Data("</string>".utf8), in: start.upperBound..<data.endIndex),
          let id = String(data: data[start.upperBound..<end.lowerBound], encoding: .utf8), let dot = id.firstIndex(of: ".") else { return nil }
    return String(id[id.index(after: dot)...])
  }()

  /// With another ID in the signature, the "Open" button of Files does nothing for a folder. Saving and opening one file still work.
  static let canPickFolders: Bool = {
    if ProcessInfo.processInfo.environment["EDDAH_BY_HAND"] != nil { return false }
    guard let signedID else { return true }
    return signedID.hasSuffix("*") || signedID == bundleID
  }()
  static let noFolders = "توقيع التطبيق على جوالك ما يسمح له يكتب في مجلد تلقائيًا، فالنسخ يدوي: ضغطة، وتحفظ الملف في iCloud Drive."
}

struct SoftLabel: View {
  let title: String
  init(_ title: String) { self.title = title }
  var body: some View {
    Text(title).font(.heading(20)).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(Color.deepGreen).frame(maxWidth: .infinity, minHeight: 48).background(Color.soft, in: RoundedRectangle(cornerRadius: 20))
  }
}

private extension View {
  /// On the button itself, because an alert of the screen behind a sheet would stay hidden.
  func problem(_ text: Binding<String?>) -> some View {
    alert("صار خطأ", isPresented: Binding { text.wrappedValue != nil } set: { if !$0 { text.wrappedValue = nil } }) { Button("طيب") {} } message: { Text(text.wrappedValue ?? "") }
  }
}

/// Opens the picker of iOS for a folder.
struct FolderButton<Label: View>: View {
  @Environment(AppModel.self) private var model
  /// An older history is in the folder.
  var found: () -> Void = {}
  @ViewBuilder let label: Label
  @State private var picks = false
  @State private var problem: String?
  var body: some View {
    Button { if let folder = model.testFolder { choose(.success(folder)) } else { picks = true } } label: { label.contentShape(Rectangle()) }
      .accessibilityIdentifier("choose-folder")
      .fileImporter(isPresented: $picks, allowedContentTypes: [.folder]) { choose($0) }
      .problem($problem)
  }
  private func choose(_ result: Result<URL, any Error>) {
    Task {
      do { if try await model.chooseBackupFolder(result.get()) { found() } }
      catch { problem = "ما قدرنا نستخدم هالمجلد. جرّب مجلد ثاني، أو احفظ نسخة بنفسك.\n\(error.localizedDescription)" }
    }
  }
}

private struct Document: FileDocument {
  static let readableContentTypes = [UTType.json]
  let data: Data
  init(_ data: Data) { self.data = data }
  init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// Saves everything as one file, where the user wants it.
struct SaveCopyButton<Label: View>: View {
  @Environment(AppModel.self) private var model
  @ViewBuilder let label: Label
  @State private var copy: BackupService.HandCopy?
  @State private var shows = false
  @State private var problem: String?
  var body: some View {
    Button {
      Task {
        do { copy = try await model.handCopy(); shows = true } catch { problem = "ما قدرنا نجهز النسخة.\n\(error.localizedDescription)" }
      }
    } label: { label.contentShape(Rectangle()) }
      .accessibilityIdentifier("save-copy")
      .fileExporter(isPresented: $shows, document: copy.map { Document($0.data) }, contentType: .json, defaultFilename: copy?.name) { result in
        guard let copy else { return }
        Task {
          do { _ = try result.get(); try await model.saved(copy) } catch { problem = "ما انحفظت النسخة. جرّب مكان ثاني.\n\(error.localizedDescription)" }
        }
      }
      .problem($problem)
  }
}

/// A file as a copy inside the app. `fileImporter` opens the original, and that also fails with another ID in the signature.
struct FilePicker: UIViewControllerRepresentable {
  let types: [UTType]
  let picked: (URL) -> Void
  func makeCoordinator() -> Coordinator { Coordinator(picked) }
  func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
    picker.delegate = context.coordinator
    return picker
  }
  func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

  final class Coordinator: NSObject, UIDocumentPickerDelegate {
    let picked: (URL) -> Void
    init(_ picked: @escaping (URL) -> Void) { self.picked = picked }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { if let url = urls.first { picked(url) } }
  }
}

/// After a session: one tap when saving is up to the user.
struct NoBackupNote: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    if let status = model.backup, status.needsAttention {
      VStack(alignment: .leading, spacing: 10) {
        Label("الجلسة محفوظة بالجوال، بس بدون نسخة احتياطية.", systemImage: "exclamationmark.triangle.fill").font(.textMedium(15))
        if model.backupFolder == nil { SaveCopyButton { SoftLabel("احفظ نسخة") }.buttonStyle(.plain) }
      }
      .padding(.bottom, 12)
    }
  }
}
