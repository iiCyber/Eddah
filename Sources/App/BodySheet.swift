import EddahData
import PhotosUI
import SwiftUI

enum BodyPlace: String, CaseIterable, Identifiable {
  case waist, hips, chest, arm, thigh, neck
  var id: String { rawValue }
  var name: String {
    switch self {
    case .waist: "الخصر"
    case .hips: "الحوض"
    case .chest: "الصدر"
    case .arm: "الذراع"
    case .thigh: "الفخذ"
    case .neck: "الرقبة"
    }
  }
}

/// Weight, measurements and photos. All of it is optional, and it never leaves the phone and its backup.
struct BodySheet: View {
  @Environment(AppModel.self) private var model
  @State private var weight: Double?
  @State private var selected: Int?
  @State private var fields: [BodyPlace: String] = [:]
  @State private var measures = false
  @State private var picked: PhotosPickerItem?
  @State private var large: BodyLog?
  @State private var deleting: BodyLog?

  var body: some View {
    let logs = model.bodyLogs(), weeks = model.bodyWeeks()
    Sheet(title: "سجل الجسم") {
      let value = weight ?? logs.compactMap(\.weightKg).first ?? 75
      StepperCard(id: "body-weight", name: "وزنك", caption: "كجم", value: number(value, digits: 1), canType: true,
                  up: value < 300 ? { weight = ((value + 0.1) * 10).rounded() / 10 } : nil,
                  down: value > 30 ? { weight = ((value - 0.1) * 10).rounded() / 10 } : nil) { weight = min(300, max(30, $0)) }
      MainButton("سجّل وزن اليوم") { if model.log(BodyLog(loggedAt: Now.date, weightKg: value)) { weight = nil } }.accessibilityIdentifier("save-weight")

      if weeks.count >= 2 {
        Text("متوسط كل أسبوع").font(.heading(20)).padding(.top, 8)
        ProgressChart(values: weeks.map { .init(date: $0.start, value: $0.kilograms, text: "\(number($0.kilograms, digits: 1)) كجم") },
                      start: weeks[0].start, end: weeks.last!.start, steps: false, selected: $selected)
          .frame(height: 130).padding(10).background(Color.stage, in: RoundedRectangle(cornerRadius: 24))
        let shown = weeks[min(weeks.count - 1, selected ?? weeks.count - 1)]
        Text(verbatim: "أسبوع \(day(shown.start)): \(number(shown.kilograms, digits: 1)) كجم").font(.text(16))
      } else {
        Text("الرسم يبدأ من ثاني أسبوع تسجّل فيه وزنك. نعرض متوسط الأسبوع لأن وزن اليوم يتغير مع الموية والأكل.").font(.text(15)).foregroundStyle(Color.inkSecondary)
      }

      measurements(logs)
      photos(logs)

      if !logs.isEmpty {
        Text("كل التسجيلات").font(.heading(20)).padding(.top, 8)
        VStack(spacing: 0) {
          ForEach(logs.prefix(60)) { log in
            HStack {
              VStack(alignment: .leading, spacing: 1) {
                Text(what(log)).font(.textBold(16))
                Text(dayAndTime(log.loggedAt)).font(.text(14)).foregroundStyle(Color.inkSecondary)
              }
              .frame(maxWidth: .infinity, alignment: .leading)
              IconButton("trash", "احذف \(what(log))") { deleting = log }
            }
            .padding(.vertical, 6)
            .overlay(alignment: .bottom) { Color.line.frame(height: 1) }
          }
        }
        .padding(.horizontal, 14)
        .card()
      }
    }
    .confirmationDialog("تحذف هالتسجيل؟", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }, titleVisibility: .visible, presenting: deleting) { log in
      Button("احذف", role: .destructive) { model.delete(log) }
      Button("إلغاء", role: .cancel) {}
    } message: { log in if log.photo != nil { Text("الصورة تنحذف من التطبيق. نسختها في مجلد النسخ الاحتياطي تبقى لين تحذفها بنفسك.") } }
    .fullScreenCover(item: $large) { log in PhotoScreen(log: log).arabic() }
    .onChange(of: picked) { _, item in
      guard let item else { return }
      picked = nil
      Task { await model.addPhoto(try? await item.loadTransferable(type: Data.self)) }
    }
  }

  private func what(_ log: BodyLog) -> String {
    if let weight = log.weightKg { return "\(number(weight, digits: 1)) كجم" }
    if let all = log.measurements { return BodyPlace.allCases.compactMap { place in all[place.rawValue].map { "\(place.name) \(number($0, digits: 1))" } }.joined(separator: "، ") }
    return "صورة"
  }

  @ViewBuilder private func measurements(_ logs: [BodyLog]) -> some View {
    Text("القياسات بالسنتيمتر").font(.heading(20)).padding(.top, 8)
    let all = logs.compactMap(\.measurements)
    ForEach(BodyPlace.allCases) { place in
      let values = all.compactMap { $0[place.rawValue] }
      if let last = values.first {
        HStack {
          Text(place.name).font(.text(17))
          Spacer()
          Text(number(last, digits: 1)).font(.heading(20)).monospacedDigit()
          if values.count > 1, let first = values.last { Text("بدأت بـ \(number(first, digits: 1))").font(.text(14)).foregroundStyle(Color.inkSecondary) }
        }
        .accessibilityElement(children: .combine)
      }
    }
    if measures {
      VStack(spacing: 0) {
        ForEach(BodyPlace.allCases) { place in
          HStack {
            Text(place.name).font(.text(17))
            Spacer()
            TextField("سم", text: Binding { fields[place] ?? "" } set: { fields[place] = $0 })
              .keyboardType(.decimalPad).multilineTextAlignment(.center).font(.heading(20)).frame(width: 96, height: 46)
              .background(Color.page, in: RoundedRectangle(cornerRadius: 14)).accessibilityLabel(place.name).accessibilityIdentifier("measure-\(place.rawValue)")
          }
          .padding(.vertical, 5)
        }
      }
      .padding(14).card()
      let entered = fields.compactMapValues { parse($0) }.filter { (10...300).contains($0.value) }
      MainButton("احفظ القياسات") {
        if model.log(BodyLog(loggedAt: Now.date, measurements: Dictionary(uniqueKeysWithValues: entered.map { ($0.key.rawValue, $0.value) }))) { measures = false; fields = [:] }
      }
      .disabled(entered.isEmpty).opacity(entered.isEmpty ? 0.5 : 1).accessibilityIdentifier("save-measures")
    } else {
      MainButton("سجّل قياسات", look: .soft, height: 52) { measures = true }.accessibilityIdentifier("measures")
    }
  }

  @ViewBuilder private func photos(_ logs: [BodyLog]) -> some View {
    Text("الصور").font(.heading(20)).padding(.top, 8)
    let all = logs.filter { $0.photo != nil }
    if !all.isEmpty {
      LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: 3), spacing: 8) {
        ForEach(all) { log in
          Button { large = log } label: {
            VStack(spacing: 2) {
              BodyPhoto(log: log, side: 320).frame(height: 140).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 16))
              Text(day(log.loggedAt)).font(.text(13)).foregroundStyle(Color.inkSecondary)
            }
          }
          .buttonStyle(.plain)
          .accessibilityLabel("صورة \(day(log.loggedAt))")
        }
      }
    }
    PhotosPicker(selection: $picked, matching: .images) {
      Label("أضف صورة", systemImage: "photo").font(.heading(20)).foregroundStyle(Color.deepGreen).frame(maxWidth: .infinity, minHeight: 52)
        .background(Color.soft, in: RoundedRectangle(cornerRadius: 20))
    }
    .accessibilityIdentifier("add-photo")
    Text("تبقى في جوالك وفي مجلد نسختك الاحتياطية بس. تقدر توقف نسخها من الإعدادات.").font(.text(14)).foregroundStyle(Color.inkSecondary)
  }
}

