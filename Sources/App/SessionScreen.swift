import EddahCore
import EddahData
import SwiftUI

/// Design: design/source/Set.dc.html. What it shows comes from the database only, so after a restart it is the same.
struct SessionScreen: View {
  @Environment(AppModel.self) private var model
  enum Panel: Identifiable { case movement(String), options(SessionExercise), list, edit(SetLog)
    var id: String { switch self { case .movement: "movement"; case .options: "options"; case .list: "list"; case .edit: "edit" } }
  }
  @State private var panel: Panel?

  /// The exercise on the screen: the one that was just completed, until the user goes on.
  private var exercise: SessionExercise? { model.open?.justFinished ?? model.open?.current }

  var body: some View {
    VStack(spacing: 0) {
      if let open = model.open {
        if let exercise {
          stage(exercise, open)
          SetStrip(exercise: exercise, done: open.working(exercise), isNext: open.justFinished == nil) { panel = .edit($0) }
            .padding(.horizontal, 20).padding(.top, 14)
          bottom(exercise, open)
        } else { allDone(open) }
      }
    }
    .sheet(item: $panel) { panel in
      switch panel {
      case .movement(let id): ExerciseScreen(exercise: id).arabic()
      case .options(let exercise): ExerciseOptions(exercise: exercise)
      case .list: SessionList()
      case .edit(let set): SetEditor(set: set)
      }
    }
  }

  private func stage(_ exercise: SessionExercise, _ open: OpenSession) -> some View {
    let all = open.exercises.filter { !$0.skipped }
    return VStack(spacing: 0) {
      HStack {
        IconButton("chevron.backward", "رجوع") { model.screen = .home }.accessibilityIdentifier("back")
        Spacer()
        Button { panel = .list } label: {
          HStack(spacing: 6) {
            Text("التمرين \((all.firstIndex { $0.id == exercise.id } ?? 0) + 1) من \(all.count)").font(.textMedium(15))
            Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
          }
          .foregroundStyle(Color.onStage)
          .frame(minHeight: 44).padding(.horizontal, 10).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("يعرض تمارين الجلسة")
        .accessibilityIdentifier("list")
        Spacer()
        IconButton("arrow.left.arrow.right", "خيارات التمرين") { panel = .options(exercise) }.accessibilityIdentifier("options")
      }
      .padding(.horizontal, 12)
      HStack(alignment: .bottom, spacing: 8) {
        VStack(alignment: .leading, spacing: 2) {
          Text(model.name(exercise)).font(.heading(30, heavy: true)).tightLines().lineLimit(3).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .accessibilityIdentifier("exercise")
          if let note = model.profile(of: exercise.exerciseId)?.note { Text(note).font(.textMedium(15)).foregroundStyle(Color.onStage).lineLimit(3) }
          Button { panel = .movement(exercise.exerciseId) } label: {
            Text("شوف الحركة").font(.textBold(15)).foregroundStyle(Color.deepGreen).padding(.horizontal, 18).frame(height: 44).background(.white, in: Capsule())
          }
          .buttonStyle(.plain).padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        ExercisePicture(exercise: exercise.exerciseId).frame(width: 170, height: 150)
      }
      .padding(.horizontal, 20).padding(.bottom, 14)
    }
    .onStage()
  }

  @ViewBuilder private func bottom(_ exercise: SessionExercise, _ open: OpenSession) -> some View {
    // The space that is left on a large phone, and scrolling on a small one or with large text.
    GeometryReader { box in
      ScrollView {
        Group {
          if open.justFinished != nil {
            FinishedPanel(exercise: exercise) { panel = .list }
          } else if open.session.restStartedAt != nil {
            RestPanel(exercise: exercise)
          } else if let profile = model.profile, let suggestion = model.suggestion {
            if profile.asksForUnit { UnitQuestion(profile: profile) } else {
              LogPanel(exercise: exercise, profile: profile, suggestion: suggestion, mayWarmUp: open.mayWarmUp)
                // New numbers after every set and every change of the machine.
                .id("\(exercise.exerciseId) \(open.sets.hashValue) \(profile.load.hashValue)")
            }
          }
        }
        .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 12)
        .frame(minHeight: box.size.height)
      }
      .scrollBounceBehavior(.basedOnSize)
      .scrollIndicators(.hidden)
    }
  }

  /// Everything is done or skipped.
  private func allDone(_ open: OpenSession) -> some View {
    VStack(spacing: 12) {
      Spacer()
      Text("ما بقى تمارين").font(.heading(36, heavy: true))
      MainButton("أنهِ الجلسة") { model.finish() }.accessibilityIdentifier("finish")
      MainButton("شوف التمارين", look: .soft) { panel = .list }
      Spacer()
    }
    .padding(20)
  }
}

/// The sets of the exercise. A set that is done can be tapped.
struct SetStrip: View {
  let exercise: SessionExercise
  let done: [SetLog]
  let isNext: Bool
  let edit: (SetLog) -> Void

  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      ForEach(0..<max(exercise.sets, done.count), id: \.self) { i in
        let set = i < done.count ? done[i] : nil, now = i == done.count && isNext
        Button { if let set { edit(set) } } label: {
          VStack(spacing: 4) {
            Disc(state: set != nil ? .done : now ? .now : .upcoming, width: 26, height: 50, radius: 10, line: 4).frame(height: 52)
            Group {
              if let set {
                VStack(spacing: 0) {
                  if let load = set.load { Text(load.text) }
                  Text(set.amountUnit.text(set.amount))
                }
                .font(.textBold(14))
              } else { Text(now ? "الحين" : "\(i + 1)").font(now ? .textBold(14) : .text(14)).foregroundStyle(now ? Color.deepGreen : .inkSecondary) }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
          }
          .frame(maxWidth: .infinity)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // `disabled` would fade it.
        .allowsHitTesting(set != nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("المجموعة \(i + 1)")
        .accessibilityValue(set.map { [$0.load?.text, $0.amountUnit.text($0.amount)].compactMap { $0 }.joined(separator: "، ") } ?? (now ? "الحين" : "باقي"))
        .accessibilityHint(set == nil ? "" : "اضغط للتعديل")
        .accessibilityAddTraits(set == nil ? [] : .isButton)
        .accessibilityIdentifier("set-\(i + 1)")
      }
    }
    .frame(minHeight: 92, alignment: .top)
    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    .background(alignment: .top) { Capsule().fill(Color.rail).frame(height: 8).padding(.top, 22) }
  }
}

// MARK: Logging

private struct LogPanel: View {
  @Environment(AppModel.self) private var model
  let exercise: SessionExercise
  let profile: ExerciseProfile
  let suggestion: Suggestion
  let mayWarmUp: Bool
  /// In the unit of the machine.
  @State private var weight: Double?
  @State private var amount: Int
  @State private var skipsWarmup = false
  @State private var started: Date?

