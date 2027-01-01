import SwiftUI

@main
struct EddahApp: App {
  @State private var start = Result { try AppModel() }

  var body: some Scene {
    WindowGroup {
      Group {
        switch start {
        case .success(let model): RootScreen().environment(model)
        case .failure(let error): BrokenScreen(error: error) { start = Result { try AppModel() } }
        }
      }
      .arabic()
      .preferredColorScheme(.light)
    }
  }
}

extension View {
  /// Sheets need it again.
  func arabic() -> some View {
    environment(\.layoutDirection, .rightToLeft)
      .environment(\.locale, Locale(identifier: "ar_SA@numbers=latn"))
      .tint(.action)
      .foregroundStyle(Color.ink)
  }
}

/// The history cannot be opened. It is not touched, and the backups are still in their folder.
private struct BrokenScreen: View {
  let error: any Error
  let retry: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("ما قدرنا نفتح سجلك").font(.heading(32, heavy: true))
      Text("ما حذفنا شي. جرّب مرة ثانية، ولا تحذف التطبيق قبل ما تتأكد من نسختك الاحتياطية.").font(.text(17))
      Text(String(describing: error)).font(.footnote).textSelection(.enabled).environment(\.layoutDirection, .leftToRight)
      MainButton("جرّب مرة ثانية", action: retry)
    }
    .padding(20)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .background(Color.page.ignoresSafeArea())
  }
}

struct RootScreen: View {
  @Environment(AppModel.self) private var model
  @Environment(\.scenePhase) private var phase

  var body: some View {
    @Bindable var model = model
    Group {
      switch model.screen {
      case .welcome: WelcomeScreen()
      case .home: HomeScreen()
      case .warmup(let day): WarmupScreen(day: day)
      case .session: SessionScreen()
      case .summary(let summary): SummaryScreen(summary: summary)
      case .cardioSetup(let day): CardioSetupScreen(day: day)
      case .cardio: if let run = model.open?.cardio { CardioScreen(run: run) } else { HomeScreen() }
      case .cardioResult: if let run = model.open?.cardio { CardioResultScreen(run: run) } else { HomeScreen() }
      case .cardioSummary(let summary): CardioSummaryScreen(summary: summary)
      }
    }
    .background(Color.page.ignoresSafeArea())
    .alert("صار خطأ", isPresented: Binding { model.failure != nil } set: { if !$0 { model.failure = nil } }) {
      Button("طيب") {}
    } message: { Text(model.failure ?? "") }
    .onChange(of: phase) { _, new in if new == .active { model.cameBack() } }
    .task { await model.saveBackup() }
  }
}
