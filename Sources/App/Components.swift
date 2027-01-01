import EddahCore
import SwiftUI

struct MainButton: View {
  enum Look { case main, soft, dark, outline }
  let title: String
  var look = Look.main
  var icon: String?
  var height: CGFloat = 60
  let action: () -> Void

  init(_ title: String, look: Look = .main, icon: String? = nil, height: CGFloat = 60, action: @escaping () -> Void) {
    self.title = title
    self.look = look
    self.icon = icon
    self.height = height
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        if let icon { Image(systemName: icon).font(.system(size: 18, weight: .bold)) }
        Text(title).font(.heading(20)).lineLimit(1).minimumScaleFactor(0.6)
      }
      .padding(.horizontal, 10)
      .frame(maxWidth: .infinity, minHeight: height)
      .foregroundStyle(look == .main || look == .dark ? .white : Color.deepGreen)
      .background(look == .main ? Color.action : look == .soft ? .soft : look == .dark ? .ink : .white, in: RoundedRectangle(cornerRadius: 20))
      .overlay { if look == .outline { RoundedRectangle(cornerRadius: 20).strokeBorder(Color.action, lineWidth: 2) } }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

struct IconButton: View {
  let icon, label: String
  let action: () -> Void
  init(_ icon: String, _ label: String, action: @escaping () -> Void) {
    self.icon = icon
    self.label = label
    self.action = action
  }
  var body: some View {
    Button(action: action) {
      Image(systemName: icon).font(.system(size: 21, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
  }
}

extension View {
  /// The mint surface at the top, also behind the clock of the phone.
  func onStage() -> some View {
    frame(maxWidth: .infinity)
      .background {
        UnevenRoundedRectangle(bottomLeadingRadius: 36, bottomTrailingRadius: 36).fill(Color.stage)
          .padding(.top, -1000)
          .ignoresSafeArea(edges: .top)
      }
  }
  /// Baloo leaves a lot of space between lines.
  func tightLines() -> some View { environment(\._lineHeightMultiple, 0.72) }
  func card() -> some View { background(.white, in: RoundedRectangle(cornerRadius: 24)) }
}

/// A still picture from `Pictures/`, made by tools/pictures.
struct ExercisePicture: View {
  @Environment(AppModel.self) private var model
  let exercise: String
  var body: some View {
    if let image = UIImage(contentsOfFile: model.content.picture(exercise)) {
      Image(uiImage: image).resizable().scaledToFit().accessibilityHidden(true)
    }
  }
}

struct ExerciseTile: View {
  let exercise: String
  var body: some View {
    ExercisePicture(exercise: exercise).padding(4).frame(width: 60, height: 60)
      .background(Color.tile, in: RoundedRectangle(cornerRadius: 16))
  }
}

/// Full is done, hollow is now, light is still to come.
struct Disc: View {
  enum State { case done, now, upcoming }
  let state: State
  let width, height, radius, line: CGFloat
  var body: some View {
    RoundedRectangle(cornerRadius: radius)
      .fill(state == .done ? Color.action : state == .now ? .white : .upcoming)
      .overlay { if state == .now { RoundedRectangle(cornerRadius: radius).strokeBorder(Color.action, lineWidth: line) } }
      .frame(width: width, height: height)
  }
}

/// A large number between + and −. Holding a button goes faster, tapping the number types it.
struct StepperCard: View {
  let id, name, caption: String
  let value: String
  let canType: Bool
  let up, down: (() -> Void)?
  let type: (Double) -> Void
  @State private var typing = false
  @State private var text = ""

  var body: some View {
    HStack(spacing: 0) {
      button("+", "زد \(name)", up).accessibilityIdentifier(id + "-up")
      Button { text = ""; typing = true } label: {
        VStack(spacing: 2) {
          Text(value).font(.heading(56, heavy: true)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            // The font has tall lines, and the number would shrink to fit.
            .fixedSize(horizontal: false, vertical: true).frame(height: 62)
          Text(caption).font(.text(15)).foregroundStyle(Color.inkSecondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      // `disabled` would fade the running clock.
      .allowsHitTesting(canType)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(name)
      .accessibilityValue("\(value) \(caption)")
      .accessibilityAddTraits(.isButton)
      .accessibilityIdentifier(id)
      button("−", "نقّص \(name)", down).accessibilityIdentifier(id + "-down")
    }
    .padding(14)
    .background(.white, in: RoundedRectangle(cornerRadius: 28))
    .alert(name, isPresented: $typing) {
      TextField(value, text: $text).keyboardType(.decimalPad)
      Button("تم") { if let value = parse(text) { type(value) } }
      Button("إلغاء", role: .cancel) {}
    }
  }

  private func button(_ sign: String, _ label: String, _ action: (() -> Void)?) -> some View {
    Button { action?() } label: {
      Text(sign).font(.heading(34)).foregroundStyle(Color.deepGreen).frame(width: 64, height: 64)
        .background(Color.soft, in: RoundedRectangle(cornerRadius: 22))
        .opacity(action == nil ? 0.4 : 1)
    }
    .buttonStyle(.plain)
    .buttonRepeatBehavior(.enabled)
    .disabled(action == nil)
    .accessibilityLabel(label)
  }
}

/// Also Arabic digits, and a comma.
func parse(_ text: String) -> Double? {
  let latin = text.compactMap { c -> String? in c.wholeNumberValue.map(String.init) ?? (".,٫،".contains(c) ? "." : nil) }.joined()
  return Double(latin)
}

/// The number of a set: weight and reps, for logging and for correcting.
struct SetNumbers: View {
  let load: LoadProfile
  let target: SetTarget
  /// In the unit of `load`.
  @Binding var weight: Double?
  @Binding var amount: Int
  /// The card shows a running clock.
  var running: Int?

  var body: some View {
    if let value = weight {
      StepperCard(id: "weight", name: "الوزن", caption: caption(value), value: number(value), canType: true,
                  up: load.above(value).map { next in { weight = next } },
                  down: lower(value)) { weight = $0 }
    } else if load.type == .bodyweight {
      Button { weight = load.above(0) } label: {
        Label("زد وزن", systemImage: "plus").font(.textBold(16)).foregroundStyle(Color.deepGreen).frame(maxWidth: .infinity, minHeight: 48)
          .background(Color.soft, in: RoundedRectangle(cornerRadius: 20))
      }
      .buttonStyle(.plain)
    }
    StepperCard(id: "amount", name: target.unit == .reps ? "العدات" : "الثواني",
                caption: running == nil ? "\(target.unit.name)، المطلوب \(target.min) إلى \(target.max)" : "ثانية، المطلوب \(target.min) إلى \(target.max)",
                value: "\(running ?? amount)", canType: running == nil,
                up: running == nil ? { amount = min(999, amount + step) } : nil,
                down: running == nil && amount > 0 ? { amount = max(0, amount - step) } : nil) { amount = min(999, max(0, Int($0))) }
  }

  private var step: Int { target.unit == .reps ? 1 : 5 }
  private func lower(_ value: Double) -> (() -> Void)? {
    if let next = load.below(value), next > 0 || load.type != .bodyweight { return { weight = next } }
    // Back to only the body.
    return load.type == .bodyweight ? { weight = nil } : nil
  }
  private func caption(_ value: Double) -> String {
    let unit = [load.unit.name, load.type.meaning].filter { !$0.isEmpty }.joined(separator: " ")
    return load.unit == .lb ? "\(unit)، يعني \(number(Weight(value, .lb).kilograms, digits: 1)) كجم" : unit
  }
}

/// Wraps its content in a sheet with a title and a button to close it.
struct Sheet<Content: View>: View {
  @Environment(\.dismiss) private var dismiss
  let title: String
  @ViewBuilder let content: Content
  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(title).font(.heading(26, heavy: true)).accessibilityAddTraits(.isHeader)
        Spacer()
        IconButton("xmark", "إغلاق") { dismiss() }.accessibilityIdentifier("close")
      }
      .padding(.leading, 20).padding(.trailing, 10).padding(.top, 14).padding(.bottom, 6)
      ScrollView { VStack(alignment: .leading, spacing: 14) { content }.padding(.horizontal, 20).padding(.bottom, 24) }
        .scrollBounceBehavior(.basedOnSize)
    }
    .background(Color.page.ignoresSafeArea())
    .presentationDragIndicator(.visible)
    .arabic()
  }
}
