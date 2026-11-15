import Foundation

/// Finds the dictionary entry behind copied text: exact match, then de-inflection, then a dictionary prefix
/// followed only by hiragana (検討させていただきます → 検討).
struct WordLookup: Sendable {
  enum Result: Equatable, Sendable {
    /// `matched` is the dictionary form that was found (the Word).
    case found(matched: String, entries: [DictionaryEntry])
    /// A JMnedict name (surname, company, place…): not explained.
    case name(type: String)
    case notFound
  }

  let store: DictionaryStore

  func lookUp(_ word: String) -> Result {
    let exact = store.entries(forForm: word)
    if !exact.isEmpty { return .found(matched: word, entries: exact) }
    if let type = store.nameType(of: word) { return .name(type: type) }

    for candidate in Deinflector.candidates(for: word) {
      let entries = store.entries(forForm: candidate).filter(\.isVerbOrAdjective)
      if !entries.isEmpty { return .found(matched: candidate, entries: entries) }
    }

    let characters = Array(word)
    for length in stride(from: characters.count - 1, through: 1, by: -1) {
      let prefix = String(characters[..<length])
      let rest = characters[length...]
      guard rest.allSatisfy(\.isHiragana), length > 1 || prefix.first?.isKanji == true else {
        continue
      }
      let entries = store.entries(forForm: prefix)
      if !entries.isEmpty { return .found(matched: prefix, entries: entries) }
    }
    return .notFound
  }
}
