import EddahCore
import EddahData
import SwiftUI

/// Design: design/source/Plans.dc.html
struct PlansScreen: View {
  @Environment(AppModel.self) private var model
  @State private var chosen: String?
  @State private var opened: Set<Int> = []
  @State private var edited: PlanDraft?
  @State private var shown: Chosen?
  @State private var deletes = false

  private var id: String? { chosen.flatMap { id in model.plans.contains { $0.id == id } ? id : nil } ?? model.activePlan }
  private var isActive: Bool { id == model.activePlan }

  var body: some View {
    VStack(spacing: 0) {
      header
      ScrollView {
        if let id, let draft = model.draft(of: id) {
          VStack(alignment: .leading, spacing: 0) {
            about(draft)
            rows(draft).padding(.top, 10)
            actions(draft).padding(.top, 18)
            Text("أوزانك وأرقامك تكمل معك لو بدّلت الجدول.").font(.text(15)).foregroundStyle(Color.inkSecondary).padding(.top, 12)
          }
          .padding(20)
        }
      }
      .id(id)
    }
    .fullScreenCover(item: $edited) { PlanEditor(draft: $0) { chosen = $0 } }
    .fullScreenCover(item: $shown) { ExerciseScreen(exercise: $0.id).arabic() }
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("الجداول").font(.heading(40, heavy: true)).tightLines().accessibilityAddTraits(.isHeader)
        Spacer()
        Chip(name: "+ جديد", isOn: false) { edited = model.newDraft(name: "") }.accessibilityLabel("جدول جديد").accessibilityIdentifier("new-plan")
      }
      ScrollView(.horizontal) {
        HStack(spacing: 8) {
          ForEach(model.plans) { plan in
            Chip(name: plan.name, isOn: plan.id == id) { chosen = plan.id; opened = [] }.accessibilityIdentifier("plan-" + plan.id)
          }
        }
        .padding(.horizontal, 20)
      }
      .scrollIndicators(.hidden)
      .padding(.horizontal, -20)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20)
    .onStage()
  }

  private func about(_ draft: PlanDraft) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(alignment: .firstTextBaseline) {
        Text(draft.plan.name).font(.heading(26)).accessibilityIdentifier("plan-name")
        Spacer(minLength: 8)
        if isActive {
          let week = model.isLightWeek ? "أسبوع خفيف" : model.cycle.map { "الأسبوع \($0.week) من \($0.of)" }
          Text(["جدولك", week].compactMap { $0 }.joined(separator: "، ")).font(.textBold(15)).foregroundStyle(Color.deepGreen)
        } else { Text(weeks(draft.plan.weeks)).font(.textMedium(15)).foregroundStyle(Color.inkSecondary) }
      }
      Text(draft.about).font(.text(16)).foregroundStyle(Color.inkSecondary)
    }
  }

  private func rows(_ draft: PlanDraft) -> some View {
    VStack(spacing: 0) {
      // The days off at the end of the week are one row.
      let days = draft.days, off = days.reversed().prefix { $0.day.type == .rest }.count, last = off > 1 ? off : 0
      ForEach(days.dropLast(last)) { day in row(day) }
      if last > 0 { line(last == 2 ? "الجمعة والسبت" : "باقي الأسبوع", [], "راحة", nil) }
    }
  }

  @ViewBuilder private func row(_ day: PlanDraft.Day) -> some View {
    let isOpen = opened.contains(day.id)
    if day.day.type == .resistance {
      Button { if isOpen { opened.remove(day.id) } else { opened.insert(day.id) } } label: {
        line(day.day.fullName, day.day.cardioProgram == nil ? [.weights] : [.weights, .light], day.day.title,
             exercises(day.items.count) + (day.day.cardioProgram == nil ? "" : " وبعدها كارديو خفيف"), arrow: isOpen ? "chevron.up" : "chevron.down")
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("plan-day-\(day.id)")
      if isOpen {
        ForEach(day.items) { item in
          Button { shown = Chosen(id: item.exerciseId) } label: {
            HStack(spacing: 12) {
              ExerciseTile(exercise: item.exerciseId)
              Text(item.name ?? model.content.name(item.exerciseId)).font(.textMedium(16)).frame(maxWidth: .infinity, alignment: .leading)
              Text(item.target).font(.heading(16)).fixedSize()
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
        .padding(.leading, 20)
      }
    } else {
      line(day.day.fullName, day.day.type == .cardio ? [.cardio] : [], day.day.title, day.day.type == .cardio ? day.day.cardioMinutes.map { minutes($0) } : nil)
    }
  }

  private enum Mark: Hashable { case weights, light, cardio }

  private func line(_ name: String, _ marks: [Mark], _ title: String, _ detail: String?, arrow: String? = nil) -> some View {
    HStack(spacing: 0) {
      // The name of two days takes the place of the discs.
      let isWide = marks.isEmpty && name.contains(" ")
      Text(name).font(.textBold(16)).lineLimit(2).frame(width: isWide ? 112 : 92, alignment: .leading)
      HStack(spacing: 3) {
        ForEach(marks, id: \.self) { mark in
          switch mark {
          case .weights: Disc(state: .done, width: 18, height: 40, radius: 7, line: 0)
          case .light: Disc(state: .done, width: 13, height: 13, radius: 7, line: 0)
          case .cardio: Disc(state: .done, width: 28, height: 28, radius: 14, line: 0)
          }
        }
      }
      .frame(width: isWide ? 28 : 48)
      VStack(alignment: .leading, spacing: 1) {
        Text(title).font(.textBold(17)).foregroundStyle(marks.isEmpty ? Color.inkSecondary : .ink)
        if let detail { Text(detail).font(.text(14)).foregroundStyle(Color.inkSecondary) }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.leading, 12)
      if let arrow { Image(systemName: arrow).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.inkSecondary).accessibilityHidden(true) }
    }
    .frame(minHeight: 58)
    .overlay(alignment: .bottom) { Color.line.frame(height: 1) }
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder private func actions(_ draft: PlanDraft) -> some View {
    VStack(spacing: 10) {
      if isActive {
        MainButton("عدّل الجدول", look: .soft) { edited = draft }.accessibilityIdentifier("edit-plan")
      } else {
        MainButton("اعتمد الجدول") { model.activate(plan: draft.plan.id) }.accessibilityIdentifier("use-plan")
      }
      HStack(spacing: 10) {
        if !isActive { small("عدّله", "edit-plan") { edited = draft } }
        small("انسخه", "copy-plan") { edited = model.newDraft(name: draft.plan.name + " 2", copying: draft.plan.id) }
        // The plans that came with the app stay: one of them is for Ramadan.
        if !isActive, draft.plan.status == "mine" { small("احذفه", "delete-plan") { deletes = true } }
      }
    }
    .confirmationDialog("تحذف «\(draft.plan.name)»؟ سجل تمارينك يبقى.", isPresented: $deletes, titleVisibility: .visible) {
      Button("احذف الجدول", role: .destructive) { model.delete(plan: draft.plan.id); chosen = nil }
      Button("إلغاء", role: .cancel) {}
    }
  }

  private func small(_ title: String, _ id: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).font(.textBold(16)).foregroundStyle(Color.deepGreen).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(id)
  }
}

extension PlanDraft {
  var about: String {
    let lifts = days.count { $0.day.type == .resistance }, runs = days.count { $0.day.type == .cardio }
    let parts = [lifts == 0 ? nil : count(lifts, "يوم مقاومة", "يومين مقاومة", "أيام مقاومة", "يوم مقاومة"),
                 runs == 0 ? nil : count(runs, "يوم كارديو كامل", "يومين كارديو كامل", "أيام كارديو كامل", "يوم كارديو كامل")].compactMap { $0 }
    return parts.isEmpty ? "ما فيه أيام تمرين للحين." : parts.joined(separator: " و") + "."
  }
}

func weeks(_ n: Int) -> String { count(n, "أسبوع", "أسبوعين", "أسابيع", "أسبوع") }

// MARK: Editing

/// Nothing is stored until the save button.
struct PlanEditor: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var draft: PlanDraft
  @State private var problem: String?
  @State private var asksToLeave = false
  private let original: PlanDraft
  private let saved: (String) -> Void

  init(draft: PlanDraft, saved: @escaping (String) -> Void) {
    _draft = State(initialValue: draft)
    original = draft
    self.saved = saved
  }

  var body: some View {
    NavigationStack {
      List {
        Section("الجدول") {
          TextField("اسم الجدول", text: $draft.plan.name).font(.textBold(17)).accessibilityIdentifier("name")
          Stepper("مدته \(weeks(draft.plan.weeks))", value: $draft.plan.weeks, in: 1...52)
        }
        Section {
          ForEach($draft.days) { $day in
            NavigationLink { DayEditor(day: $day) } label: {
              VStack(alignment: .leading, spacing: 1) {
                Text(day.day.fullName).font(.textBold(16))
                Text(day.day.type == .resistance ? "\(day.day.title)، \(exercises(day.items.count))" : day.day.title).font(.text(14)).foregroundStyle(Color.inkSecondary)
              }
            }
            .accessibilityIdentifier("edit-day-\(day.id)")
          }
        } header: { Text("الأيام") } footer: { Text("التعديل ما يغيّر الجلسات المسجلة قبله.").font(.text(14)) }
      }
      .font(.text(16))
      .navigationTitle(original.plan.name.isEmpty ? "جدول جديد" : "عدّل الجدول")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { if draft == original { dismiss() } else { asksToLeave = true } } }
        ToolbarItem(placement: .confirmationAction) { Button("احفظ", action: save).accessibilityIdentifier("save-plan") }
      }
      .alert("باقي شي", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) { Button("طيب") {} } message: { Text(problem ?? "") }
      .confirmationDialog("تطلع بدون حفظ؟", isPresented: $asksToLeave, titleVisibility: .visible) {
        Button("اطلع بدون حفظ", role: .destructive) { dismiss() }
        Button("كمّل التعديل", role: .cancel) {}
      }
    }
    .arabic()
  }

  private func save() {
    switch draft.problem {
    case .noName: problem = "اكتب اسم للجدول."
    case .noTraining: problem = "خل فيه يوم تمرين واحد على الأقل."
    case .emptyDay(let weekday): problem = "يوم \(PlanDay.fullWeekdays[weekday - 1]) مقاومة بدون تمارين. ضف تمرين أو خله راحة."
    case nil: if model.save(draft) { saved(draft.plan.id); dismiss() }
    }
  }
}

