import EddahCore
import EddahData
import SwiftUI

/// Corrects or deletes a set. The next suggestion is worked out again.
struct SetEditor: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  let set: SetLog
  @State private var weight: Double?
  @State private var amount: Int
  @State private var feel: Feel

  init(set: SetLog) {
    self.set = set
    _weight = State(initialValue: set.weight)
    _amount = State(initialValue: set.amount)
    _feel = State(initialValue: set.feel ?? .right)
  }

  var body: some View {
    Sheet(title: "عدّل المجموعة") {
      if let exercise = model.open?.exercises.first(where: { $0.exerciseId == set.exerciseId }) {
        SetNumbers(load: load, target: SetTarget(sets: exercise.sets, min: exercise.min, max: exercise.max, unit: set.amountUnit), weight: $weight, amount: $amount)
      }
      Picker("كيف كانت؟", selection: $feel) { ForEach(Feel.allCases, id: \.self) { Text($0.name) } }.pickerStyle(.segmented)
      MainButton("احفظ") {
        var new = set
        new.load = weight.map { Weight($0, load.unit) }
        new.amount = amount
        new.feel = feel
        model.update(new)
        dismiss()
      }
      .disabled(amount == 0)
      .accessibilityIdentifier("save-set")
      MainButton("احذف المجموعة", look: .soft) { model.delete(set); dismiss() }.accessibilityIdentifier("delete-set")
    }
    .presentationDetents([.large])
  }

  /// The steps of the machine, in the unit the set was logged with.
  private var load: LoadProfile {
    let load = model.profile(of: set.exerciseId)?.load ?? .standard(.stack)
    guard let unit = set.weightUnit, unit != load.unit else { return load }
    return .standard(load.type, unit: unit)
  }
}

/// All exercises of the session with their sets.
struct SessionList: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var edited: SetLog?
  @State private var ends = false

  var body: some View {
    Sheet(title: "تمارين الجلسة") {
      if let open = model.open {
        ForEach(open.exercises) { exercise in row(exercise, open) }
        MainButton("أنهِ الجلسة", look: .soft) { ends = true }.accessibilityIdentifier("end-session")
          .confirmationDialog(question(open), isPresented: $ends, titleVisibility: .visible) {
            Button("أنهِ الجلسة") { dismiss(); model.finish() }
            Button("كمّل التمرين", role: .cancel) {}
          }
      }
    }
    .sheet(item: $edited) { SetEditor(set: $0) }
  }

  private func question(_ open: OpenSession) -> String {
    let left = open.exercises.filter { !$0.skipped && open.working($0).count < $0.sets }.count
    if open.sets.allSatisfy(\.isWarmup) { return "ما سجلت ولا مجموعة. ننهي الجلسة؟" }
    return left == 0 ? "ننهي الجلسة؟" : "باقي \(exercises(left)). اللي سجلته محفوظ."
  }

  private func row(_ exercise: SessionExercise, _ open: OpenSession) -> some View {
    let done = open.working(exercise)
    return VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 12) {
        ExerciseTile(exercise: exercise.exerciseId)
        VStack(alignment: .leading, spacing: 1) {
          Text(model.name(exercise)).font(.textBold(17))
          Text(exercise.skipped ? "متخطّى" : "\(done.count) من \(sets(exercise.sets))").font(.text(14)).foregroundStyle(Color.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if exercise.skipped && done.count < exercise.sets {
          Button("رجّعه") { model.skip(exercise, false) }.font(.textBold(16)).frame(minWidth: 44, minHeight: 44)
        }
      }
      if !done.isEmpty {
        ScrollView(.horizontal) {
          HStack(spacing: 8) {
            ForEach(done) { set in
              Button { edited = set } label: {
                Text([set.load.map { number($0.value) }, "\(set.amount)"].compactMap { $0 }.joined(separator: " × ")).font(.heading(16))
                  .environment(\.layoutDirection, .leftToRight)
                  .padding(.horizontal, 14).frame(minHeight: 44).background(Color.soft, in: Capsule())
              }
              .buttonStyle(.plain)
              .accessibilityLabel("عدّل \([set.load?.text, set.amountUnit.text(set.amount)].compactMap { $0 }.joined(separator: "، "))")
            }
          }
        }
        .scrollIndicators(.hidden)
      }
    }
    .padding(12)
    .card()
  }
}

