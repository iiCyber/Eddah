import EddahData
import Player3D
import SwiftUI

/// Design: design/source/Warmup.dc.html
struct WarmupScreen: View {
  @Environment(AppModel.self) private var model
  @Environment(\.scenePhase) private var phase
  let day: Int64

  @State private var index = 0
  /// Of the move that runs. nil is paused, then `left` counts.
  @State private var end: Date?
  @State private var left: TimeInterval = 0
  @State private var edits = false
  @State private var isReady = false

  private var moves: [WarmupMove] { model.warmup }
  private var move: WarmupMove? { moves.indices.contains(index) ? moves[index] : nil }

  var body: some View {
    VStack(spacing: 0) {
      stage
      VStack(alignment: .leading, spacing: 0) {
        progress
        Spacer(minLength: 12)
        if let move { current(move) } else { done }
        Spacer(minLength: 12)
        buttons
      }
      .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)
    }
    .onAppear { begin(0); UIApplication.shared.isIdleTimerDisabled = true }
    .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    .onChange(of: phase) { _, new in if new != .active { pause() } }
    .task(id: end) {
      guard let end else { return }
      try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
      guard !Task.isCancelled else { return }
      Bell.shared.ring()
      begin(index + 1)
    }
    .sheet(isPresented: $edits, onDismiss: { begin(0) }) { WarmupEditor() }
  }

  private func begin(_ new: Int) {
    index = new
    end = move.map { Date().addingTimeInterval(Double($0.seconds)) }
  }
  private func pause() {
    guard let end else { return }
    left = max(0, end.timeIntervalSinceNow)
    self.end = nil
  }
  private func seconds(at date: Date) -> Double { max(0, end?.timeIntervalSince(date) ?? left) }

  private var stage: some View {
    VStack(spacing: 0) {
      HStack(spacing: 4) {
        IconButton("chevron.backward", "رجوع") { model.screen = .home }.accessibilityIdentifier("back")
        Text("الإحماء").font(.heading(28, heavy: true)).accessibilityAddTraits(.isHeader)
        Spacer()
        if move != nil { Text("\(index + 1) من \(moves.count)").font(.textMedium(15)).foregroundStyle(Color.onStage) }
        IconButton("slider.horizontal.3", "عدّل الإحماء") { pause(); edits = true }.accessibilityIdentifier("edit-warmup")
      }
      .padding(.horizontal, 10)
      Group {
        if let move, let exercise = model.content.exercises[move.exercise] {
          ExercisePlayer(exercise, library: model.content.library, playing: end != nil, theme: .mint, accent: .muscle, onReady: { isReady = true })
            .opacity(isReady ? 1 : 0)
            .accessibilityElement()
            .accessibilityLabel("مجسم يؤدي \(move.name)")
            .accessibilityIdentifier("player")
        } else { ExercisePicture(exercise: model.items.first?.exerciseId ?? "").padding(30) }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .padding(.bottom, 16)
    }
    .frame(maxHeight: 420)
    .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 36, bottomTrailingRadius: 36))
    .onStage()
  }

  private var progress: some View {
    TimelineView(.animation(minimumInterval: 0.2, paused: end == nil)) { time in
      HStack(spacing: 6) {
        ForEach(Array(moves.enumerated()), id: \.element.id) { i, move in
          GeometryReader { box in
            Capsule().fill(Color.action)
              .frame(width: box.size.width * (i < index ? 1 : i == index ? 1 - seconds(at: time.date) / Double(move.seconds) : 0))
          }
          .frame(height: 10)
          .background(Color.track, in: Capsule())
          .clipShape(Capsule())
        }
      }
    }
    .accessibilityHidden(true)
  }

  @ViewBuilder private func current(_ move: WarmupMove) -> some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 4) {
        Text(move.name).font(.heading(32, heavy: true)).tightLines().lineLimit(2).minimumScaleFactor(0.7).accessibilityIdentifier("move")
        Text(move.cue).font(.text(17)).foregroundStyle(Color.inkSecondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      TimelineView(.periodic(from: .now, by: 0.2)) { time in
        Text("\(Int(seconds(at: time.date).rounded(.up)))").font(.heading(68, heavy: true)).monospacedDigit().fixedSize()
          .dynamicTypeSize(...DynamicTypeSize.large)
          .accessibilityLabel("باقي \(Int(seconds(at: time.date))) ثانية")
      }
    }
    Text(index + 1 < moves.count ? "بعدها \(moves[index + 1].name)" : "آخر حركة").font(.text(16)).foregroundStyle(Color.inkSecondary).padding(.top, 14)
  }

  private var done: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("جسمك جاهز").font(.heading(32, heavy: true))
      Text("ابدأ بمجموعة خفيفة قبل الوزن الثقيل.").font(.text(17)).foregroundStyle(Color.inkSecondary)
    }
  }

  @ViewBuilder private var buttons: some View {
    if move != nil {
      HStack(spacing: 10) {
        MainButton(end == nil ? "كمّل" : "وقّف مؤقتًا") {
          if end == nil { end = Date().addingTimeInterval(left) } else { pause() }
        }
        .accessibilityIdentifier("pause")
        MainButton("تخطّى", look: .soft) { begin(index + 1) }.frame(width: 124).accessibilityIdentifier("skip")
      }
      Button { model.begin(day) } label: {
        Text("تخطّى الإحماء كامل").font(.textBold(16)).foregroundStyle(Color.deepGreen).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("skip-all")
    } else {
      HStack(spacing: 10) {
        MainButton("ابدأ التمرين") { model.begin(day) }.accessibilityIdentifier("begin")
        MainButton("أعد الإحماء", look: .soft) { begin(0) }.frame(width: 124)
      }
    }
  }
}

/// Order, time, and which moves.
private struct WarmupEditor: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var moves: [WarmupMove] = []

  var body: some View {
    NavigationStack {
      List {
        Section {
          ForEach($moves) { $move in
            Stepper(value: $move.seconds, in: 15...120, step: 5) {
              VStack(alignment: .leading) {
                Text(move.name).font(.textBold(16))
                Text("\(move.seconds) ثانية").font(.text(14)).foregroundStyle(Color.inkSecondary)
              }
            }
          }
          .onMove { moves.move(fromOffsets: $0, toOffset: $1) }
          .onDelete { if moves.count > $0.count { moves.remove(atOffsets: $0) } }
        } footer: { Text("المجموع \(minutes(Int((Double(moves.map(\.seconds).reduce(0, +)) / 60).rounded())))").font(.text(14)) }
        Section { Button("رجّع الأصلي") { moves = model.content.warmup } }
      }
      .environment(\.editMode, .constant(.active))
      .navigationTitle("عدّل الإحماء")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) { Button("احفظ") { model.setWarmup(moves == model.content.warmup ? nil : moves); dismiss() } }
      }
    }
    .onAppear { moves = model.warmup }
    .arabic()
  }
}
