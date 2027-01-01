import EddahCore
import EddahData
import SwiftUI

/// Design: design/source/Library.dc.html
struct LibraryScreen: View {
  @State private var shown: Chosen?

  var body: some View {
    LibraryBrowser(title: "المكتبة") { shown = Chosen(id: $0) }
      .fullScreenCover(item: $shown) { ExerciseScreen(exercise: $0.id, fromLibrary: true).arabic() }
  }
}

/// An exercise for a sheet.
struct Chosen: Identifiable { let id: String }

/// Search, filters and the cards. Also used to choose an exercise for a plan.
struct LibraryBrowser: View {
  @Environment(AppModel.self) private var model
  let title: String
  /// Cardio cannot be counted in sets.
  var hidesCardio = false
  var close: (() -> Void)?
  let pick: (String) -> Void

  @State private var text = ""
  @State private var part: Content.Part?
  @State private var onlyFavorites = false
  @State private var place: Content.Place?
  @State private var tool: Content.Tool?
  @FocusState private var isTyping: Bool

  init(title: String, hidesCardio: Bool = false, close: (() -> Void)? = nil, pick: @escaping (String) -> Void) {
    self.title = title
    self.hidesCardio = hidesCardio
    self.close = close
    self.pick = pick
  }

  private var all: [Content.Entry] { hidesCardio ? model.content.entries.filter { !model.content.isCardio($0.id) } : model.content.entries }
  private var isFiltered: Bool { !text.isEmpty || part != nil || onlyFavorites || place != nil || tool != nil }