  init(exercise: SessionExercise, profile: ExerciseProfile, suggestion: Suggestion, mayWarmUp: Bool) {
    self.exercise = exercise
    self.profile = profile
    self.suggestion = suggestion
    self.mayWarmUp = mayWarmUp
    let load = profile.load
    // Without an earlier weight, the lightest one there is.
    _weight = State(initialValue: suggestion.weight.map(load.adopt) ?? (load.type == .bodyweight ? nil : load.roundedDown(0)))
    _amount = State(initialValue: suggestion.prefill)
  }

  private var target: SetTarget { SetTarget(sets: exercise.sets, min: exercise.min, max: exercise.max, unit: exercise.unit) }
  private var warmup: LoggedSet? {
    guard mayWarmUp, !skipsWarmup, let weight else { return nil }
    return ExerciseContext(profile: profile.load, target: target).warmup(for: Weight(weight, profile.unit))
  }

  var body: some View {
    VStack(spacing: 12) {
      Text(suggestion.reason.text).font(.textMedium(15)).foregroundStyle(Color.inkSecondary)
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("reason")
      if let warmup { warmupCard(warmup) }
      TimelineView(.periodic(from: .now, by: started == nil ? 60 : 0.25)) { _ in
        VStack(spacing: 12) {
          SetNumbers(load: profile.load, target: target, weight: $weight, amount: $amount, running: started.map { Int(Date().timeIntervalSince($0)) })
        }
      }
      if exercise.unit == .seconds {
        MainButton(started == nil ? "ابدأ العداد" : "وقّف العداد", look: .soft, icon: started == nil ? "play.fill" : "stop.fill", height: 52) { toggleClock() }
          .accessibilityIdentifier("stopwatch")
      }
      Spacer(minLength: 0)
      VStack(alignment: .leading, spacing: 8) {
        Text("كيف كانت المجموعة؟").font(.textBold(17))
        if model.isNew {
          Text("مناسبة يعني خلصت وباقي فيك عدّتين أو ثلاث بتكنيك صحيح.").font(.text(15)).foregroundStyle(Color.inkSecondary).accessibilityIdentifier("explanation")
        }
        HStack(spacing: 10) {
          feel(.easy, .outline)
          feel(.right, .main)
          feel(.hard, .dark)
        }
      }
    }
    .onAppear { UIApplication.shared.isIdleTimerDisabled = exercise.unit == .seconds }
    .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    // The clock reached what was asked.
    .task(id: started) {
      guard started != nil else { return }
      try? await Task.sleep(for: .seconds(suggestion.goal))
      if !Task.isCancelled { Bell.shared.ring() }
    }
  }

