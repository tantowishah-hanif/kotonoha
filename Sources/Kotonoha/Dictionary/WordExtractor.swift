import Foundation
import NaturalLanguage

/// Splits a Japanese sentence into dictionary words, entirely on this Mac. The sentence itself is never sent
/// to Claude and never saved (see "Extracting words" in docs/mvp-plan.md).
struct WordExtractor: Sendable {
  struct Candidate: Equatable, Sendable, Identifiable {
    /// As written in the sentence (may be inflected).
    let surface: String
    /// The dictionary headword.
    let word: String
    let reading: String
    let meaning: String
    var id: String { "\(word)|\(reading)" }
  }

  /// Sentences longer than this aren't extracted (a page of text isn't what the panel is for).
  static let maxSentenceLength = 300
  /// How many tokens one dictionary word may span (検討|さ|せ|て… is matched piece by piece).
  private static let maxSpan = 5

  /// Grammar words that are in JMdict but aren't worth a card.
  private static let skippedPartsOfSpeech: Set<String> = [
    "prt", "aux", "aux-v", "aux-adj", "conj", "cop", "pn", "num", "ctr", "suf", "pref",
  ]
  private static let stopWords: Set<String> = [
    "する", "いる", "ある", "なる", "できる", "いただく", "くださる", "ください", "させる", "られる", "れる",
    "こと", "もの", "よう", "ため", "ところ", "とき", "これ", "それ", "あれ", "どれ", "ここ", "そこ", "です",
    "ます", "おる", "いく", "くる", "みる", "おく", "しまう", "ない", "よい", "いい", "させていただく",
    "いただける", "までに", "について", "として", "における",
  ]

  let store: DictionaryStore

  func extract(_ sentence: String) -> [Candidate] {
    let tokens = Self.tokens(in: sentence)
    let lookup = WordLookup(store: store)
    var candidates: [Candidate] = []
    var seen = Set<String>()
    var index = 0
    while index < tokens.count {
      var matched = false
      for end in stride(from: min(index + Self.maxSpan, tokens.count) - 1, through: index, by: -1) {
        let range = tokens[index].lowerBound..<tokens[end].upperBound
        let surface = String(sentence[range])
        // A match cutting through a katakana run (ログ inside ログラス) is a fragment of an unknown word.
        guard !Self.splitsKatakanaRun(range, in: sentence),
          let (form, entries) = lookup.match(surface)
        else { continue }
        matched = true
        index = end + 1
        guard let entry = entries.first, Self.isWorthACard(form: form, entry: entry) else { break }
        let word = entry.word(matching: form)
        let candidate = Candidate(
          surface: surface, word: word, reading: entry.reading(for: word),
          meaning: entry.meaning(maxSenses: 1))
        if seen.insert(candidate.id).inserted { candidates.append(candidate) }
        break
      }
      if !matched { index += 1 }
    }
    return candidates
  }

  private static func isWorthACard(form: String, entry: DictionaryEntry) -> Bool {
    if stopWords.contains(form) { return false }
    let pos = Set(entry.senses.first?.partsOfSpeech ?? [])
    if !pos.isEmpty, pos.isSubset(of: skippedPartsOfSpeech) { return false }
    // Hiragana-only words that are short or set expressions are almost always grammar (の, ので, について…).
    if form.allSatisfy(\.isHiragana), form.count <= 2 || pos.contains("exp") { return false }
    // A lone kanji (前, 中, 的) is usually part of a phrase, and its reading can't be told from context.
    if form.count == 1, form.first?.isKanji == true { return false }
    return form.contains { $0.isKanji || $0.isHiragana || ("ァ"..."ヺ").contains($0) }
  }

  private static func splitsKatakanaRun(_ range: Range<String.Index>, in text: String) -> Bool {
    func isKatakana(_ c: Character?) -> Bool {
      c.map { ("ァ"..."ヺ").contains($0) || $0 == "ー" } ?? false
    }
    let before =
      range.lowerBound > text.startIndex ? text[text.index(before: range.lowerBound)] : nil
    let after = range.upperBound < text.endIndex ? text[range.upperBound] : nil
    return (isKatakana(before) && isKatakana(text[range.lowerBound]))
      || (isKatakana(after) && isKatakana(text[text.index(before: range.upperBound)]))
  }

  private static func tokens(in sentence: String) -> [Range<String.Index>] {
    let tokenizer = NLTokenizer(unit: .word)
    tokenizer.setLanguage(.japanese)
    tokenizer.string = sentence
    return tokenizer.tokens(for: sentence.startIndex..<sentence.endIndex)
  }
}

extension WordLookup {
  /// Exact or de-inflected match only (no prefix guessing, no names): the extractor controls the span.
  func match(_ text: String) -> (form: String, entries: [DictionaryEntry])? {
    let exact = store.entries(forForm: text)
    if !exact.isEmpty { return (text, exact) }
    for candidate in Deinflector.candidates(for: text) {
      let entries = store.entries(forForm: candidate).filter(\.isVerbOrAdjective)
      if !entries.isEmpty { return (candidate, entries) }
    }
    return nil
  }
}

extension WordsOnlyRule {
  /// A Japanese sentence short enough to extract words from, or nil.
  static func extractableSentence(_ text: String) -> String? {
    let sentence = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard sentence.count <= WordExtractor.maxSentenceLength,
      sentence.contains(where: { $0.isKanji || $0.isHiragana || ("ァ"..."ヺ").contains($0) })
    else { return nil }
    return sentence
  }
}
