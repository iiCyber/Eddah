import EddahData
import SwiftUI

/// The tabs of the design.
struct HomeScreen: View {
  enum Tab: String, CaseIterable {
    case today = "اليوم", plans = "الجداول", library = "المكتبة", progress = "تطوري"
    var icon: String {
      switch self {
      case .today: "dumbbell.fill"
      case .plans: "calendar"
      case .library: "figure.arms.open"
      case .progress: "chart.bar.fill"
      }
    }
  }
  @Environment(AppModel.self) private var model

  var body: some View {
    Group {
      switch model.tab {
      case .today: TodayScreen()
      case .plans: PlansScreen()
      case .library: LibraryScreen()
      case .progress: ProgressScreen()
      }
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      HStack(spacing: 4) {
        ForEach(Tab.allCases, id: \.self) { item in
          Button { model.tab = item } label: {
            VStack(spacing: 3) {
              Image(systemName: item.icon).font(.system(size: 20, weight: .medium)).frame(height: 24)
              Text(item.rawValue).font(model.tab == item ? .textBold(13) : .textMedium(13)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(model.tab == item ? Color.action : .inkSecondary)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(model.tab == item ? .isSelected : [])
          .accessibilityIdentifier("tab-\(item.icon)")
        }
      }
      .dynamicTypeSize(...DynamicTypeSize.xxLarge)
      .padding(.horizontal, 14).padding(.top, 6)
      .background { Rectangle().fill(.white).overlay(alignment: .top) { Color.line.frame(height: 1) }.ignoresSafeArea() }
    }
  }
}

/// Design: design/source/Main.dc.html
struct TodayScreen: View {
  @Environment(AppModel.self) private var model
  @State private var shown: PlanItem?
  @State private var showsSettings = false
  @State private var restores = false
  @State private var showsCycle = false
  @State private var endsRamadan = false

  var body: some View {
    ScrollView {
      VStack(spacing: 0) {
        stage
        if let backup = model.backup, backup.needsAttention, Signing.canPickFolders || !model.isNew { warning(backup).padding(.horizontal, 20).padding(.top, 18) }
        if model.open == nil { cards }
        WeekStrip().padding(.horizontal, 20).padding(.top, 18)
        list.padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 20)
      }
    }
    .scrollIndicators(.hidden)
    // The clock of the phone stays readable.
    .safeAreaInset(edge: .top, spacing: 0) { Color.stage.frame(height: 0).background(Color.stage.ignoresSafeArea()) }
    .sheet(isPresented: $showsSettings) { SettingsScreen().arabic() }
    .sheet(isPresented: $restores) { RestoreSheet() }
    .fullScreenCover(item: $shown) { ExerciseScreen(exercise: $0.exerciseId).arabic() }
    .sheet(isPresented: $showsCycle) { CycleSheet() }
    .alert("عندك جلسة ما انتهت", isPresented: Binding { model.forgotten != nil } set: { if !$0 { model.keepsForgottenSession = true } }) {
      if model.forgotten?.cardio != nil {
        Button("أنهها وسجّل نتيجتها") { model.endCardio() }
      } else {
        Button("أنهها بوقت آخر مجموعة") { if let open = model.forgotten { model.finish(at: open.lastActivity) } }
      }
      Button("أكمّلها") { model.resume() }
    } message: {
      if let open = model.forgotten {
        Text(verbatim: "\(open.session.dayName ?? "")، \(open.cardio == nil ? "وآخر مجموعة كانت" : "وبدت") \(dayAndTime(open.lastActivity))")
      }
    }
  }

  // MARK: Top

  private var isOpen: Bool { model.open != nil }
  private var isPaused: Bool { model.ramadan?.choice == .pause }
  private var title: String { model.open?.session.dayName ?? model.day?.plan.title ?? "" }
  private var subtitle: String {
    if let run = model.open?.cardio { return run.isOver(at: Now.date) ? "خلص البرنامج، باقي تسجّل النتيجة" : run.isPaused ? "موقّف مؤقتًا" : "شغال الحين" }
    if let open = model.open {
      let left = open.exercises.filter { !$0.skipped && open.working($0).count < $0.sets }.count
      return left == 0 ? "خلصت كل التمارين" : "باقي \(exercises(left))"
    }
    if isPaused { return "التمارين موقّفة لرمضان" }
    guard let day = model.day else { return "" }
    switch day.plan.type {
    case .rest: return "ما عليك شي"
    case .cardio: return day.plan.cardioMinutes.map { minutes($0) } ?? ""
    case .resistance: return exercises(model.items.count) + (day.hasCardioAfter ? " وبعدها كارديو خفيف" : "")
    }
  }
  private var hero: String? {
    if let run = model.open?.cardio { return run.program.picture(on: run.machine) }
    if let open = model.open { return (open.current ?? open.exercises.last)?.exerciseId }
    guard let day = model.day else { return nil }
    return day.plan.type == .cardio ? "incline-treadmill-walk" : model.items.first?.exerciseId
  }

  private var stage: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 4) {
        Text("عدّة").font(.heading(26, heavy: true)).foregroundStyle(Color.deepGreen)
        Spacer()
        if let cycle = model.cycle {
          Text(model.isLightWeek ? "أسبوع خفيف" : "الأسبوع \(cycle.week) من \(cycle.of)").font(.textMedium(14)).foregroundStyle(Color.onStage)
        }
        IconButton("gearshape", "الإعدادات") { showsSettings = true }.padding(.trailing, -10).accessibilityIdentifier("settings")
      }
      Text(title).font(.heading(42, heavy: true)).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("day")
      Text(subtitle).font(.textMedium(16)).foregroundStyle(Color.onStage)
      Group {
        if let hero { ExercisePicture(exercise: hero).frame(maxWidth: 290, maxHeight: 220) }
      }
      .frame(maxWidth: .infinity, minHeight: hero == nil ? 40 : 232, alignment: .trailing)
      .padding(.bottom, 44)
    }
    .padding(.horizontal, 20)
    .onStage()
    .overlay(alignment: .bottom) { action.padding(.horizontal, 20).offset(y: 28) }
    .padding(.bottom, 28)
  }

  @ViewBuilder private var action: some View {
    if isOpen {
      MainButton(model.open?.cardio == nil ? "كمّل التمرين" : "كمّل الكارديو", icon: "play.fill") { model.resume() }.shadow(color: .deepGreen.opacity(0.22), radius: 9, y: 8).accessibilityIdentifier("start")
    } else if isPaused {
      EmptyView()
    } else if let day = model.day, day.plan.type == .resistance {
      if day.isDone {
        HStack(spacing: 10) {
          if day.isToday, day.hasCardioAfter, !day.ranCardio {
            MainButton("ابدأ الكارديو") { model.screen = .cardioSetup(day) }.accessibilityIdentifier("start")
            MainButton("الملخص", look: .soft) { if let id = day.session { model.showSummary(of: id) } }.frame(width: 124).accessibilityIdentifier("summary")
          } else {
            MainButton("خلصت. شوف الملخص", look: .soft) { if let id = day.session { model.showSummary(of: id) } }.accessibilityIdentifier("summary")
          }
        }
      } else {
        MainButton(day.isToday ? "ابدأ بالإحماء" : "سوّه اليوم", icon: "play.fill") { if let id = day.plan.id { model.screen = .warmup(id) } }
          .shadow(color: .deepGreen.opacity(0.22), radius: 9, y: 8)
          .accessibilityIdentifier("start")
      }
    } else if let day = model.day, day.plan.type == .cardio {
      if day.isDone {
        MainButton("خلصت. شوف الملخص", look: .soft) { if let id = day.cardioSession { model.showCardioSummary(of: id) } }.accessibilityIdentifier("summary")
      } else {
        MainButton(day.isToday ? "ابدأ الكارديو" : "سوّه اليوم", icon: "play.fill") { model.screen = .cardioSetup(day) }
          .shadow(color: .deepGreen.opacity(0.22), radius: 9, y: 8)
          .accessibilityIdentifier("start")
      }
    }
  }

  // MARK: What needs an answer

  private var hasCards: Bool { model.ramadan != nil || model.ramadanProposal != nil || model.comeback != nil || model.cycleIsOver }

  private var cards: some View {
    VStack(spacing: 12) {
      if let mode = model.ramadan {
        card("moon.fill", "وضع رمضان شغال", mode.choice == .pause ? "ما ينحسب عليك غياب، وترجع بالتدريج بعد ما توقفه." : "جدولك الحين جدول البيت، وبعده ترجع لجدولك بالتدريج.", "ramadan-on") {
          MainButton("خلص رمضان", look: .soft, height: 48) { endsRamadan = true }.accessibilityIdentifier("end-ramadan")
        }
      } else if model.ramadanProposal != nil {
        card("moon.fill", "رمضان قريب", "تبي تتمرن في البيت بوزن الجسم، أو توقف لين العيد؟ شغّله لما يبدأ الشهر.", "ramadan-offer") {
          HStack(spacing: 10) {
            MainButton("جدول البيت", look: .soft, height: 48) { model.startRamadan(.home) }.accessibilityIdentifier("ramadan-home")
            MainButton("توقف كامل", look: .soft, height: 48) { model.startRamadan(.pause) }.accessibilityIdentifier("ramadan-pause")
          }
          quiet("كمّل على جدولي", "ramadan-no") { model.declineRamadan() }
        }
      }
      if let comeback = model.comeback {
        card("arrow.uturn.backward", comebackTitle, comeback.kind == .short
             ? "أول جلسة لكل تمرين أخف 10%، وبعدها ترجع لأوزانك."
             : "الأسبوع الأول أخف 20% ومجموعة أقل، والثاني أخف 10%، وبعدها ترجع لأوزانك.", "comeback") {
          quiet("أبدأ بوزني الكامل", "full-weight") { model.keepFullWeight() }
        }
      }
      if model.cycleIsOver {
        card("flag.checkered", "خلصت الدورة", "شوف وش تغيّر من أولها، واختر وش بعدها.", "cycle-over") {
          MainButton("شوف الملخص", look: .soft, height: 48) { showsCycle = true }.accessibilityIdentifier("open-cycle")
        }
      }
    }
    .padding(.horizontal, 20)
    .padding(.top, hasCards ? 18 : 0)
    .confirmationDialog("توقف وضع رمضان؟ ترجع لجدولك بأوزان أخف أول أسبوعين.", isPresented: $endsRamadan, titleVisibility: .visible) {
      Button("أوقفه") { model.endRamadan() }
      Button("إلغاء", role: .cancel) {}
    }
  }

  private var comebackTitle: String {
    guard let last = model.lastSession else { return "نرجع بالتدريج" }
    let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: last), to: Calendar.current.startOfDay(for: Now.date)).day ?? 0
    return "آخر تمرين قبل \(count(days, "يوم", "يومين", "أيام", "يوم"))"
  }

  private func card(_ icon: String, _ title: String, _ text: String, _ id: String, @ViewBuilder _ buttons: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(title, systemImage: icon).font(.heading(20)).foregroundStyle(Color.deepGreen)
      Text(text).font(.text(16)).fixedSize(horizontal: false, vertical: true)
      buttons()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16)
    .card()
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(id)
  }
  private func quiet(_ title: String, _ id: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).font(.textBold(16)).foregroundStyle(Color.deepGreen).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
    }
    .buttonStyle(.plain).accessibilityIdentifier(id)
  }

  // MARK: Backup

  /// It stays until a copy worked: docs/SPEC.md section 11.
  private func warning(_ status: BackupService.Status) -> some View {
    let text = switch status {
    case .noFolder: "النسخ الاحتياطي مو مفعّل. لو انحذف التطبيق يروح سجلك."
    case .failed(let problem, _): problem.text
    case .outdated(let last): "تمرنت بعد آخر نسخة احتياطية (\(dayAndTime(last)))."
    default: "ما فيه نسخة احتياطية للحين."
    }
    return VStack(alignment: .leading, spacing: 10) {
      Label(text, systemImage: "exclamationmark.triangle.fill").font(.textMedium(16)).fixedSize(horizontal: false, vertical: true)
      // Whoever saves by hand is not asked for a folder again. That is in the settings.
      let byHand = if case .outdated = status { true } else { !Signing.canPickFolders }
      if !byHand { FolderButton { restores = true } label: { SoftLabel(model.backupFolder == nil ? "اختر مجلد" : "اختر المجلد من جديد") }.buttonStyle(.plain) }
      if model.backupFolder == nil { SaveCopyButton { SoftLabel(byHand ? "احفظ نسخة" : "أو احفظ نسخة بنفسك") }.buttonStyle(.plain) }
    }
    .padding(16)
    .card()
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("backup-warning")
  }

  // MARK: Exercises

  private var list: some View {
    VStack(spacing: 0) {
      ForEach(model.items) { item in
        Button { shown = item } label: {
          row(item.exerciseId, item.name ?? model.content.name(item.exerciseId),
              model.content.muscles(of: item.exerciseId, main: true).joined(separator: " و"), item.target)
        }
        .buttonStyle(.plain)
      }
      if let day = model.day, day.hasCardioAfter {
        Button { if day.ranCardio, let id = day.cardioSession { model.showCardioSummary(of: id) } else if model.open == nil { model.screen = .cardioSetup(day) } } label: {
          row("incline-treadmill-walk", "كارديو خفيف", day.ranCardio ? "تم" : "السير أو الإلبتكال", day.plan.cardioMinutes.map { "\($0) د" } ?? "")
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("cardio-after")
      }
    }
  }

  private func row(_ exercise: String, _ name: String, _ part: String, _ amount: String) -> some View {
    HStack(spacing: 14) {
      ExerciseTile(exercise: exercise)
      VStack(alignment: .leading, spacing: 1) {
        Text(name).font(.textBold(17))
        Text(part).font(.text(14)).foregroundStyle(Color.inkSecondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Text(amount).font(.heading(17)).fixedSize()
    }
    .padding(.vertical, 8)
    .overlay(alignment: .bottom) { Color.line.frame(height: 1) }
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }
}

/// A plate is a day with weights, a circle is cardio, nothing is rest.
struct WeekStrip: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    HStack(spacing: 0) {
      ForEach(model.week) { day in
        let isShown = day.id == model.day?.id
        Button { model.choose(day) } label: {
          VStack(spacing: 4) {
            HStack(spacing: 3) {
              switch day.plan.type {
              case .resistance:
                Disc(state: state(day, day.lifted), width: 22, height: 54, radius: 9, line: 3.5)
                if day.hasCardioAfter { Disc(state: state(day, day.ranCardio), width: 16, height: 16, radius: 8, line: 3.5) }
              case .cardio: Disc(state: state(day, day.ranCardio), width: 34, height: 34, radius: 17, line: 3.5)
              case .rest: EmptyView()
              }
            }
            .frame(height: 56)
            Text(day.plan.shortName).font(isShown ? .textBold(13) : .text(13)).lineLimit(1).minimumScaleFactor(0.7)
              .foregroundStyle(isShown ? Color.deepGreen : .inkSecondary)
            Capsule().fill(isShown ? Color.action : .clear).frame(width: 18, height: 3)
          }
          .frame(maxWidth: .infinity)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(model.open == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(day.plan.shortName)، \(day.plan.title)\(day.isDone ? "، تم" : "")\(day.isToday ? "، اليوم" : "")")
        .accessibilityAddTraits(isShown ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("day-\(day.id)")
      }
    }
    .dynamicTypeSize(...DynamicTypeSize.xLarge)
    .background(alignment: .top) { Capsule().fill(Color.rail).frame(height: 8).padding(.top, 24).padding(.horizontal, 4) }
  }

  private func state(_ day: WeekDay, _ done: Bool) -> Disc.State { done ? .done : day.isToday ? .now : .upcoming }
}
