import EddahCore
import EddahData
import SwiftUI

/// Before the start: the machine and the program.
struct CardioSetupScreen: View {
  @Environment(AppModel.self) private var model
  /// The day of the plan it belongs to.
  let day: WeekDay
  @State private var machine = CardioMachine.treadmill
  @State private var program = CardioProgram.steady
  @State private var levels: LevelsRequest?

  /// `starts` when it was opened by the start button, the first time on a machine.
  private struct LevelsRequest: Identifiable { let starts: Bool; var id: Bool { starts } }

  private var planned: CardioProgram { day.plan.cardioProgram.flatMap(CardioProgram.init) ?? .free }
  private func minutes(of program: CardioProgram) -> Int? { program == planned ? day.plan.cardioMinutes : nil }

  var body: some View {
    VStack(spacing: 0) {
      VStack(spacing: 10) {
        HStack(spacing: 4) {
          IconButton("chevron.backward", "رجوع") { model.screen = .home }.accessibilityIdentifier("back")
          Text("الكارديو").font(.heading(28, heavy: true)).accessibilityAddTraits(.isHeader)
          Spacer()
        }
        .padding(.leading, -10)
        machines
        ExercisePicture(exercise: program.picture(on: machine)).frame(height: 170).padding(.bottom, 14)
      }
      .padding(.horizontal, 20)
      .onStage()

      ScrollView {
        VStack(spacing: 8) {
          ForEach(CardioProgram.allCases, id: \.self) { choice($0) }
          Button { levels = LevelsRequest(starts: false) } label: {
            Label("مستوياتك على \(machine.name)", systemImage: "slider.horizontal.3").font(.textBold(16)).foregroundStyle(Color.deepGreen)
              .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier("levels")
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
      }
      .scrollBounceBehavior(.basedOnSize)

      MainButton("ابدأ", icon: "play.fill") {
        if program != .free, !model.cardioLevels.known.contains(machine) { levels = LevelsRequest(starts: true) } else { start() }
      }
      .padding(.horizontal, 20).padding(.vertical, 8)
      .accessibilityIdentifier("start-cardio")
    }
    .onAppear { machine = model.cardioMachine; program = planned; Sound.shared.prepare() }
    .sheet(item: $levels) { request in
      LevelsEditor(machine: machine, starts: request.starts) { if request.starts { start() } }
    }
  }

  private func start() { model.startCardio(program, on: machine, minutes: minutes(of: program), day: day.plan.id) }

  private var machines: some View {
    HStack(spacing: 4) {
      ForEach(CardioMachine.allCases, id: \.self) { item in
        Button { machine = item } label: {
          Text(item.name).font(.textBold(16)).foregroundStyle(Color.deepGreen).frame(maxWidth: .infinity, minHeight: 44)
            .background(machine == item ? .white : .clear, in: RoundedRectangle(cornerRadius: 16)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(machine == item ? .isSelected : [])
        .accessibilityIdentifier("machine-\(item.rawValue)")
      }
    }
    .padding(4)
    .background(Color(hex: 0xA2DABF), in: RoundedRectangle(cornerRadius: 20))
  }

  private func choice(_ item: CardioProgram) -> some View {
    let phases = item.phases(on: machine, levels: model.cardioLevels, minutes: minutes(of: item)), isChosen = program == item
    return Button { program = item } label: {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 1) {
          Text(item.title).font(.heading(19))
          Text(item.about(on: machine)).font(.text(14)).foregroundStyle(Color.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if !phases.isEmpty { Text("\(phases.map(\.seconds).reduce(0, +) / 60) د").font(.heading(17)) }
      }
      .padding(.horizontal, 16).padding(.vertical, 8)
      .frame(minHeight: 60)
      .background(.white, in: RoundedRectangle(cornerRadius: 20))
      .overlay { if isChosen { RoundedRectangle(cornerRadius: 20).strokeBorder(Color.action, lineWidth: 3) } }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    .accessibilityIdentifier("program-\(item.rawValue)")
  }
}

/// What light, medium and strong are on one machine.
struct LevelsEditor: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  let machine: CardioMachine
  let starts: Bool
  let done: () -> Void
  @State private var levels = CardioLevels.suggested

  var body: some View {
    Sheet(title: "مستوياتك على \(machine.name)") {
      Text("مرة وحدة بس، وكل البرامج تمشي عليها. الأرقام اقتراح للبداية.").font(.text(16)).foregroundStyle(Color.inkSecondary)
      ForEach(CardioLevel.allCases, id: \.self) { level in
        VStack(alignment: .leading, spacing: 8) {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(level.name).font(.heading(22))
            Text(level.meaning).font(.text(15)).foregroundStyle(Color.inkSecondary)
          }
          if let speed = levels[machine, level].speed {
            row("السرعة", "\(level.rawValue)-speed", speed, step: 0.5, 0.5...25) { levels[machine, level].speed = $0 }
          }
          row(machine.grade, "\(level.rawValue)-grade", levels[machine, level].grade, step: machine == .treadmill ? 0.5 : 1, machine == .treadmill ? 0...30 : 1...40) {
            levels[machine, level].grade = $0
          }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
      }
      MainButton(starts ? "احفظ وابدأ" : "احفظ") {
        guard model.save(levels, for: machine) else { return }
        dismiss()
        done()
      }
      .accessibilityIdentifier("save-levels")
    }
    .onAppear { levels = model.cardioLevels }
  }

  private func row(_ name: String, _ id: String, _ value: Double, step: Double, _ range: ClosedRange<Double>, _ set: @escaping (Double) -> Void) -> some View {
    HStack(spacing: 12) {
      Text(name).font(.textMedium(16)).frame(maxWidth: .infinity, alignment: .leading)
      button("+", "زد \(name)", value < range.upperBound) { set(min(range.upperBound, value + step)) }.accessibilityIdentifier(id + "-up")
      Text(number(value)).font(.heading(26, heavy: true)).monospacedDigit().frame(width: 62).accessibilityIdentifier(id)
      button("−", "نقّص \(name)", value > range.lowerBound) { set(max(range.lowerBound, value - step)) }.accessibilityIdentifier(id + "-down")
    }
  }
  private func button(_ sign: String, _ label: String, _ isOn: Bool, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(sign).font(.heading(26)).foregroundStyle(Color.deepGreen).frame(width: 52, height: 48).background(Color.soft, in: RoundedRectangle(cornerRadius: 16))
    }
    .buttonStyle(.plain).buttonRepeatBehavior(.enabled).disabled(!isOn).accessibilityLabel(label)
  }
}

/// Design: design/source/Cardio.dc.html. Nothing has to be typed while the machine runs.
struct CardioScreen: View {
  @Environment(AppModel.self) private var model
  let run: CardioRun
  @State private var asksEnd = false

  var body: some View {
    TimelineView(.periodic(from: .now, by: 0.5)) { _ in
      let now = Now.date
      VStack(spacing: 0) {
        stage(now)
        VStack(spacing: 0) {
          if let current = run.current(at: now) {
            numbers(current.index, current.left)
            Spacer(minLength: 10)
            progress(current.index, now)
          } else if run.isFree {
            Spacer()
            Text(clock(Int(run.seconds(at: now)))).font(.heading(96, heavy: true)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).accessibilityIdentifier("cardio-clock")
            Text("الأرقام تدخلها في النهاية.").font(.text(16)).foregroundStyle(Color.inkSecondary)
          }
          Spacer(minLength: 10)
          buttons(now)
        }
        .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 8)
      }
    }
    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
    .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
  }

  private func stage(_ now: Date) -> some View {
    VStack(spacing: 0) {
      HStack(spacing: 4) {
        IconButton("chevron.backward", "رجوع") { model.screen = .home }.accessibilityIdentifier("back")
        VStack(alignment: .leading, spacing: 0) {
          Text(run.program.title).font(.heading(28, heavy: true)).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader).accessibilityIdentifier("cardio-title")
          Text(run.isFree ? run.machine.name : "\(run.machine.name)، باقي \(minutes(Int(((run.total - run.position(at: now)) / 60).rounded(.up))))")
            .font(.textMedium(15)).foregroundStyle(Color.onStage)
        }
        Spacer()
        if !run.isFree {
          IconButton(model.silentCoach ? "speaker.slash.fill" : "speaker.wave.2.fill", model.silentCoach ? "شغّل الصوت" : "اكتم الصوت") { model.toggleCoach() }
            .accessibilityIdentifier("coach")
        }
      }
      .padding(.leading, -10)
      ExercisePicture(exercise: run.program.picture(on: run.machine)).frame(maxWidth: 290, maxHeight: 222).padding(.bottom, 10)
    }
    .padding(.horizontal, 20)
    .onStage()
  }

  // MARK: Numbers

  /// The number that changes during the program is the large one.
  private func main(_ setting: CardioSetting) -> Double { run.program != .climb && run.machine == .treadmill ? setting.speed ?? setting.grade : setting.grade }
  private func side(_ setting: CardioSetting) -> String {
    guard run.machine == .treadmill, let speed = setting.speed else { return "سرعة مريحة لك" }
    return run.program == .climb ? "السرعة \(number(speed)) كم/س" : "الارتفاع \(number(setting.grade))"
  }
  private var mainName: String { run.program != .climb && run.machine == .treadmill ? "السرعة" : run.machine.grade }

  private func next(_ index: Int) -> String {
    guard index + 1 < run.phases.count else { return run.phases.count == 1 ? "" : "آخر مرحلة" }
    let value = main(run.phases[index + 1].setting)
    return value == main(run.phases[index].setting) ? "بعدها تثبت على \(number(value))" : "بعدها \(mainName) \(number(value))"
  }

  private func numbers(_ index: Int, _ left: Double) -> some View {
    let phase = run.phases[index]
    return HStack(alignment: .bottom, spacing: 12) {
      VStack(alignment: .leading, spacing: 0) {
        Text("\(mainName) الحين").font(.textBold(16)).foregroundStyle(Color.onStage)
        Text(number(main(phase.setting))).font(.heading(92, heavy: true)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
          .fixedSize(horizontal: false, vertical: true).frame(height: 88).accessibilityIdentifier("cardio-level")
        Text(side(phase.setting)).font(.text(15)).foregroundStyle(Color.inkSecondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      VStack(alignment: .trailing, spacing: 0) {
        Text(phase.level.map { "مستوى " + $0.name } ?? "باقي للمرحلة").font(.textBold(16)).foregroundStyle(Color.onStage).accessibilityIdentifier("cardio-phase")
        Text(clock(Int(left.rounded(.up)))).font(.heading(56, heavy: true)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
          .fixedSize(horizontal: false, vertical: true).frame(height: 62).accessibilityIdentifier("cardio-clock")
        Text(next(index)).font(.text(15)).foregroundStyle(Color.inkSecondary)
      }
      .frame(maxWidth: .infinity, alignment: .trailing)
    }
  }

  @ViewBuilder private func progress(_ index: Int, _ now: Date) -> some View {
    if run.phases.count == 1 {
      GeometryReader { box in Capsule().fill(Color.action).frame(width: box.size.width * run.position(at: now) / run.total) }
        .frame(height: 16).background(Color.track, in: Capsule()).clipShape(Capsule()).accessibilityHidden(true)
    } else {
      let values = run.phases.map { main($0.setting) }, top = max(1, values.max() ?? 1), many = values.count > 10
      HStack(alignment: .bottom, spacing: many ? 3 : 5) {
        ForEach(Array(values.enumerated()), id: \.offset) { i, value in
          VStack(spacing: 3) {
            if !many { Text(number(value)).font(.heading(16)).foregroundStyle(i == index ? Color.deepGreen : .inkSecondary).fixedSize() }
            RoundedRectangle(cornerRadius: many ? 5 : 9)
              .fill(i < index ? Color.action : i == index ? .white : .upcoming)
              .overlay { if i == index { RoundedRectangle(cornerRadius: many ? 5 : 9).strokeBorder(Color.action, lineWidth: many ? 3 : 4) } }
              .frame(height: 22 + 88 * value / top)
          }
          .frame(maxWidth: .infinity)
        }
      }
      .accessibilityHidden(true)
    }
  }

  @ViewBuilder private func buttons(_ now: Date) -> some View {
    HStack(spacing: 10) {
      MainButton(run.isPaused ? "كمّل" : "وقّف مؤقتًا") { model.toggleCardio() }.accessibilityIdentifier("pause")
      if let index = run.current(at: now)?.index, index + 1 < run.phases.count {
        MainButton("المرحلة الجاية", look: .soft) { model.skipPhase() }.frame(width: 140).accessibilityIdentifier("skip")
      }
    }
    Button { asksEnd = true } label: {
      Text("أنهِ الجلسة").font(.textBold(16)).foregroundStyle(Color.deepGreen).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("end-cardio")
    .confirmationDialog("تنهي الجلسة الحين؟", isPresented: $asksEnd, titleVisibility: .visible) {
      Button("أنهِ الجلسة") { model.endCardio() }
      Button("أكمّل", role: .cancel) {}
    }
  }
}

/// Everything is entered here, after the machine stopped. Only the time is needed.
struct CardioResultScreen: View {
  @Environment(AppModel.self) private var model
  let run: CardioRun
  @State private var seconds = 0
  @State private var distance: Double?
  @State private var peak: Double?
  @State private var effort: CardioLog.Effort?
  @State private var asksDelete = false

  private var mins: Int { Int((Double(seconds) / 60).rounded()) }

  var body: some View {
    VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 0) {
        Text("كيف كانت الجلسة؟").font(.heading(32, heavy: true)).accessibilityAddTraits(.isHeader).accessibilityIdentifier("result-title")
        Text(run.program.title + "، " + run.machine.name).font(.textMedium(16)).foregroundStyle(Color.onStage)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 20)
      .onStage()
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          StepperCard(id: "minutes", name: "المدة", caption: "دقيقة", value: "\(mins)", canType: true,
                      up: mins < 600 ? { seconds = (mins + 1) * 60 } : nil, down: mins > 1 ? { seconds = (mins - 1) * 60 } : nil) { seconds = Int(min(600, max(1, $0)) * 60) }
          StepperCard(id: "distance", name: "المسافة", caption: "كم، من شاشة الجهاز", value: distance.map { number($0) } ?? "–", canType: true,
                      up: { distance = min(200, ((distance ?? 0) * 10 + 1).rounded() / 10) },
                      down: distance.map { old in { distance = old > 0.1 ? ((old * 10 - 1).rounded() / 10) : nil } }) { distance = $0 > 0 ? min(200, $0) : nil }
          StepperCard(id: "peak", name: run.machine == .treadmill ? "أعلى ارتفاع" : "أعلى مقاومة", caption: run.machine == .treadmill ? "أعلى ارتفاع" : "أعلى مقاومة",
                      value: peak.map { number($0) } ?? "–", canType: true,
                      up: { peak = min(99, (peak ?? 0) + 1) }, down: peak.map { old in { peak = old > 0 ? max(0, old - 1) : nil } }) { peak = min(99, max(0, $0)) }
          Text("تقدر تتكلم وأنت تمشي؟").font(.textBold(17)).padding(.top, 4)
          HStack(spacing: 8) {
            ForEach([CardioLog.Effort.talk, .broken, .none], id: \.self) { item in
              Button { effort = effort == item ? nil : item } label: {
                Text(item.name).font(.textBold(15)).multilineTextAlignment(.center).foregroundStyle(effort == item ? .white : Color.deepGreen)
                  .padding(.horizontal, 4).frame(maxWidth: .infinity, minHeight: 60)
                  .background(effort == item ? Color.action : .soft, in: RoundedRectangle(cornerRadius: 18)).contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .accessibilityAddTraits(effort == item ? .isSelected : [])
              .accessibilityIdentifier("effort-\(item.rawValue)")
            }
          }
          HStack(spacing: 10) {
            if !run.isOver(at: Now.date) { link("ارجع للجلسة", "continue-cardio") { model.toggleCardio(); model.screen = .cardio } }
            link("احذف الجلسة", "delete-cardio") { asksDelete = true }
          }
        }
        .padding(20)
      }
      MainButton("احفظ") { model.finishCardio(CardioResult(seconds: seconds, distanceKm: distance, peak: peak, effort: effort)) }
        .padding(.horizontal, 20).padding(.vertical, 8).accessibilityIdentifier("save-cardio")
    }
    .onAppear { seconds = max(1, Int(run.seconds(at: Now.date).rounded())); peak = run.peak(at: Now.date) }
    .confirmationDialog("تحذف هالجلسة؟ ما راح تنحسب.", isPresented: $asksDelete, titleVisibility: .visible) {
      Button("احذفها", role: .destructive) { model.cancelCardio() }
      Button("إلغاء", role: .cancel) {}
    }
  }

  private func link(_ title: String, _ id: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).font(.textBold(16)).foregroundStyle(Color.deepGreen).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
    }
    .buttonStyle(.plain).accessibilityIdentifier(id)
  }
}

struct CardioSummaryScreen: View {
  @Environment(AppModel.self) private var model
  let summary: CardioSummary
  private var log: CardioLog { summary.log }
  private var isTreadmill: Bool { log.exerciseId == CardioMachine.treadmill.exercise }