private struct DayEditor: View {
  @Environment(AppModel.self) private var model
  @Binding var day: PlanDraft.Day
  @State private var adds = false
  @State private var isThere = false
  @State private var edited: Position?
  @State private var mode = EditMode.inactive

  private struct Position: Identifiable { let id: Int }

  var body: some View {
    List {
      Section {
        Picker("النوع", selection: kind) {
          Text("مقاومة").tag(PlanDay.Kind.resistance)
          Text("كارديو").tag(PlanDay.Kind.cardio)
          Text("راحة").tag(PlanDay.Kind.rest)
        }
        .pickerStyle(.segmented)
        if day.day.type == .resistance {
          TextField("اسم اليوم، مثل: علوي", text: Binding { day.day.name ?? "" } set: { day.day.name = $0.isEmpty ? nil : $0 }).accessibilityIdentifier("day-name")
        }
      }
      switch day.day.type {
      case .resistance: weights
      case .cardio: cardio
      case .rest: EmptyView()
      }
    }
    .font(.text(16))
    .environment(\.editMode, $mode)
    .navigationTitle(day.day.fullName)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      if day.day.type == .resistance, day.items.count > 1 {
        ToolbarItem(placement: .confirmationAction) {
          Button(mode == .active ? "تم" : "رتّب") { withAnimation { mode = mode == .active ? .inactive : .active } }.accessibilityIdentifier("sort")
        }
      }
    }
    .fullScreenCover(isPresented: $adds) {
      LibraryBrowser(title: "اختر تمرين", hidesCardio: true, close: { adds = false }) { exercise in
        adds = false
        // A session counts the sets of an exercise once.
        if day.items.contains(where: { $0.exerciseId == exercise }) { isThere = true } else { day.items.append(model.newItem(exercise)) }
      }
      .background(Color.page.ignoresSafeArea())
      .arabic()
    }
    .alert("التمرين موجود في هاليوم", isPresented: $isThere) { Button("طيب") {} } message: { Text("تقدر تزيد مجموعاته بدل ما تكرره.") }
    .sheet(item: $edited) { place in
      if day.items.indices.contains(place.id) {
        ItemEditor(item: day.items[place.id], name: name(day.items[place.id])) { day.items[place.id] = $0 } remove: { day.items.remove(at: place.id) }
      }
    }
  }

  private func name(_ item: PlanItem) -> String { item.name ?? model.content.name(item.exerciseId) }

  private var kind: Binding<PlanDay.Kind> {
    Binding { day.day.type } set: { new in
      guard new != day.day.type else { return }
      day.day.type = new
      choose(new == .cardio ? .steady : nil)
    }
  }
  private func choose(_ program: CardioProgram?) {
    day.day.cardioProgram = program?.rawValue
    day.day.cardioMinutes = program.flatMap { program in
      let seconds = program.phases(on: .treadmill, levels: .suggested, minutes: nil).map(\.seconds).reduce(0, +)
      return seconds == 0 ? nil : seconds / 60
    }
  }

  @ViewBuilder private var weights: some View {
    Section {
      ForEach(Array(day.items.enumerated()), id: \.offset) { i, item in
        Button { edited = Position(id: i) } label: {
          HStack(spacing: 12) {
            ExerciseTile(exercise: item.exerciseId)
            VStack(alignment: .leading, spacing: 1) {
              Text(name(item)).font(.textBold(16))
              Text("راحة \(clock(item.restSeconds))").font(.text(14)).foregroundStyle(Color.inkSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(item.target).font(.heading(16)).fixedSize()
          }
          .contentShape(Rectangle())
          .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("item-\(i)")
      }
      .onMove { day.items.move(fromOffsets: $0, toOffset: $1) }
      .onDelete { day.items.remove(atOffsets: $0) }
      Button { adds = true } label: { Label("ضف تمرين", systemImage: "plus").font(.textBold(16)) }.accessibilityIdentifier("add-exercise")
    } header: { Text("التمارين") }
    Section {
      Toggle("كارديو خفيف بعد الحديد", isOn: Binding { day.day.cardioProgram != nil } set: { choose($0 ? .light : nil) })
      if day.day.cardioProgram != nil { length }
    }
  }

  @ViewBuilder private var cardio: some View {
    let program = day.day.cardioProgram.flatMap(CardioProgram.init)
    Section {
      Picker("البرنامج", selection: Binding { program ?? .steady } set: { choose($0) }) {
        ForEach([CardioProgram.steady, .intervals, .climb, .light, .free], id: \.self) { Text($0.title).tag($0) }
      }
      .accessibilityIdentifier("program")
      if program == .steady || program == .light { length } else if let fixed = day.day.cardioMinutes { LabeledContent("المدة", value: minutes(fixed)) }
    }
  }

  private var length: some View {
    Stepper("المدة \(minutes(day.day.cardioMinutes ?? 15))", value: Binding { day.day.cardioMinutes ?? 15 } set: { day.day.cardioMinutes = $0 }, in: 5...120, step: 5)
  }
}

private struct ItemEditor: View {
  @Environment(\.dismiss) private var dismiss
  @State private var item: PlanItem
  private let name: String
  private let save: (PlanItem) -> Void
  private let remove: () -> Void

  init(item: PlanItem, name: String, save: @escaping (PlanItem) -> Void, remove: @escaping () -> Void) {
    _item = State(initialValue: item)
    self.name = name
    self.save = save
    self.remove = remove
  }

  private var step: Int { item.unit == .reps ? 1 : 5 }

  var body: some View {
    Sheet(title: name) {
      VStack(spacing: 0) {
        row("المجموعات", "\(item.sets)", "sets", up: item.sets < 10 ? { item.sets += 1 } : nil, down: item.sets > 1 ? { item.sets -= 1 } : nil)
        row(item.unit == .reps ? "أقل عدّات" : "أقل ثواني", "\(item.min)", "min",
            up: item.min < item.max ? { item.min = min(item.max, item.min + step) } : nil, down: item.min > step ? { item.min -= step } : nil)
        row(item.unit == .reps ? "أكثر عدّات" : "أكثر ثواني", "\(item.max)", "max",
            up: item.max < 300 ? { item.max += step } : nil, down: item.max > item.min ? { item.max = max(item.min, item.max - step) } : nil)
        row("الراحة", clock(item.restSeconds), "rest", up: item.restSeconds < 600 ? { item.restSeconds += 15 } : nil,
            down: item.restSeconds > 15 ? { item.restSeconds -= 15 } : nil)
        Toggle(isOn: Binding { item.unit == .seconds } set: { timed in
          item.unit = timed ? .seconds : .reps
          (item.min, item.max) = timed ? (30, 60) : (10, 12)
        }) { Text("بالثواني بدل العدّات").font(.text(17)) }
        .padding(.vertical, 12)
      }
      .padding(.horizontal, 16)
      .card()
      MainButton("تم") { save(item); dismiss() }.accessibilityIdentifier("item-done")
      Button { dismiss(); remove() } label: {
        Text("احذفه من اليوم").font(.textBold(16)).foregroundStyle(Color.deepGreen).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("remove-item")
    }
    .presentationDetents([.medium, .large])
  }

  private func row(_ name: String, _ value: String, _ id: String, up: (() -> Void)?, down: (() -> Void)?) -> some View {
    HStack(spacing: 8) {
      Text(name).font(.text(17)).frame(maxWidth: .infinity, alignment: .leading)
      button("plus", "زد \(name)", up).accessibilityIdentifier(id + "-up")
      Text(value).font(.heading(20)).monospacedDigit().frame(minWidth: 56).accessibilityIdentifier(id)
      button("minus", "نقّص \(name)", down).accessibilityIdentifier(id + "-down")
    }
    .padding(.vertical, 8)
    .overlay(alignment: .bottom) { Color.line.frame(height: 1) }
  }
  private func button(_ icon: String, _ label: String, _ action: (() -> Void)?) -> some View {
    Button { action?() } label: {
      Image(systemName: icon).font(.system(size: 17, weight: .bold)).foregroundStyle(Color.deepGreen).frame(width: 46, height: 46)
        .background(Color.soft, in: RoundedRectangle(cornerRadius: 15)).opacity(action == nil ? 0.4 : 1)
    }
    .buttonStyle(.plain).buttonRepeatBehavior(.enabled).disabled(action == nil).accessibilityLabel(label)
  }
}

// MARK: The end of a cycle

struct CycleSheet: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let plan = model.plans.first { $0.id == model.activePlan }
    Sheet(title: "خلصت \(weeks(plan?.weeks ?? 12))") {
      if let report = model.cycleReport() { ReportView(report: report) }
      Text("وش تبي بعدها؟").font(.heading(22)).padding(.top, 6)
      choice("كمّل نفس الجدول", "يبدأ من الأسبوع 1، وأوزانك تكمل من مكانها.", "cycle-again") { model.repeatCycle(lightWeekFirst: false) }
      choice("أسبوع خفيف أول", "نفس التمارين والأوزان بنص المجموعات، وبعده تبدأ دورة جديدة.", "cycle-light") { model.repeatCycle(lightWeekFirst: true) }
      choice("بدّل الجدول", "اختر من الجداول أو سوّ واحد جديد.", "cycle-switch") { model.tab = .plans }
    }
  }

  private func choice(_ title: String, _ text: String, _ id: String, _ action: @escaping () -> Void) -> some View {
    Button { dismiss(); action() } label: {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.textBold(18)).foregroundStyle(Color.deepGreen)
        Text(text).font(.text(15)).foregroundStyle(Color.inkSecondary)
      }
      .multilineTextAlignment(.leading)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(16)
      .card()
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(id)
  }
}

