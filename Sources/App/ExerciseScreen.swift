import Player3D
import SwiftUI

/// Design: design/source/Exercise.dc.html
struct ExerciseScreen: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var trial: TrialExercise?
  @State private var failure: String?
  @State private var ready = false
  @State private var playing = true
  @State private var slow = false
  @State private var wrong = false
  @State private var showsInfo = false

  var body: some View {
    GeometryReader { screen in
      let top = screen.safeAreaInsets.top
      VStack(spacing: 0) {
        stage
          .padding(.top, top)
          .frame(height: (screen.size.height + top + screen.safeAreaInsets.bottom) * 0.557)
          .background(wrong ? Color.wrongStage : .stage)
          .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 36, bottomTrailingRadius: 36))
        ScrollView {
          VStack(alignment: .leading, spacing: 18) {
            formPicker
            if wrong { mistake } else { correct }
            Text("الشرح غير مراجع للحين")
              .font(.text(14))
              .foregroundStyle(Color.inkSecondary)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 20)
          .padding(.top, 18)
          .padding(.bottom, 30 + screen.safeAreaInsets.bottom)
        }
        .scrollIndicators(.hidden)
      }
      .ignoresSafeArea()
    }
    .background(Color.page.ignoresSafeArea())
    .foregroundStyle(Color.ink)
    .sheet(isPresented: $showsInfo) {
      TrialInfoScreen().environment(\.layoutDirection, .rightToLeft)
    }
    .task {
      if reduceMotion { playing = false }
      do {
        trial = try await Task.detached { try TrialExercise.load() }.value
      } catch { failure = String(describing: error) }
    }
  }

  private var stage: some View {
    VStack(spacing: 0) {
      HStack(spacing: 4) {
        Text(TrialExercise.name)
          .font(.heading(28, heavy: true))
          .lineLimit(1)
          .minimumScaleFactor(0.6)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 8)
        Button { showsInfo = true } label: {
          Image(systemName: "info.circle")
            .font(.system(size: 22, weight: .semibold))
            .frame(width: 44, height: 44)
        }
        .accessibilityLabel("عن النسخة التجريبية")
        .accessibilityIdentifier("info")
      }
      .padding(.horizontal, 20)

      player.frame(maxWidth: .infinity, maxHeight: .infinity)

      HStack(spacing: 10) {
        Button { playing.toggle() } label: {
          Image(systemName: playing ? "pause.fill" : "play.fill")
            .font(.system(size: 20, weight: .semibold))
            .frame(width: 52, height: 52)
            .background(.white, in: Circle())
        }
        .accessibilityLabel(playing ? "وقّف" : "شغّل")
        .accessibilityIdentifier("play")
        Button { slow.toggle() } label: {
          Text(slow ? "سرعة بطيئة" : "سرعة عادية")
            .font(.textBold(16))
            .padding(.horizontal, 18)
            .frame(height: 52)
            .background(.white, in: Capsule())
        }
        .accessibilityHint("يبدّل بين السرعة العادية والبطيئة")
        .accessibilityIdentifier("speed")
        Spacer(minLength: 0)
        Text("اسحب عشان تلفّه")
          .font(.textMedium(14))
          .foregroundStyle(Color(hex: 0x1F4A3D))
      }
      .lineLimit(1)
      .minimumScaleFactor(0.6)
      .foregroundStyle(Color.deepGreen)
      .padding(.horizontal, 20)
      .padding(.bottom, 18)
    }
    .buttonStyle(.plain)
  }

  @ViewBuilder private var player: some View {
    if let failure {
      VStack(spacing: 8) {
        Text("ما قدرنا نعرض المجسم").font(.heading(20))
        Text(failure).font(.text(14)).environment(\.layoutDirection, .leftToRight)
      }
      .padding(20)
      .accessibilityIdentifier("failure")
    } else if let trial {
      ExercisePlayer(trial.exercise, library: trial.library, playing: playing, speed: slow ? 0.5 : 1,
                     mistake: wrong ? trial.mistake : nil, theme: wrong ? .blush : .mint, accent: .muscle,
                     onReady: { ready = true }, onError: { failure = String(describing: $0) })
        .opacity(ready ? 1 : 0)
        .overlay { if !ready { ProgressView() } }
        // The close-up of a mistake is larger than the stage, so let it fade out above the buttons.
        .overlay(alignment: .bottom) {
          let color = wrong ? Color.wrongStage : .stage
          LinearGradient(colors: [color.opacity(0), color], startPoint: .top, endPoint: .bottom)
            .frame(height: 28)
            .allowsHitTesting(false)
        }
        .accessibilityElement()
        .accessibilityLabel(wrong ? "مجسم يوضح الغلط: \(TrialExercise.mistakeTitle)" : "مجسم يؤدي التمرين بالشكل الصحيح")
        .accessibilityValue(ready ? "" : "يحمّل")
        .accessibilityIdentifier("player")
    }
  }

  private var formPicker: some View {
    HStack(spacing: 4) {
      form("الصح", selected: !wrong, ink: .deepGreen) { wrong = false }
        .accessibilityIdentifier("right")
      form("الغلط الشائع", selected: wrong, ink: .wrongInk) { wrong = true }
        .accessibilityIdentifier("wrong")
    }
    .padding(4)
    .background(Color.track, in: RoundedRectangle(cornerRadius: 20))
  }

  private func form(_ title: String, selected: Bool, ink: Color, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title)
        .font(.heading(19))
        .foregroundStyle(selected ? ink : Color(hex: 0x3B564E))
        .frame(maxWidth: .infinity, minHeight: 46)
        .background(selected ? .white : .clear, in: RoundedRectangle(cornerRadius: 16))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  @ViewBuilder private var correct: some View {
    if let trial {
      VStack(alignment: .leading, spacing: 10) {
        muscles(trial.primary, role: "أساسية", color: .muscle)
        muscles(trial.helpers, role: "مساعدة", color: .muscleHelper)
      }
    }
    VStack(alignment: .leading, spacing: 12) {
      ForEach(TrialExercise.steps, id: \.0) { title, text in
        HStack(alignment: .firstTextBaseline, spacing: 14) {
          Text(title).font(.textBold(17)).foregroundStyle(Color.deepGreen).frame(minWidth: 52, alignment: .leading)
          Text(text).font(.text(17)).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
      }
    }
  }

  @ViewBuilder private func muscles(_ names: [String], role: String, color: Color) -> some View {
    if !names.isEmpty {
      HStack(spacing: 9) {
        RoundedRectangle(cornerRadius: 7).fill(color).frame(width: 20, height: 20).accessibilityHidden(true)
        (Text(names.joined(separator: " و")).font(.textBold(16)) + Text("، \(role)").font(.text(16)))
      }
    }
  }

  private var mistake: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(TrialExercise.mistakeTitle).font(.heading(26)).accessibilityAddTraits(.isHeader)
      Text(TrialExercise.mistakeText).font(.text(17))
      (Text("صححها: ").font(.textBold(17)).foregroundStyle(Color.deepGreen) + Text(TrialExercise.mistakeFix).font(.text(17)))
    }
    .fixedSize(horizontal: false, vertical: true)
  }
}
