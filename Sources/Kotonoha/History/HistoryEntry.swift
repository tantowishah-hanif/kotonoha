import Foundation

/// One looked-up Word with its finished Explanation (see GLOSSARY.md: History ≠ Library).
struct HistoryEntry: Codable, Equatable, Identifiable, Sendable {
  var id = UUID()
  var explanation: Explanation
  /// Whether the Example was written by AI (an i+1 example or Ask AI), so reopening needs no Claude call.
  var aiExample: Bool
  var language: ExplanationLanguage
  var lastLookedUp: Date
  var lookups: Int

  var word: String { explanation.dictionaryForm }
  var reading: String { explanation.reading }

  static func key(word: String, reading: String, language: ExplanationLanguage) -> String {
    "\(word)|\(reading)|\(language.rawValue)"
  }
  var key: String { Self.key(word: word, reading: reading, language: language) }
}
