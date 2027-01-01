import EddahCore
import EddahData
import SwiftUI
import UniformTypeIdentifiers

/// The backup first: it is what saves the history when the signing changes.
struct SettingsScreen: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var showsCopies = false
  @State private var levels: CardioMachine?
  @State private var exported: Exported?
  @State private var ramadan = false

  struct Exported: Identifiable { let urls: [URL]; var id: String { urls.map(\.lastPathComponent).joined() } }

  var body: some View {
    NavigationStack {
      List {
        if Signing.changedID { Section { Label("أداة التوقيع غيّرت معرف التطبيق إلى \(Signing.bundleID). ثبّته على \(Signing.expectedID)، أو التحديث الجاي ينزل كتطبيق ثاني بدون سجلك.", systemImage: "exclamationmark.triangle.fill") } }
        backup
        Section("التمرين") {
          ForEach([CardioMachine.treadmill, .elliptical], id: \.self) { machine in
            row("مستويات الكارديو على \(machine.name)", "figure.run") { levels = machine }.accessibilityIdentifier("levels-\(machine.rawValue)")
          }
          Toggle(isOn: Binding { !model.silentCoach } set: { _ in model.toggleCoach() }) { Label("صوت الكارديو", systemImage: "speaker.wave.2") }.accessibilityIdentifier("voice")
          if model.ramadan == nil { row("شغّل وضع رمضان", "moon") { ramadan = true }.accessibilityIdentifier("ramadan") }
          else { row("أوقف وضع رمضان", "moon.fill") { model.endRamadan() }.accessibilityIdentifier("ramadan") }
        }
        Section {
          NavigationLink { AboutScreen() } label: { Label("الإصدار والرخص", systemImage: "info.circle") }.accessibilityIdentifier("about")
        } footer: { Text("كل بياناتك في جوالك وفي مجلد النسخ اللي تختاره. التطبيق ما يتصل بالإنترنت.") }
      }
      .font(.text(17))
      .foregroundStyle(Color.ink)
      .scrollContentBackground(.hidden)
      .background(Color.page)
      .navigationTitle("الإعدادات")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("تم") { dismiss() } } }
      .confirmationDialog("وضع رمضان", isPresented: $ramadan, titleVisibility: .visible) {
        Button("جدول البيت") { model.startRamadan(.home) }
        Button("توقف كامل") { model.startRamadan(.pause) }
        Button("إلغاء", role: .cancel) {}
      } message: { Text("الأيام الفايتة ما تنحسب غياب، وترجع بالتدريج بعده.") }
    }
    .tint(.action)
    .sheet(item: $levels) { LevelsEditor(machine: $0, starts: false) {} }
    .sheet(isPresented: $showsCopies) { RestoreSheet() }
    .sheet(item: $exported) { ShareSheet(urls: $0.urls).presentationDetents([.medium, .large]) }
  }

  // MARK: Backup

  @ViewBuilder private var backup: some View {
    Section {
      VStack(alignment: .leading, spacing: 4) {
        Label(status.0, systemImage: status.1).font(.textBold(17)).foregroundStyle(model.backup?.needsAttention == false ? Color.deepGreen : .wrongInk)
        if let detail = status.2 { Text(detail).font(.text(15)).foregroundStyle(Color.inkSecondary) }
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("backup-status")
      if let folder = model.backupFolder { LabeledContent("المجلد", value: folder) }
      FolderButton { showsCopies = true } label: { Label(model.backupFolder == nil ? "اختر مجلد" : "غيّر المجلد", systemImage: "folder") }
      if model.backupFolder != nil {
        row("انسخ الحين", "arrow.clockwise") { Task { await model.saveBackup() } }.accessibilityIdentifier("backup-now")
        Toggle(isOn: Binding { model.copiesPhotos } set: { model.setCopiesPhotos($0) }) { Label("انسخ صور الجسم بعد", systemImage: "photo") }.accessibilityIdentifier("copy-photos")
      }
      row("استرجع نسخة", "arrow.counterclockwise") { showsCopies = true }.accessibilityIdentifier("restore")
    } header: { Text("النسخ الاحتياطي") } footer: {
      Text("تنحفظ نسخة بعد كل جلسة وكل تعديل. نحتفظ بآخر 10 نسخ وآخر نسخة من كل شهر.")
    }
    Section {
      row("صدّر نسخة كاملة", "square.and.arrow.up") { exported = model.export(csv: false).map(Exported.init) }.accessibilityIdentifier("export")
      row("صدّر جداول CSV", "tablecells") { exported = model.export(csv: true).map(Exported.init) }.accessibilityIdentifier("export-csv")
    } footer: { Text("النسخة الكاملة للاسترجاع. وملفات CSV تفتحها في Excel أو Numbers.") }
  }

  private var status: (String, String, String?) {
    switch model.backup {
    case .done(let date): ("منسوخ", "checkmark.circle.fill", "آخر نسخة ناجحة: \(dayAndTime(date))")
    case .failed(let problem, let last): (problem.text, "exclamationmark.triangle.fill", last.map { "آخر نسخة ناجحة: \(dayAndTime($0))" })
    case .noFolder: ("النسخ مو مفعّل", "exclamationmark.triangle.fill", "لو انحذف التطبيق يروح سجلك.")
    case .neverDone, nil: ("ما فيه نسخة للحين", "exclamationmark.triangle.fill", nil)
    }
  }

  private func row(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
    Button(action: action) { Label(title, systemImage: icon).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }
  }
}