  private func feel(_ feel: Feel, _ look: MainButton.Look) -> some View {
    MainButton(feel.name, look: look, height: 64) {
      if started != nil { toggleClock() }
      model.log(LoggedSet(weight.map { Weight($0, profile.unit) }, amount, feel), for: exercise)
    }
    .disabled(amount == 0 && started == nil)
    .accessibilityIdentifier("feel-\(feel.rawValue)")
  }

  private func toggleClock() {
    if let started { amount = Int(Date().timeIntervalSince(started)) }
    started = started == nil ? Date() : nil
  }

  private func warmupCard(_ set: LoggedSet) -> some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 0) {
        Text("أول شي مجموعة إحماء").font(.textBold(16))
        Text(verbatim: "\(AmountUnit.reps.text(set.amount)) بوزن \(set.weight?.text ?? "")").font(.text(15)).foregroundStyle(Color.inkSecondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      IconButton("xmark", "بدون إحماء") { skipsWarmup = true }.foregroundStyle(Color.inkSecondary)
      Button { model.log(set, for: exercise) } label: {
        Text("سويتها").font(.heading(17)).foregroundStyle(Color.deepGreen).padding(.horizontal, 16).frame(height: 44).background(Color.soft, in: Capsule())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("warmup-set")
    }
    .padding(.leading, 16).padding(.trailing, 10).padding(.vertical, 8)
    .card()
  }
}

/// Once for every machine with a stack.
private struct UnitQuestion: View {
  @Environment(AppModel.self) private var model
  let profile: ExerciseProfile
  @State private var unit: WeightUnit?

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      if let unit {
        Text("كم الفرق بين كل رقم واللي بعده؟").font(.heading(26, heavy: true))
        Text("شوف الأرقام على الدبابيس. تقدر تغيّره بعدين من خيارات التمرين.").font(.text(16)).foregroundStyle(Color.inkSecondary)
        LazyVGrid(columns: [GridItem(), GridItem()], spacing: 10) {
          ForEach(unit == .kg ? [2.5, 5, 7, 10] : [5, 10, 15, 20], id: \.self) { step in
            MainButton("\(number(step)) \(unit.name)", look: .outline, height: 64) { save(unit, step) }.accessibilityIdentifier("step-\(number(step))")
          }
        }
        Button("رجوع") { self.unit = nil }.font(.textBold(16)).frame(minHeight: 44)
      } else {
        Text("الجهاز كيلو أو باوند؟").font(.heading(26, heavy: true))
        Text("مكتوب على الجهاز. نسألك مرة وحدة لكل جهاز.").font(.text(16)).foregroundStyle(Color.inkSecondary)
        HStack(spacing: 10) {
          MainButton("كيلو", look: .outline, height: 72) { unit = .kg }.accessibilityIdentifier("unit-kg")
          MainButton("باوند", look: .outline, height: 72) { unit = .lb }.accessibilityIdentifier("unit-lb")
        }
      }
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func save(_ unit: WeightUnit, _ step: Double) {
    var profile = profile
    profile.load = LoadProfile(type: profile.load.type, unit: unit, scale: .step(step, from: profile.load.type == .assisted ? 0 : step))
    profile.unitConfirmed = true
    model.save(profile)
  }
}

// MARK: Rest

private struct RestClock: View {
  let size: CGFloat
  let ends: Date
  var body: some View {
    TimelineView(.periodic(from: .now, by: 0.25)) { _ in
      let left = max(0, Int(ends.timeIntervalSince(Now.date).rounded(.up)))
      Text(clock(left)).font(.heading(size, heavy: true)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
        .accessibilityLabel("باقي \(left) ثانية")
        .accessibilityIdentifier("rest-clock")
    }
    .dynamicTypeSize(...DynamicTypeSize.large)
  }
}

private extension View {
  /// Rings when the rest is over, but not when that was while the app was away.
  func ringsAtEnd(of ends: Date?, _ action: @escaping (_ late: Bool) -> Void) -> some View {
    task(id: ends) {
      guard let ends else { return }
      let left = ends.timeIntervalSince(Now.date)
      if left > 0 { try? await Task.sleep(for: .seconds(left)) }
      guard !Task.isCancelled else { return }
      action(Now.date.timeIntervalSince(ends) > 2)
    }
  }
}

private struct RestPanel: View {
  @Environment(AppModel.self) private var model
  let exercise: SessionExercise

