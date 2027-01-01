import Player3D
import SwiftUI

/// Design: design/source/Exercise.dc.html
struct ExerciseScreen: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dismiss) private var dismiss
  @Environment(AppModel.self) private var model
  let exercise: String
  /// Shows how to add it to a plan.
  var fromLibrary = false
  @State private var adds = false
  @State private var failure: String?
  @State private var ready = false
  @State private var playing = true
  @State private var slow = false
  @State private var wrong = false
  /// Of the mistakes of this exercise.
  @State private var shownMistake = 0

  init(exercise: String, fromLibrary: Bool = false) {
    self.exercise = exercise
    self.fromLibrary = fromLibrary
  }

  private var data: Exercise? { model.content.exercises[exercise] }
  private var text: Content.Text? { model.content.texts[exercise] }
  private var name: String { model.content.name(exercise) }
  private var mistakes: [Exercise.Mistake] { data?.mistakes ?? [] }
  private var mistake: Exercise.Mistake? { mistakes.indices.contains(shownMistake) ? mistakes[shownMistake] : nil }
  private var isCardio: Bool { model.content.isCardio(exercise) }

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
            if !mistakes.isEmpty { formPicker }
            if wrong { explanation } else { correct }
            if fromLibrary {
              MainButton(isCardio ? "سجّل كارديو" : "أضفه لجدول", look: .soft, icon: "plus") { adds = true }.accessibilityIdentifier("add")
            }
            review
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
    .onAppear { if reduceMotion { playing = false } }
    .sheet(isPresented: $adds) { if isCardio { LogCardioSheet(exercise: exercise) } else { AddToPlanSheet(exercise: exercise) } }
  }

  private var stage: some View {
    VStack(spacing: 0) {
      HStack(spacing: 4) {
        IconButton("chevron.backward", "رجوع") { dismiss() }.accessibilityIdentifier("close")
        Text(name)
          .font(.heading(28, heavy: true))
          .lineLimit(1)
          .minimumScaleFactor(0.6)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 8)
        let isFavorite = model.favorites.contains(exercise)
        IconButton(isFavorite ? "heart.fill" : "heart", "مفضلة") { model.toggleFavorite(exercise) }
          .foregroundStyle(Color.deepGreen)
          .accessibilityAddTraits(isFavorite ? .isSelected : [])
          .accessibilityIdentifier("favorite")
      }
      .padding(.horizontal, 10)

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
    } else if let data {
      ExercisePlayer(data, library: model.content.library, playing: playing, speed: slow ? 0.5 : 1,
                     mistake: wrong ? mistake : nil, theme: wrong ? .blush : .mint, accent: .muscle,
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
        .accessibilityLabel(wrong ? "مجسم يوضح الغلط: \(mistake.map { model.content.mistake($0).title } ?? "")" : "مجسم يؤدي التمرين بالشكل الصحيح")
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
    VStack(alignment: .leading, spacing: 10) {
      muscles(model.content.muscles(of: exercise, main: true), role: "أساسية", color: .muscle)
      muscles(model.content.muscles(of: exercise, main: false), role: "مساعدة", color: .muscleHelper)
    }
    VStack(alignment: .leading, spacing: 12) {
      ForEach([("البداية", text?.start), ("الحركة", text?.move), ("النفس", text?.breath)], id: \.0) { title, step in
        if let step {
          HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(title).font(.textBold(17)).foregroundStyle(Color.deepGreen).frame(minWidth: 52, alignment: .leading)
            Text(step).font(.text(17)).fixedSize(horizontal: false, vertical: true)
          }
          .accessibilityElement(children: .combine)
        }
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

  @ViewBuilder private var explanation: some View {
    if mistakes.count > 1 {
      HStack(spacing: 8) {
        ForEach(mistakes.indices, id: \.self) { i in
          Button { shownMistake = i } label: {
            Text("\(i + 1)").font(.heading(20)).frame(width: 48, height: 44)
              .foregroundStyle(i == shownMistake ? .white : Color.wrongInk)
              .background(i == shownMistake ? Color.wrongInk : .wrongStage, in: RoundedRectangle(cornerRadius: 14))
          }
          .buttonStyle(.plain)
          .accessibilityLabel(model.content.mistake(mistakes[i]).title)
          .accessibilityAddTraits(i == shownMistake ? .isSelected : [])
          .accessibilityIdentifier("mistake-\(i + 1)")
        }
      }
    }
    if let mistake {
      let text = model.content.mistake(mistake)
      VStack(alignment: .leading, spacing: 8) {
        Text(text.title).font(.heading(26)).accessibilityAddTraits(.isHeader).accessibilityIdentifier("mistake-title")
        Text(text.text).font(.text(17))
        (Text("صححها: ").font(.textBold(17)).foregroundStyle(Color.deepGreen) + Text(text.fix).font(.text(17)))
      }
      .fixedSize(horizontal: false, vertical: true)
    }
  }

  /// docs/SPEC.md section 9: compared with sources, not approved by a trainer.
  @ViewBuilder private var review: some View {
    VStack(alignment: .leading, spacing: 4) {
      if let review = model.content.reviews[exercise] {
        Label("مراجع على مصادر", systemImage: "checkmark.seal").font(.textBold(14)).foregroundStyle(Color.deepGreen)
        if let notes = review.notes { Text(notes).font(.text(14)).fixedSize(horizontal: false, vertical: true) }
        HStack(spacing: 18) {
          // Opens Safari: the app itself has no network code.
          ForEach(review.sources, id: \.self) { source in
            if let url = URL(string: source.url) {
              Link(source.name, destination: url).font(.text(14)).underline().frame(minHeight: 44)
            }
          }
        }
      } else {
        Text("غير مراجع").font(.textBold(14))
        if text?.start == nil { Text("شرح الخطوات موجود لتمارين الجداول وبدائلها بس.").font(.text(14)) }
      }
    }
    .foregroundStyle(Color.inkSecondary)
    .accessibilityIdentifier("review")
  }
}