/// What was done in a period. For the end of a cycle, and the year.
struct ReportView: View {
  @Environment(AppModel.self) private var model
  let report: Report
  var most = 8

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .top, spacing: 0) {
        fact("\(report.trainingDays)", "يوم تمرين")
        fact("\(report.sets)", "مجموعة")
        fact("\(report.cardioSeconds / 60)", "دقيقة كارديو")
      }
      if report.lifts.isEmpty {
        Text("يظهر فرق الأوزان لما يتكرر التمرين مرتين بوزن.").font(.text(15)).foregroundStyle(Color.inkSecondary)
      } else {
        Text("من أول جلسة لآخر جلسة").font(.heading(20))
        ForEach(report.lifts.prefix(most)) { lift in
          HStack(spacing: 12) {
            ExerciseTile(exercise: lift.exercise)
            VStack(alignment: .leading, spacing: 1) {
              Text(model.content.name(lift.exercise)).font(.textBold(16))
              Text(verbatim: "من \(lift.first.inKilograms) إلى \(lift.last.inKilograms)").font(.text(14)).foregroundStyle(Color.inkSecondary)
            }
            Spacer(minLength: 0)
          }
          .accessibilityElement(children: .combine)
        }
      }
    }
  }

  private func fact(_ value: String, _ name: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(value).font(.heading(34, heavy: true)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
      Text(name).font(.textMedium(14)).foregroundStyle(Color.inkSecondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}