enum Signing {
  static let expectedID = "com.iicyber.eddah"
  static var bundleID: String { Bundle.main.bundleIdentifier ?? "-" }
  static var changedID: Bool { bundleID != expectedID }
}

/// Opens the picker of iOS for a folder.
struct FolderButton<Label: View>: View {
  @Environment(AppModel.self) private var model
  /// An older history is in the folder.
  var found: () -> Void = {}
  @ViewBuilder let label: Label
  @State private var picks = false
  var body: some View {
    Button {
      // The tests cannot use the picker, it is another app.
      if let folder = model.testFolder { choose(.success(folder)) } else { picks = true }
    } label: { label.contentShape(Rectangle()) }
      .accessibilityIdentifier("choose-folder")
      .fileImporter(isPresented: $picks, allowedContentTypes: [.folder]) { choose($0) }
  }
  private func choose(_ result: Result<URL, any Error>) { Task { if await model.chooseBackupFolder(result) { found() } } }
}

private struct ShareSheet: UIViewControllerRepresentable {
  let urls: [URL]
  func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: urls, applicationActivities: nil) }
  func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: Restore

/// Shows what is in a copy before anything happens.
struct RestoreSheet: View {
  struct Found: Identifiable { let id = UUID(); let file: BackupFile; let summary: BackupSummary }

  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var copies: [BackupService.Copy] = []
  @State private var undo: [URL] = []
  @State private var found: Found?
  @State private var problem: String?
  @State private var picks = false
  @State private var isWorking = false
  @State private var result: String?

  var body: some View {
    Sheet(title: "استرجع نسخة") {
      if let result {
        Label("رجع سجلك", systemImage: "checkmark.circle.fill").font(.heading(24)).foregroundStyle(Color.deepGreen).accessibilityIdentifier("restored")
        Text(result).font(.text(17))
        MainButton("تم") { dismiss(); model.screen = .home }.accessibilityIdentifier("restore-done")
      } else if let found {
        content(found.summary)
        Text("يستبدل كل اللي في التطبيق الحين. نحفظ نسخة من الوضع الحالي أول، وتلقاها هنا لو غيّرت رأيك.").font(.text(16))
        if model.open != nil { Label("عندك جلسة مفتوحة، وبتنستبدل.", systemImage: "exclamationmark.triangle.fill").font(.textBold(16)) }
        MainButton(isWorking ? "لحظة" : "استرجع هالنسخة") { restore(found.file) }.disabled(isWorking).accessibilityIdentifier("restore-now")
        MainButton("ارجع", look: .soft) { self.found = nil }.disabled(isWorking)
      } else {
        if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill").font(.textBold(16)).foregroundStyle(Color.wrongInk).accessibilityIdentifier("restore-problem") }
        if copies.isEmpty {
          Text(model.backupFolder == nil ? "اختر المجلد اللي فيه نسخك، أو ملف نسخة واحد." : "ما لقينا نسخ في مجلد \(model.backupFolder ?? "").").font(.text(17))
        } else {
          Text("في مجلد \(model.backupFolder ?? "")").font(.heading(20))
          VStack(spacing: 0) {
            ForEach(copies, id: \.fileName) { copy in
              line(dayAndTime(copy.date), copy.isOurs ? "من سجلك الحالي" : "من سجل ثاني، مثل تثبيت قديم", "copy") { read { try await model.read(copy) } }
            }
          }
          .padding(.horizontal, 16).card()
        }
        FolderButton { Text(model.backupFolder == nil ? "اختر مجلد" : "اختر مجلد ثاني").font(.heading(20)).foregroundStyle(Color.deepGreen).frame(maxWidth: .infinity, minHeight: 56)
          .background(Color.soft, in: RoundedRectangle(cornerRadius: 20)) }
          .buttonStyle(.plain)
        MainButton("اختر ملف", look: .soft, height: 56) { picks = true }.accessibilityIdentifier("choose-file")
        if !undo.isEmpty {
          Text("قبل آخر استرجاع").font(.heading(20)).padding(.top, 8)
          VStack(spacing: 0) {
            ForEach(undo.reversed(), id: \.self) { url in line(model.date(of: url).map(dayAndTime) ?? url.lastPathComponent, "الوضع قبل الاسترجاع", "undo") { read { try model.read(url) } } }
          }
          .padding(.horizontal, 16).card()
        }
      }
    }
    .task(id: model.folderChoices) { await load() }
    .fileImporter(isPresented: $picks, allowedContentTypes: [.json]) { result in read { try model.read(result.get()) } }
    .interactiveDismissDisabled(isWorking)
  }

  private func load() async {
    undo = await model.safetyCopies()
    do { copies = try await model.copies() } catch { copies = []; problem = "ما قدرنا نوصل لمجلد النسخ. اختره من جديد." }
  }

