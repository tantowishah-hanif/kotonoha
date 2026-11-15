import Foundation

/// Prompts and validation for the Claude calls.
enum ExplanationPrompt {
  /// i+1 examples: facts come from JMdict, so a small fast model only writes one sentence and a hint.
  static let enrichModel = "claude-haiku-5-5"
  static let enrichEffort = "low"
  /// Words missing from the dictionary: the model supplies the facts too, so use the strongest model.
  static let fullModel = "claude-opus-5-5"
  static let fullEffort = "medium"
  static let maxScenarios = 2

  enum Invalid: Error, Equatable {
    case malformed
    case badExample
  }

  // MARK: i+1 example (dictionary word)

  /// Only the dictionary entry is sent: Word, Reading, part of speech and senses. The reply format and a
  /// filled-in sample go here, after the long cached word list, because Haiku follows them reliably only there.
  /// In Japanese, `needsMeaning` asks for a definition too: only for a word without a local Japanese one.
  static func enrichmentInput(
    word: String, reading: String, entry: DictionaryEntry, language: ExplanationLanguage = .english,
    needsMeaning: Bool = false
  ) -> String {
    let senses = entry.senses.prefix(5).enumerated().map { index, sense in
      "\(index + 1). (\(sense.partsOfSpeech.joined(separator: ","))) \(sense.glosses.joined(separator: "; "))"
    }
    let entryText = (["Word: \(word)", "Reading: \(reading)", "Senses:"] + senses).joined(
      separator: "\n")
    switch language {
    case .english:
      return entryText + """

        Reply with exactly these three lines and nothing else:
        EXAMPLE: one short natural workplace sentence that uses the target word on its own with the given \
        Reading (not inside a longer compound: for 野 read の, not 野球); wrap only the target word (in the form it takes in the \
        sentence) in <b></b>
        TRANSLATION: its English translation
        HINT: 2-5 English words that tell the target word apart from synonyms with the same English gloss

        Format sample (for a different word):
        EXAMPLE: 来週までに<b>稟議</b>を回してください。
        TRANSLATION: Please circulate the approval request by next week.
        HINT: formal written internal approval
        """
    case .japanese:
      // No translation: in Japanese mode everything is Japanese, and the i+1 sentence uses known words.
      let meaningLine =
        needsMeaning
        ? "MEANING: a short dictionary-style definition of the target word in natural Japanese (15-40 characters)\n"
        : ""
      let meaningSample = needsMeaning ? "MEANING: 関係者に書類を回して、決裁や承認を得ること。\n" : ""
      return entryText + """

        Reply with exactly these \(needsMeaning ? "three" : "two") lines, in this order, and nothing else:
        \(meaningLine)EXAMPLE: one short natural workplace sentence that uses the target word on its own with \
        the given Reading (not inside a longer compound: for 野 read の, not 野球); wrap only the target word (in the \
        form it takes in the sentence) in <b></b>
        HINT: 2-10 Japanese characters that tell the target word apart from synonyms with a similar meaning

        Format sample (for a different word):
        \(meaningSample)EXAMPLE: 来週までに<b>稟議</b>を回してください。
        HINT: 社内の書面承認
        """
    }
  }

  /// The Known words go in the system prompt, sorted, so it is identical across calls and gets cached.
  static func iPlusOneSystem(knownWords: Set<String>) -> String {
    let vocabulary =
      knownWords.isEmpty
      ? "(no list available: use only very common, everyday words)"
      : knownWords.sorted().joined(separator: "、")
    return """
      You write example sentences for a learner of business Japanese (an English-speaking software engineer \
      at a Japanese company). The learner already knows these words:
      \(vocabulary)

      When given a target word, write the sentence directly, without deliberating. Besides the target word, use \
      words from that list; particles, auxiliary verbs and basic grammar are fine. Never write romaji: in English \
      text, translate Japanese terms.
      """
  }

