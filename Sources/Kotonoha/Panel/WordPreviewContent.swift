/// What the Word preview shows for one word of an extracted sentence: its dictionary entry (the one the
/// list shows), its meanings in the Explanation language, and the other readings to pick from in a panel.
/// Built from the local dictionary only.
struct WordPreviewContent: Equatable {
  let candidate: WordExtractor.Candidate
  /// Nil for a word that isn't in the dictionary (テストサーバー).
  let entry: DictionaryEntry?
  let otherReadings: [String]
  let definition: Definition?
  let language: ExplanationLanguage

  init(
    candidate: WordExtractor.Candidate, store: DictionaryStore,
    language: ExplanationLanguage = .english
  ) {
    self.candidate = candidate
    self.language = language
    let entries = candidate.inDictionary ? store.entries(forForm: candidate.word) : []
    let shown =
      entries.first { $0.reading(for: candidate.word) == candidate.reading } ?? entries.first
    entry = shown
    var seen: Set<String> = [candidate.reading]
    otherReadings = entries.map { $0.reading(for: candidate.word) }.filter {
      seen.insert($0).inserted
    }
    definition = shown.map { Definition(entry: $0, language: language, store: store) }
  }

  /// Every sense in the Explanation language (English: up to 3 glosses each, as the panel shows them).
  var meanings: [String] { definition?.senses ?? [] }

  /// The Tatoeba example; no English translation in Japanese mode.
  var example: Explanation.Example? {
    guard var example = entry?.example(for: candidate.word) else { return nil }
    if language == .japanese { example.en = "" }
    return example
  }
}