  var body: some View {
    VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 18) {
        Text("خلصت \(summary.session.dayName ?? "الكارديو")").font(.heading(40, heavy: true)).lineLimit(2).minimumScaleFactor(0.7)
          .accessibilityAddTraits(.isHeader).accessibilityIdentifier("cardio-summary-title")
        HStack(alignment: .top, spacing: 0) {
          fact("\(mins(log.seconds))", "دقيقة")
          if let km = log.distanceKm { fact(number(km), "كم") }
          if let peak = log.peak { fact(number(peak), isTreadmill ? "أعلى ارتفاع" : "أعلى مقاومة") }
        }
      }
      .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 26)
      .onStage()
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          if let status = model.backup, status.needsAttention {
            Label("الجلسة محفوظة بالجوال، بس بدون نسخة احتياطية.", systemImage: "exclamationmark.triangle.fill").font(.textMedium(15)).padding(.bottom, 12)
          }
          row("الجهاز", isTreadmill ? CardioMachine.treadmill.name : CardioMachine.elliptical.name)
          if let effort = log.effort { row("الكلام", effort.name) }
          row("كارديو هالأسبوع", minutes(mins(summary.secondsThisWeek))).accessibilityIdentifier("cardio-week")
          if let old = summary.previous {
            row("المرة اللي قبل", ([minutes(mins(old.seconds))] + (old.distanceKm.map { ["\(number($0)) كم"] } ?? [])).joined(separator: "، ")).accessibilityIdentifier("cardio-previous")
            if let now = log.distanceKm, let before = old.distanceKm, now != before {
              row("فرق المسافة", "\(number(abs(now - before))) كم \(now > before ? "زيادة" : "أقل")")
            }
            Text("مقارنة بنفس الجهاز ونفس البرنامج.").font(.text(14)).foregroundStyle(Color.inkSecondary).padding(.top, 10)
          }
        }
        .padding(20)
      }
      MainButton("تم") { model.screen = .home }.padding(.horizontal, 20).padding(.vertical, 8).accessibilityIdentifier("done")
    }
  }

  private func mins(_ seconds: Int) -> Int { Int((Double(seconds) / 60).rounded()) }
  private func fact(_ value: String, _ name: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(value).font(.heading(40, heavy: true)).monospacedDigit()
      Text(name).font(.textMedium(15)).foregroundStyle(Color.onStage)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
  private func row(_ name: String, _ value: String) -> some View {
    HStack {
      Text(name).font(.text(17)).foregroundStyle(Color.inkSecondary)
      Spacer()
      Text(value).font(.textBold(17))
    }
    .padding(.vertical, 12)
    .overlay(alignment: .bottom) { Color.line.frame(height: 1) }
    .accessibilityElement(children: .combine)
  }
}
