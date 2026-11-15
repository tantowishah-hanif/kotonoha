/// A Dictionary entry's meanings in the Explanation language: JMdict's English glosses, or the local
/// definitions in another language (Japanese: Japanese Wiktionary). Falls back to English when the entry has
/// none in that language.
struct Definition: Equatable, Sendable {
  let senses: [String]
  /// True when `senses` come from the language's own definitions, not JMdict's English glosses.
  let isLocal: Bool
  /// True when the language has no definition for this entry, so `senses` are the English glosses.
  let isEnglishFallback: Bool

  init(entry: DictionaryEntry, language: ExplanationLanguage, store: DictionaryStore?) {
    let local =
      language.definitionCode.flatMap { code in
        store?.definitionSenses(entryID: entry.id, language: code)
      } ?? []
    isLocal = !local.isEmpty
    isEnglishFallback = !isLocal && language != .english
    senses =
      isLocal
      ? local
      : entry.senses.map { $0.glosses.prefix(3).joined(separator: ", ") }.filter { !$0.isEmpty }
  }

  /// The Meaning for the panel and the card: up to `maxSenses` senses (English: as `entry.meaning()`).
  func summary(maxSenses: Int = 2) -> String {
    senses.prefix(maxSenses).joined(separator: isLocal ? "／" : "; ")
  }
}
