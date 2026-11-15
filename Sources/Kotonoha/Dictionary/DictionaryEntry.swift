import Foundation

/// One JMdict entry, as stored by scripts/build-dictionary.py.
struct DictionaryEntry: Decodable, Equatable, Sendable, Identifiable {
  struct Reading: Decodable, Equatable, Sendable {
    let text: String
    /// Kanji forms this reading belongs to; `["*"]` means all.
    let kanji: [String]

    enum CodingKeys: String, CodingKey {
      case text = "t"
      case kanji = "k"
    }
  }

  struct Sense: Decodable, Equatable, Sendable {
    let partsOfSpeech: [String]
    /// JMdict misc tags, e.g. "hum", "hon", "pol", "col".
    let misc: [String]
    let glosses: [String]
    let appliesToKanji: [String]
    let appliesToReadings: [String]
    /// Tatoeba sentence pairs for this sense (at most one is stored).
    let examples: [TatoebaExample]

    enum CodingKeys: String, CodingKey {
      case partsOfSpeech = "p"
      case misc = "m"
      case glosses = "g"
      case appliesToKanji = "ak"
      case appliesToReadings = "ar"
      case examples = "x"
    }

    init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      partsOfSpeech = try container.decode([String].self, forKey: .partsOfSpeech)
      misc = try container.decode([String].self, forKey: .misc)
      glosses = try container.decode([String].self, forKey: .glosses)
      appliesToKanji = try container.decode([String].self, forKey: .appliesToKanji)
      appliesToReadings = try container.decode([String].self, forKey: .appliesToReadings)
      // Dictionaries built before examples were added have no "x" key.
      examples = try container.decodeIfPresent([TatoebaExample].self, forKey: .examples) ?? []
    }
  }

  struct TatoebaExample: Decodable, Equatable, Sendable {
    /// The form of the word as it appears in the sentence (may be inflected).
    let form: String
    let japanese: String
    let english: String

    enum CodingKeys: String, CodingKey {
      case form = "w"
      case japanese = "ja"
      case english = "en"
    }
  }

  var id: Int = 0
  var isCommon = false
  let kanji: [String]
  let readings: [Reading]
  let senses: [Sense]

  enum CodingKeys: String, CodingKey {
    case kanji = "k"
    case readings = "r"
    case senses = "s"
  }

  /// The headword to show for a match: the matched form if it is one of this entry's kanji forms.
  func word(matching form: String) -> String {
    if kanji.contains(form) { return form }
    // Words "usually written in kana" (JMdict `uk`, e.g. ありがとう) keep the kana the user copied.
    if readings.contains(where: { $0.text == form }), senses.first?.misc.contains("uk") == true {
      return form
    }
    return kanji.first ?? readings.first?.text ?? form
  }

  /// The first reading that belongs to `word`.
  func reading(for word: String) -> String {
    let applicable = readings.first { $0.kanji.contains("*") || $0.kanji.contains(word) }
    return (applicable ?? readings.first)?.text ?? word
  }

  /// Short English Meaning for the card: up to `maxSenses` senses, up to 3 glosses each.
  func meaning(maxSenses: Int = 2) -> String {
    senses.prefix(maxSenses).map { $0.glosses.prefix(3).joined(separator: ", ") }
      .joined(separator: "; ")
  }

  /// The first Tatoeba sentence for this entry, with the word bolded where it appears.
  func example(for word: String) -> Explanation.Example? {
    guard let tatoeba = senses.lazy.flatMap(\.examples).first else { return nil }
    return Explanation.Example(
      ja: BoldExample.mark(in: tatoeba.japanese, candidates: [tatoeba.form, word]),
      en: tatoeba.english)
  }

  var partsOfSpeech: [String] { senses.first?.partsOfSpeech ?? [] }

  var isSuruVerb: Bool { partsOfSpeech.contains("vs") }

  var isVerbOrAdjective: Bool {
    senses.contains { sense in
      sense.partsOfSpeech.contains { $0.hasPrefix("v") || $0 == "adj-i" }
    }
  }

  /// Formality level from JMdict's misc tags (first sense that has one).
  var formalityLevel: FormalityLevel {
    for sense in senses {
      if sense.misc.contains("hon") { return .respectful }
      if sense.misc.contains("hum") { return .humble }
      if sense.misc.contains("pol") { return .polite }
      if sense.misc.contains(where: { ["col", "sl", "vulg", "derog"].contains($0) }) {
        return .casual
      }
    }
    return .neutral
  }
}
