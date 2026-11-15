/// How a deck contributes Known words for i+1 examples.
enum KnownWordMode: String, CaseIterable, Sendable {
  case none
  case started
  case all
}
