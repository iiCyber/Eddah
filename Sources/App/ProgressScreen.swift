import EddahCore
import EddahData
import SwiftUI

/// Design: design/source/Progress.dc.html. Only numbers from the database.
struct ProgressScreen: View {
  enum Span: String, CaseIterable, Identifiable {
    case quarter = "3 شهور", year = "سنة", all = "الكل"
    var id: String { rawValue }
    var months: Int? { switch self { case .quarter: 3; case .year: 12; case .all: nil } }
  }
  private enum Shown: String, Identifiable { case body, cycle, year; var id: String { rawValue } }

  @Environment(AppModel.self) private var model
  @State private var chosen: String?
  @State private var span = Span.quarter
  @State private var point: ExerciseProgress.Point?
  /// 0 is this month.
  @State private var monthsBack = 0
  @State private var shown: Shown?

  var body: some View {
    let trained = model.trainedExercises()
    ScrollView {
      VStack(spacing: 0) {
        stage(trained)
        VStack(alignment: .leading, spacing: 30) {
          cardio
          month
          bodyCard
          summaries
        }
        .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 24)
      }
    }
    .scrollIndicators(.hidden)
    .safeAreaInset(edge: .top, spacing: 0) { Color.stage.frame(height: 0).background(Color.stage.ignoresSafeArea()) }
    .sheet(item: $shown) { item in
      switch item {
      case .body: BodySheet()
      case .cycle: Sheet(title: "ملخص الدورة") { if let report = model.cycleReport() { ReportView(report: report) } else { Text("الدورة تبدأ مع أول جلسة.").font(.text(17)) } }
      case .year: YearSheet()
      }
    }
  }

  // MARK: One exercise

  private func stage(_ trained: [String]) -> some View {
    let exercise = chosen.flatMap { trained.contains($0) ? $0 : nil } ?? trained.first
    return VStack(alignment: .leading, spacing: 12) {
      Text("تطوري").font(.heading(40, heavy: true)).tightLines().accessibilityAddTraits(.isHeader)
      if let exercise, let progress = model.progress(of: exercise) {
        ScrollView(.horizontal) {
          HStack(spacing: 8) {
            ForEach(trained, id: \.self) { id in
              Chip(name: model.content.name(id), isOn: id == exercise) { chosen = id; point = nil }.accessibilityIdentifier("lift-\(id)")
            }
          }
          .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -20)
        lift(progress)
      } else {
        Text("يبدأ الرسم بعد أول جلسة حديد، وكل جلسة تضيف نقطة.").font(.text(17)).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("no-progress")
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 20)
    .onStage()
  }

  @ViewBuilder private func lift(_ progress: ExerciseProgress) -> some View {
    let now = Now.date, start = span.months.flatMap { Calendar.current.date(byAdding: .month, value: -$0, to: now) } ?? progress.points.first?.date ?? now
    let points = progress.points.filter { $0.date >= start }
    if let current = point ?? progress.points.last {
      // The line below has the whole width, so that nothing moves while a finger is on the chart.
      HStack(alignment: .center) { headline(progress, current); Spacer(minLength: 8); spans }.padding(.top, 8)
      caption(progress, current, first: points.first).font(.textMedium(16)).foregroundStyle(Color.onStage).lineLimit(1).minimumScaleFactor(0.7)
      if points.count < 2 {
        Text(progress.points.count < 2 ? "الرسم يبدأ من ثاني جلسة لهالتمرين." : "ما فيه جلستين في هالمدة. جرّب مدة أطول.")
          .font(.text(16)).frame(maxWidth: .infinity, minHeight: 120, alignment: .leading).accessibilityIdentifier("short-chart")
      } else {
        ProgressChart(values: points.map { .init(date: $0.date, value: progress.value($0), text: text(progress, $0)) }, start: start, end: now, steps: true,
                      selected: Binding { point.flatMap { p in points.firstIndex(of: p) } } set: { point = $0.map { points[$0] } })
          .frame(height: 160)
          .accessibilityIdentifier("chart")
        HStack {
          Text(span == .quarter ? "قبل 3 شهور" : span == .year ? "قبل سنة" : day(start))
          Spacer()
          Text("اليوم")
        }
        .font(.text(14)).foregroundStyle(Color.onStage)
      }
      records(progress)
    }
  }

  private func headline(_ progress: ExerciseProgress, _ current: ExerciseProgress.Point) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 6) {
      Text(number(progress.value(current), digits: 1)).font(.heading(60, heavy: true)).tightLines().monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).accessibilityIdentifier("now")
      Text(unit(progress)).font(.heading(24, heavy: true)).lineLimit(1)
    }
    .dynamicTypeSize(...DynamicTypeSize.large)
    .accessibilityElement(children: .combine)
  }
  private func caption(_ progress: ExerciseProgress, _ current: ExerciseProgress.Point, first: ExerciseProgress.Point?) -> Text {
    if point != nil { Text(verbatim: "\(day(current.date))، \(text(progress, current))") }
    else if let weight = current.weight, weight.unit == .lb { Text("على الجهاز \(weight.text)") }
    else if let first, first.id != current.id { Text(verbatim: "بدأت بـ \(number(progress.value(first), digits: 1)) \(unit(progress))") }
    else { Text(day(current.date)) }
  }

  private var spans: some View {
    HStack(spacing: 4) {
      ForEach(Span.allCases) { item in
        Button { span = item; point = nil } label: {
          Text(item.rawValue).font(.textBold(15)).foregroundStyle(Color.deepGreen).padding(.horizontal, 10).frame(minHeight: 44)
            .background(item == span ? Color.white : .clear, in: RoundedRectangle(cornerRadius: 14)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(item == span ? .isSelected : [])
        .accessibilityIdentifier("span-\(item)")
      }
    }
    .dynamicTypeSize(...DynamicTypeSize.xLarge)
    .fixedSize()
    .padding(4)
    .background(Color(hex: 0xA2DABF), in: RoundedRectangle(cornerRadius: 18))
  }

  @ViewBuilder private func records(_ progress: ExerciseProgress) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      if !progress.isCalibrated {
        Text("الأرقام القياسية تبدأ بعد ما تثبت أوزانك في أول أسبوعين.")
      } else if progress.heaviest == nil && progress.mostReps == nil {
        Text("ما فيه رقم قياسي للحين.")
      }
      if let best = progress.heaviest { record(progress.lessIsBetter ? "أقل مساعدة" : "أعلى وزن", best) }
      if let most = progress.mostReps { record(most.unit == .reps ? "أكثر عدّات" : "أطول مدة", most) }
    }
    .font(.text(16)).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
  }
  private func record(_ title: String, _ record: ExerciseRecord) -> some View {
    (Text(title + ": ").font(.textBold(16)) + Text(record.text + "، " + day(record.date))).accessibilityIdentifier("record")
  }

  private func unit(_ progress: ExerciseProgress) -> String {
    switch progress.measure { case .weight: "كجم"; case .amount(let unit): unit.name }
  }
  private func text(_ progress: ExerciseProgress, _ point: ExerciseProgress.Point) -> String {
    switch progress.measure {
    case .weight: [point.weight?.inKilograms, point.unit.text(point.amount)].compactMap { $0 }.joined(separator: " × ")
    case .amount(let unit): unit.text(point.amount)
    }
  }

  // MARK: Cardio

  @ViewBuilder private var cardio: some View {
    let weeks = model.cardioWeeks(6), most = max(1, weeks.map(\.minutes).max() ?? 1)
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline) {
        Text("دقايق الكارديو").font(.heading(24)).accessibilityAddTraits(.isHeader)
        Spacer()
        Text("آخر 6 أسابيع").font(.text(15)).foregroundStyle(Color.inkSecondary)
      }
      if weeks.allSatisfy({ $0.seconds == 0 }) {
        Text("يبدأ الرسم بعد أول كارديو.").font(.text(16)).foregroundStyle(Color.inkSecondary).accessibilityIdentifier("no-cardio")
      } else {
        // The oldest is on the right, like the text.
        HStack(alignment: .bottom, spacing: 8) {
          ForEach(weeks) { week in
            VStack(spacing: 3) {
              Text("\(week.minutes)").font(.heading(16)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
              RoundedRectangle(cornerRadius: 10).fill(week.id == weeks.last?.id ? Color.action : .upcoming)
                .frame(height: max(3, 84 * CGFloat(week.minutes) / CGFloat(most)))
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(week.id == weeks.last?.id ? "هالأسبوع" : "أسبوع \(day(week.start))")
            .accessibilityValue(minutes(week.minutes))
          }
        }
        .frame(minHeight: 112, alignment: .bottom)
        HStack {
          Text("أسبوع \(day(weeks[0].start))")
          Spacer()
          Text("هالأسبوع")
        }
        .font(.text(14)).foregroundStyle(Color.inkSecondary)
      }
    }
  }

  // MARK: The month

  @ViewBuilder private var month: some View {
    let date = Calendar.current.date(byAdding: .month, value: -monthsBack, to: Now.date) ?? Now.date
    if let month = model.month(of: date) {
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text(monthName(month.start)).font(.heading(24)).accessibilityAddTraits(.isHeader).accessibilityIdentifier("month")
          Spacer()
          IconButton("chevron.backward", "الشهر اللي قبل") { monthsBack += 1 }
            .disabled(month.start <= (model.firstTraining ?? Now.date)).accessibilityIdentifier("month-before")
          IconButton("chevron.forward", "الشهر اللي بعد") { monthsBack -= 1 }.disabled(monthsBack == 0).accessibilityIdentifier("month-after")
        }
        HStack(alignment: .top, spacing: 8) {
          fact("\(month.trainingDays)", "يوم تمرين")
          fact("\(month.records.count)", "أرقام قياسية")
          fact(month.bodyChange.map { ltr(($0 > 0.05 ? "+" : $0 < -0.05 ? "−" : "") + number(abs($0), digits: 1)) } ?? "-", "كجم من وزنك")
        }
        if month.hasRamadan { Label("فيه أيام من رمضان، فقلة التمرين طبيعية.", systemImage: "moon.fill").font(.text(15)).foregroundStyle(Color.inkSecondary) }
        ForEach(month.records.reversed().prefix(5)) { record in
          HStack(spacing: 12) {
            ExerciseTile(exercise: record.exercise)
            VStack(alignment: .leading, spacing: 1) {
              Text(model.content.name(record.exercise)).font(.textBold(16))
              Text((record.kind == .heaviest ? "وزن جديد: " : "عدّات أكثر: ") + record.text).font(.text(15)).foregroundStyle(Color.inkSecondary)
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
      Text(name).font(.text(15)).foregroundStyle(Color.inkSecondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  // MARK: Body, cycle and year

  private var bodyCard: some View {
    let weeks = model.bodyWeeks()
    return VStack(alignment: .leading, spacing: 10) {
      Text("الجسم").font(.heading(24)).accessibilityAddTraits(.isHeader)
      if let last = weeks.last {
        Text("متوسط آخر أسبوع سجلته: \(number(last.kilograms, digits: 1)) كجم").font(.text(16)).accessibilityIdentifier("body-average")
      } else {
        Text("اختياري: وزنك، وقياساتك، وصورك. كلها تبقى في جوالك ونسختك الاحتياطية.").font(.text(16)).foregroundStyle(Color.inkSecondary)
      }
      MainButton(weeks.isEmpty ? "سجّل وزنك أو قياسك" : "افتح سجل الجسم", look: .soft, height: 52) { shown = .body }.accessibilityIdentifier("body")
    }
  }

  private var summaries: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("الملخصات").font(.heading(24)).accessibilityAddTraits(.isHeader)
      HStack(spacing: 10) {
        MainButton("الدورة", look: .soft, height: 52) { shown = .cycle }.accessibilityIdentifier("cycle-summary")
        MainButton("السنة", look: .soft, height: 52) { shown = .year }.accessibilityIdentifier("year-summary")
      }
    }
  }
}

extension ExerciseRecord {
  var text: String { [weight?.inKilograms, unit.text(amount)].compactMap { $0 }.joined(separator: " × ") }
}

private let arabicDates: Date.FormatStyle = {
  // Without this the region would choose the Hijri calendar.
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = .autoupdatingCurrent
  return Date.FormatStyle(locale: Locale(identifier: "ar_SA@numbers=latn;calendar=gregorian"), calendar: calendar, timeZone: .autoupdatingCurrent)
}()
/// 5 يناير, and the year when it is another one. Put together here, because iOS adds commas.
func day(_ date: Date) -> String {
  let short = date.formatted(arabicDates.day()) + " " + date.formatted(arabicDates.month(.wide))
  return Calendar.current.isDate(date, equalTo: Now.date, toGranularity: .year) ? short : short + " " + date.formatted(arabicDates.year())
}
func monthName(_ date: Date) -> String { date.formatted(arabicDates.month(.wide)) + " " + date.formatted(arabicDates.year()) }
func dayAndTime(_ date: Date) -> String { day(date) + "، " + date.formatted(arabicDates.hour().minute()) }

// MARK: The chart

/// One line from right to left. A tap or a swipe shows a point.
struct ProgressChart: View {
  struct Value: Hashable { let date: Date; let value: Double; let text: String }
  let values: [Value]
  let start, end: Date
  /// A weight stays until the next session, a body weight moves between them.
  let steps: Bool
  @Binding var selected: Int?

  var body: some View {
    GeometryReader { area in
      let size = area.size, spots = values.map { spot($0, size) }, shown = selected.flatMap { spots.indices.contains($0) ? spots[$0] : nil } ?? spots.last ?? .zero
      let line = path(spots)
      ZStack {
        Path { path in
          path.addPath(line)
          path.addLine(to: CGPoint(x: spots.last?.x ?? 0, y: size.height))
          path.addLine(to: CGPoint(x: spots.first?.x ?? 0, y: size.height))
          path.closeSubpath()
        }
        .fill(Color(hex: 0x9FDABD))
        line.stroke(Color.deepGreen, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        if selected != nil {
          Path { $0.move(to: CGPoint(x: shown.x, y: 0)); $0.addLine(to: CGPoint(x: shown.x, y: size.height)) }.stroke(Color.deepGreen.opacity(0.4), lineWidth: 1.5)
        }
        Circle().fill(.white).overlay { Circle().strokeBorder(Color.deepGreen, lineWidth: 4) }.frame(width: 18, height: 18).position(shown)
      }
      .contentShape(Rectangle())
      .gesture(DragGesture(minimumDistance: 14).onChanged { select($0.location.x, spots) })
      .simultaneousGesture(SpatialTapGesture().onEnded { select($0.location.x, spots) })
    }
    // The places are counted from the left.
    .environment(\.layoutDirection, .leftToRight)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(values.first.flatMap { first in values.last.map { "من \(first.text) في \(day(first.date)) إلى \($0.text) في \(day($0.date))" } } ?? "")
    .accessibilityValue(selected.flatMap { values.indices.contains($0) ? "\(day(values[$0].date))، \(values[$0].text)" : nil } ?? "")
    .accessibilityAdjustableAction { direction in
      let now = selected ?? values.count - 1
      selected = min(values.count - 1, max(0, direction == .increment ? now + 1 : now - 1))
    }
  }

  private func spot(_ value: Value, _ size: CGSize) -> CGPoint {
    let all = values.map(\.value), high = all.max() ?? 1, low = steps ? (all.min() ?? 0) * 0.7 : (all.min() ?? 0) - max(0.5, (high - (all.min() ?? 0)) * 0.3)
    let time = max(1, end.timeIntervalSince(start)), part = min(1, max(0, value.date.timeIntervalSince(start) / time))
    return CGPoint(x: size.width - 11 - (size.width - 22) * part, y: size.height - 12 - (size.height - 26) * (high > low ? (value.value - low) / (high - low) : 0.5))
  }
  private func path(_ spots: [CGPoint]) -> Path {
    Path { path in
      guard let first = spots.first else { return }
      path.move(to: first)
      for (before, spot) in zip(spots, spots.dropFirst()) {
        if steps { path.addLine(to: CGPoint(x: spot.x, y: before.y)) }
        path.addLine(to: spot)
      }
    }
  }
  private func select(_ x: CGFloat, _ spots: [CGPoint]) { selected = spots.indices.min { abs(spots[$0].x - x) < abs(spots[$1].x - x) } }
}

// MARK: The year

private struct YearSheet: View {
  @Environment(AppModel.self) private var model
  @State private var back = 0

  var body: some View {
    let year = Calendar.current.component(.year, from: Now.date) - back
    Sheet(title: "ملخص السنة") {
      HStack {
        Text(ltr("\(year)")).font(.heading(30, heavy: true)).accessibilityIdentifier("year")
        Spacer()
        IconButton("chevron.backward", "السنة اللي قبل") { back += 1 }
          .disabled(year <= Calendar.current.component(.year, from: model.firstTraining ?? Now.date)).accessibilityIdentifier("year-before")
        IconButton("chevron.forward", "السنة اللي بعد") { back -= 1 }.disabled(back == 0)
      }
      if let report = model.yearReport(year) {
        ReportView(report: report.report, most: 12)
        Text(verbatim: "\(count(report.records, "رقم قياسي واحد", "رقمين قياسيين", "أرقام قياسية", "رقم قياسي"))").font(.textBold(17)).accessibilityIdentifier("year-records")
      }
    }
  }
}