  private func line(_ title: String, _ detail: String?, _ id: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 1) {
        Text(title).font(.textBold(17))
        if let detail { Text(detail).font(.text(14)).foregroundStyle(Color.inkSecondary) }
      }
      .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
      .overlay(alignment: .bottom) { Color.line.frame(height: 1) }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(id)
  }

  @ViewBuilder private func content(_ summary: BackupSummary) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("نسخة \(dayAndTime(summary.created))").font(.heading(22)).accessibilityIdentifier("copy-title")
      LabeledContent("الجلسات", value: "\(summary.sessions)").accessibilityIdentifier("copy-sessions")
      LabeledContent("المجموعات", value: "\(summary.sets)")
      LabeledContent("مرات الكارديو", value: "\(summary.cardio)")
      if summary.photos > 0 { LabeledContent("الصور", value: "\(summary.photos)") }
      if let first = summary.firstSession, let last = summary.lastSession { LabeledContent("الفترة", value: "\(day(first)) إلى \(day(last))") }
      LabeledContent("الجداول", value: summary.plans.joined(separator: "، "))
    }
    .font(.text(16)).padding(16).card()
  }

  private func read(_ body: @escaping () async throws -> BackupFile) {
    Task {
      do {
        let file = try await body()
        found = Found(file: file, summary: try Store.summary(of: file))
        problem = nil
      } catch BackupFile.Failure.newer { problem = "هالنسخة من إصدار أحدث. حدّث التطبيق أول." }
      catch BackupFile.Failure.unreadable { problem = "هالملف خربان أو مو نسخة من عدّة." }
      catch { problem = "ما قدرنا نفتح الملف.\n\(error.localizedDescription)" }
    }
  }

  private func restore(_ file: BackupFile) {
    isWorking = true
    Task {
      if let missing = await model.restore(file) {
        result = missing == 0 ? "كل البيانات رجعت مثل ما كانت في النسخة." : "البيانات رجعت، بس \(count(missing, "صورة وحدة", "صورتين", "صور", "صورة")) ما لقيناها في المجلد."
      } else { problem = "ما تغيّر شي. \(model.failure ?? "")"; model.failure = nil; found = nil }
      isWorking = false
    }
  }
}

// MARK: The first start

struct WelcomeScreen: View {
  @Environment(AppModel.self) private var model
  @State private var restores = false

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        VStack(alignment: .leading, spacing: 6) {
          Text("عدّة").font(.heading(56, heavy: true)).tightLines().accessibilityAddTraits(.isHeader).accessibilityIdentifier("welcome")
          Text("تمرينك اليوم، ووزنك الجاي، وكل مجموعة محفوظة.").font(.textMedium(18)).foregroundStyle(Color.onStage)
          ExercisePicture(exercise: "dumbbell-incline-bench-press").frame(maxHeight: 220).frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 16)
        .onStage()
        VStack(alignment: .leading, spacing: 16) {
          if model.backup?.needsAttention == false {
            Label("النسخ شغال في مجلد \(model.backupFolder ?? "")", systemImage: "checkmark.circle.fill").font(.textBold(18)).foregroundStyle(Color.deepGreen).accessibilityIdentifier("folder-ready")
            Text("أول أسبوعين للمعايرة: سجّل الوزن اللي تقدر عليه، والتطبيق يضبط اقتراحه.").font(.text(17))
            MainButton("يلا نبدأ") { model.finishWelcome() }.accessibilityIdentifier("welcome-done")
          } else {
            Text("أول شي، نسختك الاحتياطية").font(.heading(24))
            Text("لو تغيّرت الشهادة بيضطر ينحذف التطبيق، وسجلك معه. اختر مجلد في iCloud Drive، وننسخ سجلك فيه بعد كل جلسة.").font(.text(17))
            if case .failed(let problem, _) = model.backup { Label(problem.text, systemImage: "exclamationmark.triangle.fill").font(.textBold(16)).foregroundStyle(Color.wrongInk) }
            FolderButton { restores = true } label: { Text("اختر مجلد").font(.heading(20)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 60).background(Color.action, in: RoundedRectangle(cornerRadius: 20)) }
              .buttonStyle(.plain)
            MainButton("عندي نسخة قديمة", look: .soft) { restores = true }.accessibilityIdentifier("welcome-restore")
            Button { model.finishWelcome() } label: { Text("بعدين").font(.textBold(17)).foregroundStyle(Color.deepGreen).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle()) }
              .buttonStyle(.plain).accessibilityIdentifier("welcome-later")
          }
          if Signing.changedID { Text("تنبيه: أداة التوقيع غيّرت معرف التطبيق إلى \(Signing.bundleID). ثبّته على نفسه في كل توقيع.").font(.text(15)).foregroundStyle(Color.wrongInk) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
      }
    }
    .scrollIndicators(.hidden)
    .safeAreaInset(edge: .top, spacing: 0) { Color.stage.frame(height: 0).background(Color.stage.ignoresSafeArea()) }
    .sheet(isPresented: $restores) { RestoreSheet() }
  }
}