  var body: some View {
    let query = Search.key(text)
    let found = all.filter { entry in
      (part == nil || entry.parts.contains(part!)) && (place == nil || entry.place == place) && (tool == nil || entry.tool == tool)
        && (!onlyFavorites || model.favorites.contains(entry.id)) && (query.isEmpty || entry.matches(query))
    }
    return VStack(spacing: 0) {
      header(found.count)
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          places
          if !isFiltered { recent }
          if found.isEmpty { nothing } else {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .top), GridItem(.flexible(), alignment: .top)], spacing: 18) {
              ForEach(found) { entry in card(entry) }
            }
          }
        }
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 20)
      }
      .scrollDismissesKeyboard(.immediately)
      // Another result starts at its top.
      .id("\(query)|\(part?.rawValue ?? "")|\(onlyFavorites)|\(place?.rawValue ?? "")|\(tool?.rawValue ?? "")")
    }
  }

  private func header(_ count: Int) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        Text(title).font(.heading(close == nil ? 40 : 28, heavy: true)).tightLines().lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
        Spacer()
        Text(exercises(count)).font(.textMedium(15)).foregroundStyle(Color.onStage).accessibilityIdentifier("found")
        if let close { IconButton("xmark", "إغلاق", action: close).accessibilityIdentifier("close") }
      }
      HStack(spacing: 10) {
        Image(systemName: "magnifyingglass").font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.inkSecondary).accessibilityHidden(true)
        TextField("ابحث بالعربي أو الإنجليزي", text: $text).font(.textMedium(16)).autocorrectionDisabled().textInputAutocapitalization(.never)
          .submitLabel(.search).focused($isTyping).accessibilityIdentifier("find")
        if !text.isEmpty { IconButton("xmark.circle.fill", "امسح") { text = "" }.foregroundStyle(Color.inkSecondary).padding(.trailing, -10) }
      }
      .padding(.horizontal, 16).frame(minHeight: 50)
      .background(.white, in: RoundedRectangle(cornerRadius: 18))
      .onTapGesture { isTyping = true }
      ScrollView(.horizontal) {
        HStack(spacing: 8) {
          chip("الكل", part == nil && !onlyFavorites) { part = nil; onlyFavorites = false }
          chip("المفضلة", onlyFavorites) { onlyFavorites.toggle() }
          ForEach(Content.Part.allCases, id: \.self) { item in chip(item.name, part == item) { part = part == item ? nil : item } }
        }
        .padding(.horizontal, 20)
      }
      .scrollIndicators(.hidden)
      .padding(.horizontal, -20)
    }
    .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 16)
    .onStage()
  }

  private func chip(_ name: String, _ isOn: Bool, _ action: @escaping () -> Void) -> some View { Chip(name: name, isOn: isOn, action: action) }

  private var places: some View {
    HStack(spacing: 22) {
      ForEach([nil, Content.Place.gym, .home], id: \.self) { item in
        let isOn = place == item, name = item == nil ? "كل مكان" : item == .gym ? "النادي" : "البيت"
        Button { place = item } label: {
          Text(name).font(.heading(20)).foregroundStyle(isOn ? Color.deepGreen : .inkSecondary).lineLimit(1).frame(minHeight: 44)
            .overlay(alignment: .bottom) { Capsule().fill(isOn ? Color.action : .clear).frame(height: 4) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
      }
      Spacer(minLength: 0)
      Menu {
        Picker("الأداة", selection: $tool) {
          Text("كل الأدوات").tag(Content.Tool?.none)
          ForEach(Content.Tool.allCases, id: \.self) { Text($0.name).tag(Content.Tool?.some($0)) }
        }
      } label: {
        Label(tool?.name ?? "الأداة", systemImage: "line.3.horizontal.decrease").font(.textBold(15)).lineLimit(1).foregroundStyle(tool == nil ? Color.deepGreen : .white)
          .fixedSize()
          .padding(.horizontal, 14).frame(minHeight: 44)
          .background(tool == nil ? Color.soft : .action, in: Capsule())
      }
      .accessibilityIdentifier("tool")
    }
    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
  }

  @ViewBuilder private var recent: some View {
    let last = model.lastUsed.filter { !hidesCardio || !model.content.isCardio($0) }
    if !last.isEmpty {
      Text("آخر ما استخدمت").font(.heading(20))
      ScrollView(.horizontal) {
        HStack(alignment: .top, spacing: 12) {
          ForEach(last, id: \.self) { exercise in
            Button { pick(exercise) } label: {
              VStack(spacing: 4) {
                ExerciseTile(exercise: exercise)
                Text(model.content.name(exercise)).font(.text(13)).lineLimit(2).multilineTextAlignment(.center)
              }
              .frame(width: 84)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
        }
        .padding(.horizontal, 20)
      }
      .scrollIndicators(.hidden)
      .padding(.horizontal, -20)
      .accessibilityIdentifier("recent")
    }
  }

  private func card(_ entry: Content.Entry) -> some View {
    Button { isTyping = false; pick(entry.id) } label: {
      VStack(alignment: .leading, spacing: 0) {
        ExercisePicture(exercise: entry.id).padding(8).frame(maxWidth: .infinity).frame(height: 146)
          .background(Color.tile, in: RoundedRectangle(cornerRadius: 24))
          .overlay(alignment: .topTrailing) {
            if model.favorites.contains(entry.id) { Image(systemName: "heart.fill").font(.system(size: 15)).foregroundStyle(Color.action).padding(12).accessibilityLabel("مفضلة") }
          }
        Text(entry.name).font(.textBold(17)).padding(.top, 8)
        Text(entry.info).font(.text(14)).foregroundStyle(Color.inkSecondary)
      }
      .multilineTextAlignment(.leading)
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
      .accessibilityElement(children: .combine)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("card-" + entry.id)
  }

  private var nothing: some View {
    VStack(spacing: 12) {
      Text(onlyFavorites && model.favorites.isEmpty ? "ما عندك مفضلة للحين" : "ما لقينا تمرين بهذا الاسم").font(.heading(24)).multilineTextAlignment(.center)
      if onlyFavorites && model.favorites.isEmpty {
        Text("افتح أي تمرين واضغط القلب.").font(.text(16)).foregroundStyle(Color.inkSecondary)
      }
      MainButton("امسح البحث", height: 48) { text = ""; part = nil; onlyFavorites = false; place = nil; tool = nil }.frame(width: 180)
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 40)
  }
}

/// A filter, or a plan to look at.
struct Chip: View {
  let name: String
  let isOn: Bool
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Text(name).font(.textBold(16)).lineLimit(1).fixedSize().padding(.horizontal, 17).frame(minHeight: 46)
        .foregroundStyle(isOn ? .white : Color(hex: 0x0B4532))
        .background(isOn ? Color.deepGreen : .white, in: Capsule())
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}

/// Adds an exercise to a day with weights of any plan.
struct AddToPlanSheet: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  let exercise: String
  @State private var plan: String?

  var body: some View {
    let id = plan ?? model.activePlan ?? ""
    Sheet(title: "أضفه لجدول") {
      ScrollView(.horizontal) {
        HStack(spacing: 8) { ForEach(model.plans) { item in Chip(name: item.name, isOn: item.id == id) { plan = item.id } } }.padding(.horizontal, 20)
      }
      .scrollIndicators(.hidden)
      .padding(.horizontal, -20)
      if let days = model.draft(of: id)?.days.filter({ $0.day.type == .resistance }) {
        if days.isEmpty { Text("هالجدول ما فيه يوم مقاومة.").font(.text(16)).foregroundStyle(Color.inkSecondary) }
        ForEach(days) { day in
          let isThere = day.items.contains { $0.exerciseId == exercise }
          Button { if model.add(exercise, to: day.id, of: id) { dismiss() } } label: {
            HStack {
              VStack(alignment: .leading, spacing: 1) {
                Text(day.day.title).font(.textBold(17))
                Text(verbatim: "\(day.day.fullName)، \(exercises(day.items.count))").font(.text(14)).foregroundStyle(Color.inkSecondary)
              }
              Spacer()
              if isThere { Text("موجود").font(.textMedium(15)).foregroundStyle(Color.inkSecondary) } else {
                Image(systemName: "plus").font(.system(size: 18, weight: .bold)).foregroundStyle(Color.action)
              }
            }
            .padding(16)
            .card()
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .disabled(isThere)
          .accessibilityIdentifier("add-to-\(day.id)")
        }
        Text("ينضاف \(amount) في آخر اليوم، وتقدر تعدّله من الجداول.").font(.text(15)).foregroundStyle(Color.inkSecondary)
      }
    }
    .presentationDetents([.medium, .large])
  }

  private var amount: String { model.newItem(exercise).target }
}

/// A swim, a bike, a walk outside: what was done is entered at its end.
struct LogCardioSheet: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  let exercise: String
  @State private var minutes = 30
  @State private var distance: Double?
  @State private var effort: CardioLog.Effort?

  var body: some View {
    Sheet(title: "سجّل كارديو") {
      Text(model.content.name(exercise)).font(.textMedium(17)).foregroundStyle(Color.inkSecondary)
      StepperCard(id: "minutes", name: "المدة", caption: "دقيقة", value: "\(minutes)", canType: true,
                  up: minutes < 600 ? { minutes += minutes < 600 ? 1 : 0 } : nil, down: minutes > 1 ? { minutes = max(1, minutes - 1) } : nil) { minutes = Int(min(600, max(1, $0))) }
      StepperCard(id: "distance", name: "المسافة", caption: "كم، اختياري", value: distance.map { number($0) } ?? "–", canType: true,
                  up: { distance = min(200, ((distance ?? 0) * 10 + 1).rounded() / 10) },
                  down: distance.map { old in { distance = old > 0.1 ? ((old * 10 - 1).rounded() / 10) : nil } }) { distance = $0 > 0 ? min(200, $0) : nil }
      EffortPicker(effort: $effort)
      MainButton("احفظ") {
        if model.logCardio(exercise, CardioResult(seconds: minutes * 60, distanceKm: distance, effort: effort)) { dismiss() }
      }
      .accessibilityIdentifier("save-cardio")
    }
  }
}

struct EffortPicker: View {
  @Binding var effort: CardioLog.Effort?
  var body: some View {
    Text("تقدر تتكلم وأنت تتمرن؟").font(.textBold(17)).padding(.top, 4)
    HStack(spacing: 8) {
      ForEach([CardioLog.Effort.talk, .broken, .none], id: \.self) { item in
        Button { effort = effort == item ? nil : item } label: {
          Text(item.name).font(.textBold(15)).multilineTextAlignment(.center).foregroundStyle(effort == item ? .white : Color.deepGreen)
            .padding(.horizontal, 4).frame(maxWidth: .infinity, minHeight: 60)
            .background(effort == item ? Color.action : .soft, in: RoundedRectangle(cornerRadius: 18)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(effort == item ? .isSelected : [])
        .accessibilityIdentifier("effort-\(item.rawValue)")
      }
    }
  }
}