  var body: some View {
    let session = model.open?.session
    VStack(spacing: 16) {
      if let session, let start = session.restStartedAt, let ends = session.restEnds {
        VStack(spacing: 0) {
          Text("ارتاح").font(.textBold(17)).foregroundStyle(Color.onStage)
          RestClock(size: 96, ends: ends)
          TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            GeometryReader { box in
              Capsule().fill(Color.action).frame(width: box.size.width * min(1, max(0, ends.timeIntervalSince(Now.date) / max(1, ends.timeIntervalSince(start)))))
            }
          }
          .frame(height: 12).background(Color.track, in: Capsule()).clipShape(Capsule())
          .accessibilityHidden(true)
        }
        .ringsAtEnd(of: ends) { late in if late { model.endRest() } else { model.restIsOver() } }
      }
      Spacer(minLength: 0)
      if let next = model.suggestion {
        HStack(spacing: 16) {
          VStack(alignment: .leading, spacing: 2) {
            Text("المجموعة الجاية").font(.textBold(17))
            Text(next.reason.text).font(.text(15)).foregroundStyle(Color.inkSecondary).accessibilityIdentifier("reason")
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          Group {
            if let weight = next.weight {
              HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(number(weight.value)).font(.heading(34, heavy: true))
                Text(weight.unit.name).font(.heading(18))
              }
              .accessibilityElement(children: .combine)
            } else { Text(exercise.unit.text(next.goal)).font(.heading(22, heavy: true)) }
          }
          .fixedSize()
          .accessibilityIdentifier("next-weight")
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .card()
      }
      Spacer(minLength: 0)
      HStack(spacing: 10) {
        MainButton("زد 30 ثانية", look: .soft) { model.extendRest() }.frame(width: 124).accessibilityIdentifier("more-rest")
        MainButton("ابدأ المجموعة") { model.endRest() }.accessibilityIdentifier("end-rest")
      }
    }
  }
}

/// After the last set of an exercise. The rest goes on here.
private struct FinishedPanel: View {
  @Environment(AppModel.self) private var model
  let exercise: SessionExercise
  let edit: () -> Void

  var body: some View {
    let next = model.open?.current, ends = model.open?.session.restEnds
    VStack(spacing: 12) {
      Spacer(minLength: 0)
      Text("خلصت التمرين").font(.heading(38, heavy: true)).accessibilityIdentifier("finished")
      if let coming = model.nextTime(exercise) {
        VStack(spacing: 2) {
          Text("المرة الجاية \(coming.weight.map { "تبدأ بوزن \($0.text)" } ?? "هدفك \(exercise.unit.text(coming.goal))")").font(.textBold(17))
          Text(coming.reason.text).font(.text(15)).foregroundStyle(Color.inkSecondary)
        }
        .multilineTextAlignment(.center)
      }
      if next != nil, let ends { RestClock(size: 56, ends: ends).padding(.top, 8) }
      Spacer(minLength: 0)
      if let next {
        MainButton("التالي: \(model.name(next))") { model.endRest() }.accessibilityIdentifier("next")
      } else {
        MainButton("أنهِ الجلسة") { model.finish() }.accessibilityIdentifier("finish")
      }
      Button(action: edit) { Text("عدّل المجموعات").font(.textBold(16)).foregroundStyle(Color.deepGreen).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }
        .buttonStyle(.plain)
    }
    .ringsAtEnd(of: next == nil ? nil : ends) { late in if !late { model.restIsOver() } }
  }
}
