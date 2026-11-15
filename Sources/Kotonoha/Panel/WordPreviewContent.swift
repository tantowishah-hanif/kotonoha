/// What the Word preview shows for one word of an extracted sentence: its dictionary entry (the one the
/// list shows) and the other readings to pick from in a panel. Built from the local dictionary only.
struct WordPreviewContent: Equatable {
  let candidate: WordExtractor.Candidate
  /// Nil for a word that isn't in the dictionary (デモテナント).
  let entry: DictionaryEntry?
  let otherReadings: [String]

  init(candidate: WordExtractor.Candidate, store: DictionaryStore) {
    self.candidate = candidate
    let entries = candidate.inDictionary ? store.entries(forForm: candidate.word) : []
    let shown =
      entries.first { $0.reading(for: candidate.word) == candidate.reading } ?? entries.first
    entry = shown
    var seen: Set<String> = [candidate.reading]
    otherReadings = entries.map { $0.reading(for: candidate.word) }.filter {
      seen.insert($0).inserted
    }
  }

  /// Every sense, up to 3 glosses each, as the panel shows them.
  var meanings: [String] {
    entry?.senses.map { $0.glosses.prefix(3).joined(separator: ", ") }.filter { !$0.isEmpty } ?? []
  }

  var example: Explanation.Example? { entry?.example(for: candidate.word) }
}
