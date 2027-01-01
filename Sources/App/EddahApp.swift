import SwiftUI

@main
struct EddahApp: App {
  var body: some Scene {
    WindowGroup {
      ExerciseScreen()
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "ar_SA@numbers=latn"))
        .preferredColorScheme(.light)
    }
  }
}
