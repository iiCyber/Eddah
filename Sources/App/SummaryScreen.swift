import EddahData
import SwiftUI

/// What was done, what is left, and what comes next time.
struct SummaryScreen: View {
  @Environment(AppModel.self) private var model
  let summary: SessionSummary

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        VStack(alignment: .leading, spacing: 18) {
          Text(summary.unfinished.isEmpty ? "خلصت \(summary.session.dayName ?? "الجلسة")" : summary.session.dayName ?? "الجلسة")
            .font(.heading(40, heavy: true)).lineLimit(2).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader).accessibilityIdentifier("summary-title")
          HStack(alignment: .top, spacing: 0) {
            fact("\(Int((summary.duration / 60).rounded()))", "دقيقة")
            fact("\(summary.done.count)", "تمارين")
            fact("\(summary.sets)", "مجموعة")
          }
        }
        .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 26)
        .onStage()

        VStack(alignment: .leading, spacing: 0) {
          if let status = model.backup, status.needsAttention {
            Label("الجلسة محفوظة بالجوال، بس بدون نسخة احتياطية.", systemImage: "exclamationmark.triangle.fill").font(.textMedium(15)).padding(.vertical, 12)
          }
          ForEach(summary.done) { row($0) }
          if !summary.unfinished.isEmpty {
            Text("ما كمّلته").font(.heading(22)).padding(.top, 20).padding(.bottom, 4)
            ForEach(summary.unfinished) { item in
              HStack {
                Text(model.name(item.exercise)).font(.text(17))
                Spacer()
                Text("باقي \(sets(item.left))").font(.text(15)).foregroundStyle(Color.inkSecondary)
              }
              .padding(.vertical, 8)
            }
          }
        }
        .padding(20)
      }
    }
    .scrollIndicators(.hidden)
    .safeAreaInset(edge: .top, spacing: 0) { Color.stage.frame(height: 0).background(Color.stage.ignoresSafeArea()) }
    .safeAreaInset(edge: .bottom) {
      MainButton("تم") { model.screen = .home }.padding(.horizontal, 20).padding(.vertical, 8).background(Color.page.ignoresSafeArea()).accessibilityIdentifier("done")
    }
  }

  private func fact(_ value: String, _ name: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(value).font(.heading(40, heavy: true)).monospacedDigit()
      Text(name).font(.textMedium(15)).foregroundStyle(Color.onStage)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  private func row(_ item: SessionSummary.Item) -> some View {
    HStack(alignment: .top, spacing: 14) {
      ExerciseTile(exercise: item.exercise.exerciseId)
      VStack(alignment: .leading, spacing: 2) {
        Text(model.name(item.exercise)).font(.textBold(17))
        ForEach(Array(lines(item.sets).enumerated()), id: \.offset) { Text($0.element).font(.text(15)).foregroundStyle(Color.inkSecondary) }
        if let next = item.next {
          Text("المرة الجاية: \(next.weight?.inKilograms ?? item.exercise.unit.text(next.goal))").font(.textBold(15)).foregroundStyle(Color.deepGreen)
          Text(next.reason.text).font(.text(14)).foregroundStyle(Color.inkSecondary)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.vertical, 10)
    .overlay(alignment: .bottom) { Color.line.frame(height: 1) }
    .accessibilityElement(children: .combine)
  }

  /// Sets with the same weight in one line.
  private func lines(_ sets: [SetLog]) -> [String] {
    var groups: [[SetLog]] = []
    for set in sets {
      if groups.last?.last?.load == set.load { groups[groups.count - 1].append(set) } else { groups.append([set]) }
    }
    return groups.map { group in
      let amounts = group.map { "\($0.amount)" }.joined(separator: "، ") + (group[0].amountUnit == .seconds ? " ثانية" : "")
      return group[0].load.map { "\($0.inKilograms): \(amounts)" } ?? amounts
    }
  }
}
