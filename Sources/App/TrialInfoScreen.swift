import SwiftUI

/// What signing did to the app, and the licences that have to ship with it.
struct TrialInfoScreen: View {
  @Environment(\.dismiss) private var dismiss

  private static let expectedID = "com.iicyber.eddah"
  private var bundleID: String { Bundle.main.bundleIdentifier ?? "-" }
  private func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "-" }

  private static let licenses = [
    ("مجسمات وحركات التمارين (talktofit-3d-exercises)", "Data3D/LICENSE.txt"),
    ("أجهزة النادي (gym3d)", "Data3D/equipment/gym3d-LICENSE.txt"),
    ("خط Baloo Bhaijaan 2", "BalooBhaijaan2-OFL.txt"),
    ("خط IBM Plex Sans Arabic", "IBMPlexSansArabic-OFL.txt"),
    ("قاعدة البيانات (GRDB)", "GRDB-LICENSE.txt"),
  ]

  var body: some View {
    NavigationStack {
      List {
        Section {
          LabeledContent("Bundle ID") { Text(bundleID).accessibilityIdentifier("bundle-id") }
          LabeledContent("الإصدار", value: "\(info("CFBundleShortVersionString")) (\(info("CFBundleVersion")))")
          LabeledContent("iOS", value: UIDevice.current.systemVersion)
        } header: {
          Text("بعد التوقيع")
        } footer: {
          Text(bundleID == Self.expectedID
            ? "المعرف ما تغيّر مع التوقيع."
            : "أداة التوقيع غيّرت المعرف. الأصلي \(Self.expectedID). خلّه ثابت، أو التحديث ينزل كتطبيق ثاني.")
        }
        Section("الرخص") {
          ForEach(Self.licenses, id: \.1) { name, file in
            NavigationLink(name) { LicenseScreen(name: name, file: file) }
          }
        }
      }
      .font(.text(16))
      .navigationTitle("نسخة تجريبية")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("تم") { dismiss() } } }
    }
    .tint(.action)
  }
}

private struct LicenseScreen: View {
  let name, file: String

  var body: some View {
    ScrollView {
      Text((try? String(contentsOf: Bundle.main.bundleURL.appending(path: file), encoding: .utf8)) ?? "ملف الرخصة ناقص")
        .font(.footnote)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityIdentifier("license")
    }
    .navigationTitle(name)
    .navigationBarTitleDisplayMode(.inline)
  }
}
