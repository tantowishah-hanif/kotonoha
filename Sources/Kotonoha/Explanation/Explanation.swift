import Foundation

/// What Claude returns for a Word (see GLOSSARY.md).
struct Explanation: Codable, Equatable, Sendable {
  struct Example: Codable, Equatable, Sendable {
    /// Japanese sentence with the Word, as it appears, wrapped in exactly one `<b>…</b>`.
    var ja: String
    var en: String
  }

  var isWord: Bool
  var reason: String
  var dictionaryForm: String
  var reading: String
  var meaningEn: String
  var hint: String
  var usage: String
  var scenarios: [String]
  var example: Example
  var formalityLevel: FormalityLevel
  var formalityNote: String
}