struct ExerciseOptions: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  let exercise: SessionExercise
  @State private var note = ""
  @State private var replacement: String?
  @State private var showsLoad = false

  var body: some View {
    Sheet(title: model.name(exercise)) {
      VStack(alignment: .leading, spacing: 6) {
        Text("ملاحظتك").font(.textBold(16))
        TextField("مثل: الكرسي على الدرجة 3", text: $note, axis: .vertical).font(.text(17)).lineLimit(1...3).padding(14)
          .background(.white, in: RoundedRectangle(cornerRadius: 16)).accessibilityIdentifier("note")
      }
      if isOpen {
        HStack(spacing: 10) {
          MainButton("أجّله للأخير", look: .soft, height: 52) { dismiss(); model.postpone(exercise) }.disabled(isLast).opacity(isLast ? 0.4 : 1)
            .accessibilityIdentifier("postpone")
          MainButton("تخطّاه", look: .soft, height: 52) { dismiss(); model.skip(exercise) }.accessibilityIdentifier("skip-exercise")
        }
      }
      MainButton("إعدادات الوزن", look: .soft, icon: "slider.horizontal.3", height: 52) { showsLoad = true }.accessibilityIdentifier("load")
      let others = model.substitutes(for: exercise)
      if isOpen, !others.isEmpty {
        Text("بدّله بـ").font(.heading(22)).padding(.top, 4)
        ForEach(others, id: \.self) { other in
          Button { replacement = other } label: {
            HStack(spacing: 12) {
              ExerciseTile(exercise: other)
              VStack(alignment: .leading, spacing: 1) {
                Text(model.content.name(other)).font(.textBold(17))
                Text(other == exercise.originalExerciseId ? "التمرين الأصلي" : model.content.muscles(of: other, main: true).joined(separator: " و"))
                  .font(.text(14)).foregroundStyle(Color.inkSecondary)
              }
              .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier("replace-\(other)")
        }
      }
    }
    .confirmationDialog(replacement.map { "تبدّله بـ\(model.content.name($0))؟" } ?? "", isPresented: Binding { replacement != nil } set: { if !$0 { replacement = nil } },
                        titleVisibility: .visible, presenting: replacement) { other in
      Button("اليوم بس") { dismiss(); model.replace(exercise, with: other, always: false) }
      Button("دايمًا في جدولي") { dismiss(); model.replace(exercise, with: other, always: true) }
      Button("إلغاء", role: .cancel) {}
    }
    .sheet(isPresented: $showsLoad) { LoadEditor(exercise: exercise.exerciseId) }
    .onAppear { note = model.profile(of: exercise.exerciseId)?.note ?? "" }
    .onDisappear { saveNote() }
  }

  private var isOpen: Bool { model.open?.current?.id == exercise.id && model.open?.justFinished == nil }
  private var isLast: Bool { model.open.map { open in open.exercises.filter { !$0.skipped && open.working($0).count < $0.sets }.count <= 1 } ?? true }

  private func saveNote() {
    guard var profile = model.profile(of: exercise.exerciseId) else { return }
    let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
    guard text != profile.note ?? "" else { return }
    profile.note = text.isEmpty ? nil : text
    model.save(profile)
  }
}

/// Which weights the machine of this gym has.
struct LoadEditor: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  let exercise: String
  @State private var type = LoadType.stack
  @State private var unit = WeightUnit.kg
  @State private var isList = false
  @State private var step = ""
  @State private var first = ""
  @State private var list = ""

  var body: some View {
    Sheet(title: "إعدادات الوزن") {
      LabeledContent("النوع") {
        Picker("النوع", selection: $type) { ForEach(LoadType.forWeights, id: \.self) { Text($0.name) } }
      }
      Picker("الوحدة", selection: $unit) { ForEach(WeightUnit.allCases, id: \.self) { Text($0 == .kg ? "كيلو" : "باوند") } }.pickerStyle(.segmented)
      Picker("الأوزان", selection: $isList) {
        Text("فرق ثابت").tag(false)
        Text("أوزان مختلفة").tag(true)
      }
      .pickerStyle(.segmented)
      if isList {
        field("الأوزان كلها، وبينها مسافة", $list, "12.5 25 32 39").environment(\.layoutDirection, .rightToLeft)
      } else {
        field("أقل وزن", $first, "0")
        field("الفرق بين وزن والثاني", $step, "5")
      }
      MainButton("احفظ", action: save).disabled(scale == nil).opacity(scale == nil ? 0.4 : 1).accessibilityIdentifier("save-load")
      Text("اللي سجلته قبل ما يتغير.").font(.text(15)).foregroundStyle(Color.inkSecondary)
    }
    .font(.text(17))
    .onAppear { if let load = model.profile(of: exercise)?.load { fill(load) } }
    .onChange(of: type) { refill() }
    .onChange(of: unit) { refill() }
  }

  private func field(_ title: String, _ text: Binding<String>, _ example: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.textBold(16))
      TextField(example, text: text).keyboardType(isList ? .numbersAndPunctuation : .decimalPad).padding(14)
        .background(.white, in: RoundedRectangle(cornerRadius: 16))
    }
  }

  /// The usual weights of another type, or the stored ones when it is the same again.
  private func refill() {
    if let stored = model.profile(of: exercise)?.load, (stored.type, stored.unit) == (type, unit) { fill(stored) } else { fill(.standard(type, unit: unit)) }
  }

  private func fill(_ load: LoadProfile) {
    (type, unit) = (load.type, load.unit)
    switch load.scale {
    case .step(let size, let from): (isList, step, first) = (false, number(size), number(from))
    case .list(let values): (isList, list) = (true, values.map { number($0) }.joined(separator: " "))
    }
  }

  private var scale: WeightScale? {
    if isList {
      let values = list.split(whereSeparator: \.isWhitespace).compactMap { parse(String($0)) }
      return values.count >= 2 ? .list(Array(Set(values)).sorted()) : nil
    }
    guard let step = parse(step), step > 0, let first = parse(first) else { return nil }
    return .step(step, from: first)
  }

  private func save() {
    guard let scale, var profile = model.profile(of: exercise) else { return }
    profile.load = LoadProfile(type: type, unit: unit, scale: scale)
    profile.unitConfirmed = true
    model.save(profile)
    dismiss()
  }
}
