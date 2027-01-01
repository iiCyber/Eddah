import EddahCore
import Testing

@Suite struct SearchTests {
  @Test(arguments: [
    ("إنكلاين دمبل برس", "انكلاين"), ("إنكلاين دمبل برس", "برس إنكلاين"), ("أرنولد برس", "ارنولد"), ("عقلة قبضة واسعة", "عقله قبضه"),
    ("مشية الدب", "مَشْيَة"), ("Dumbbell Incline Bench Press", "incline BENCH"), ("Step-Up", "step up"), ("World’s Greatest Stretch", "world s"),
    ("رمي الكرة", "رمى"), ("فرد الذراع", "الذراع  فرد"), ("آرك ترينر", "ارك"), ("هايكنق", "هايكنق "),
  ]) func finds(name: String, query: String) { #expect(Search.matches(Search.key(name), Search.key(query))) }

  @Test func doesNotFindOthers() {
    #expect(!Search.matches(Search.key("بنش برس"), Search.key("برس كتف")))
    #expect(Search.matches(Search.key("بنش برس"), Search.key("  ")))
  }
}
