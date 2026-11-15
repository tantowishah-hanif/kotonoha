import Foundation
import NaturalLanguage

enum FormalityLevel: String, Codable, CaseIterable, Sendable {
  case casual = "Casual"
  case neutral = "Neutral"
  case polite = "Polite"
  case humble = "Humble"
  case respectful = "Respectful"
}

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

/// Splits an example sentence around its single `<b>…</b>` span.
enum BoldExample {
  /// Wraps the first candidate found in `sentence` in `<b>…</b>`. If none appears verbatim (an inflected
  /// form), bolds the longest prefix of a candidate (≥ 1 kanji or ≥ 2 characters) that does; otherwise no bold.
  static func mark(in sentence: String, candidates: [String]) -> String {
    let candidates = candidates.filter { !$0.isEmpty }
    if let form = candidates.first(where: { sentence.contains($0) }) {
      return wrap(form, in: sentence)
    }
    for candidate in candidates {
      let characters = Array(candidate)
      for length in stride(from: characters.count - 1, through: 1, by: -1) {
        let prefix = String(characters[..<length])
        guard length > 1 || characters[0].isKanji, sentence.contains(prefix) else { continue }
        return wrap(prefix, in: sentence)
      }
    }
    return sentence
  }

  /// Makes sure the bold marks the target: if the model bolded another word, re-mark the target where it
  /// appears (or its stem, for inflected forms); if the target can't be found, the sentence is unusable.
  /// The bold must also stand as its own word: 野 (の) bolded inside 野球 (やきゅう) is a different word.
  static func retarget(_ sentence: String, word: String, reading: String) -> String? {
    if let parts = split(sentence), isTarget(parts.bold, word: word, reading: reading),
      isWholeWord(sentence)
    {
      return sentence
    }
    let plain = sentence.replacingOccurrences(of: "<b>", with: "").replacingOccurrences(
      of: "</b>", with: "")
    let marked = mark(in: plain, candidates: reading.count > 1 ? [word, reading] : [word])
    return marked == plain || !isWholeWord(marked) ? nil : marked
  }

  /// Whether the bolded span isn't part of a longer word: no word token that overlaps it reaches beyond it
  /// into kanji (野|球 → 野球) or, for a katakana target, into more katakana (ソフト|ウェア). Inflections
  /// (伺|いました) and separate words next to it (会議|資料) are fine. Sentences without a bold pass.
  static func isWholeWord(_ sentence: String) -> Bool {
    guard let parts = split(sentence) else { return true }
    let plain = parts.before + parts.bold + parts.after
    let start = plain.index(plain.startIndex, offsetBy: parts.before.count)
    let end = plain.index(start, offsetBy: parts.bold.count)
    let katakanaTarget = parts.bold.allSatisfy(\.isKatakana)
    let tokenizer = NLTokenizer(unit: .word)
    tokenizer.string = plain
    tokenizer.setLanguage(.japanese)
    for token in tokenizer.tokens(for: plain.startIndex..<plain.endIndex)
    where token.lowerBound < end && token.upperBound > start {
      let overflow =
        plain[token.lowerBound..<max(start, token.lowerBound)]
        + plain[min(end, token.upperBound)..<token.upperBound]
      if overflow.contains(where: { $0.isKanji || (katakanaTarget && $0.isKatakana) }) {
        return false
      }
    }
    return true
  }

  /// The bolded text is the target, an inflected form of it, or its reading.
  /// A one-kana reading (野 → の) only counts for a word written in kana: otherwise it's usually a particle.
  static func isTarget(_ bold: String, word: String, reading: String) -> Bool {
    if bold.contains(word) { return true }
    let readingCounts = reading.count > 1 || word == reading
    if !reading.isEmpty, readingCounts, bold.contains(reading) { return true }
    // Inflected verbs/adjectives keep their stem: 伺う → 伺って, 書く → 書いた.
    let stem = String(word.dropLast())
    return !stem.isEmpty && word.count > 1 && bold.hasPrefix(stem)
  }

  /// If the model bolded more than one span, keep the first and unwrap the rest.
  static func keepOnlyTarget(_ sentence: String) -> String {
    guard sentence.components(separatedBy: "<b>").count > 2 else { return sentence }
    var result = ""
    var rest = Substring(sentence)
    var kept = false
    while let open = rest.range(of: "<b>"),
      let close = rest.range(of: "</b>", range: open.upperBound..<rest.endIndex)
    {
      result += rest[..<open.lowerBound]
      let inner = rest[open.upperBound..<close.lowerBound]
      result += kept ? String(inner) : "<b>\(inner)</b>"
      kept = true
      rest = rest[close.upperBound...]
    }
    return result + rest
  }

  /// Bolds the first occurrence of `text` that stands as its own word, else the first occurrence.
  private static func wrap(_ text: String, in sentence: String) -> String {
    var marked: [String] = []
    var from = sentence.startIndex
    while let range = sentence.range(of: text, range: from..<sentence.endIndex) {
      let candidate = sentence.replacingCharacters(in: range, with: "<b>\(text)</b>")
      if isWholeWord(candidate) { return candidate }
      marked.append(candidate)
      from = range.upperBound
    }
    return marked.first ?? sentence
  }

  static func split(_ sentence: String) -> (before: String, bold: String, after: String)? {
    let open = sentence.components(separatedBy: "<b>")
    guard open.count == 2 else { return nil }
    let close = open[1].components(separatedBy: "</b>")
    guard close.count == 2, !close[0].isEmpty, !open[0].contains("</b>") else { return nil }
    return (open[0], close[0], close[1])
  }
}
