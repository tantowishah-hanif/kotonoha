import Foundation

/// Which field holds the word (and optionally the reading) in each note type.
struct WordFields: Equatable, Sendable {
  var wordField: [String: String] = [:]
  var readingField: [String: String] = [:]

  /// Auto-detects fields for every note type, then applies the user's overrides.
  static func detect(noteTypes: [String: [String]], overrides: [String: String]) -> WordFields {
    var result = WordFields()
    for (model, fields) in noteTypes {
      if let field = overrides[model] ?? detectWord(in: fields) { result.wordField[model] = field }
      if let field = detectReading(in: fields) { result.readingField[model] = field }
    }
    return result
  }

  static func detectWord(in fields: [String]) -> String? {
    let preferred = [
      "Word", "VocabKanji", "Expression", "Vocab", "Vocabulary", "Japanese", "Kanji", "Front",
    ]
    if let exact = preferred.first(where: fields.contains) { return exact }
    return fields.first { name in
      let lower = name.lowercased()
      return ["word", "vocab", "expression"].contains { lower.contains($0) }
    } ?? fields.first
  }

  static func detectReading(in fields: [String]) -> String? {
    let preferred = ["Reading", "VocabFurigana", "VocabKana", "Kana", "Furigana", "Hiragana"]
    if let exact = preferred.first(where: fields.contains) { return exact }
    return fields.first { name in
      let lower = name.lowercased()
      return ["reading", "kana", "furigana"].contains { lower.contains($0) }
    }
  }
}
