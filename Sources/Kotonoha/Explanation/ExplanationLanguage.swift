/// The language of the Meaning, Hint and examples (Settings → Explanation language).
enum ExplanationLanguage: String, Codable, CaseIterable, Sendable {
  case english
  case japanese

  /// The `definitions` table's language code, or nil when JMdict's own glosses are the definitions (English).
  /// Another language needs only a case here and its rows in the dictionary file.
  var definitionCode: String? {
    switch self {
    case .english: nil
    case .japanese: "ja"
    }
  }
}