  /// Parses the (possibly still streaming) line-based reply. The last line may be incomplete, unless
  /// `complete` (the CLI's final text).
  static func enrichment(fromStreamedText text: String, complete: Bool = false) -> Enrichment {
    var enrichment = Enrichment(example: .init(ja: "", en: ""), hint: "")
    let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
    var exampleLine: Int?
    for (index, line) in lines.enumerated() {
      let colon = line.firstIndex(of: ":") ?? line.endIndex
      let key = line[..<colon].trimmingCharacters(in: .whitespaces).uppercased()
      let value =
        colon < line.endIndex
        ? line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces) : ""
      // Haiku occasionally drops the "EXAMPLE:" label; a bare first line with <b> is the sentence.
      if !["MEANING", "EXAMPLE", "TRANSLATION", "HINT"].contains(key),
        enrichment.example.ja.isEmpty,
        line.contains("<b>")
      {
        enrichment.example.ja = BoldExample.keepOnlyTarget(
          line.trimmingCharacters(in: .whitespaces))
        exampleLine = index
        continue
      }
      switch key {
      case "EXAMPLE":
        enrichment.example.ja = BoldExample.keepOnlyTarget(value)
        exampleLine = index
      case "TRANSLATION": enrichment.example.en = value
      case "HINT": enrichment.hint = value
      case "MEANING": enrichment.meaning = value
      default: continue
      }
    }
    if let exampleLine {
      enrichment.exampleComplete =
        complete || exampleLine < lines.count - 1 || text.hasSuffix("\n")
    }
    return enrichment
  }

  // MARK: Full explanation (word not in the dictionary)

  static func userText(word: String) -> String { "Word: \(word)" }

  /// Decodes the model's JSON (snake_case keys) and enforces what the schema can't express.
  static func explanation(fromModelJSON data: Data) throws(Invalid) -> Explanation {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    guard var explanation = try? decoder.decode(Explanation.self, from: data) else {
      throw .malformed
    }
    guard explanation.isWord else { return explanation }
    guard BoldExample.split(explanation.example.ja) != nil else { throw .badExample }
    // JSON Schema here can't express maxItems, so the cap is enforced in code.
    explanation.scenarios = Array(explanation.scenarios.prefix(maxScenarios))
    return explanation
  }

  static func fullSystem(language: ExplanationLanguage) -> String {
    switch language {
    case .english: fullSystemBase
    case .japanese:
      fullSystemBase + """

        Write meaning_en, hint, usage, scenarios and formality_note in natural Japanese, for a learner who \
        studies Japanese through Japanese (the field names are historical). Leave example.en empty (""): \
        everything is in Japanese.
        """
    }
  }

  static let fullSystemBase = """
    You are a business-Japanese tutor for an English-speaking software engineer working at a Japanese company.
    You receive one Japanese word the user copied that is not in JMdict. Explain it in English.

    - is_word: false if the input is not a real Japanese word (typo, fragment, proper noun such as a company or \
    person name). Then put a short English reason in `reason` and leave the other strings empty. Otherwise true \
    and `reason` is empty.
    - dictionary_form: the dictionary form of the word. Nouns stay as they are.
    - reading: the reading of dictionary_form in hiragana (katakana for katakana words). Never romaji.
    - meaning_en: a short English gloss.
    - hint: 2–5 English words that tell this word apart from other words with the same gloss.
    - usage: how it is used grammatically and the words it typically pairs with, with short Japanese collocations.
    - scenarios: one or two concrete workplace situations where the user would hear or use it.
    - example.ja: one natural workplace sentence using common, everyday vocabulary around the word. Wrap the word, \
    in the form it takes in the sentence, in exactly one <b>…</b>. No other markup. example.en: its translation.
    - formality_level: where the word sits on the politeness scale.
    - formality_note: when it would sound wrong and what to use instead.
    """

  static var fullSchema: [String: Any] {
    [
      "type": "object",
      "properties": [
        "is_word": ["type": "boolean"],
        "reason": ["type": "string"],
        "dictionary_form": ["type": "string"],
        "reading": ["type": "string"],
        "meaning_en": ["type": "string"],
        "hint": ["type": "string"],
        "usage": ["type": "string"],
        "scenarios": ["type": "array", "items": ["type": "string"]],
        "example": [
          "type": "object",
          "properties": ["ja": ["type": "string"], "en": ["type": "string"]],
          "required": ["ja", "en"],
          "additionalProperties": false,
        ],
        "formality_level": ["type": "string", "enum": FormalityLevel.allCases.map(\.rawValue)],
        "formality_note": ["type": "string"],
      ],
      "required": [
        "is_word", "reason", "dictionary_form", "reading", "meaning_en", "hint", "usage",
        "scenarios",
        "example", "formality_level", "formality_note",
      ],
      "additionalProperties": false,
    ]
  }
}