private struct BodyPhoto: View {
  @Environment(AppModel.self) private var model
  let log: BodyLog
  let side: CGFloat
  var fits = false
  @State private var image: UIImage?

  var body: some View {
    ZStack {
      Color.tile
      if let image { Image(uiImage: image).resizable().aspectRatio(contentMode: fits ? .fit : .fill) } else { Image(systemName: "photo").foregroundStyle(Color.inkSecondary) }
    }
    .task(id: log.photo) {
      guard let name = log.photo else { return }
      let url = model.photoFolder.appending(path: name), side = self.side
      image = await Task.detached { UIImage(contentsOfFile: url.path)?.fitting(side) }.value
    }
  }
}

private struct PhotoScreen: View {
  @Environment(\.dismiss) private var dismiss
  let log: BodyLog
  var body: some View {
    VStack(spacing: 0) {
      HStack { Text(day(log.loggedAt)).font(.heading(24)); Spacer(); IconButton("xmark", "إغلاق") { dismiss() } }.padding(.leading, 20).padding(.trailing, 10)
      BodyPhoto(log: log, side: 2000, fits: true)
    }
    .background(Color.page.ignoresSafeArea())
  }
}

extension UIImage {
  /// Not larger than `side`. Drawing it again also leaves out the place and the time of the camera.
  func fitting(_ side: CGFloat) -> UIImage {
    let scale = min(1, side / max(size.width, size.height, 1)), target = CGSize(width: size.width * scale, height: size.height * scale)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: target, format: format).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
  }
}
