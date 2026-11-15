import Foundation

/// Which cards a note generates. At least one must be on.
struct CardDirections: Equatable, Sendable {
  var jpToEn: Bool
  var enToJp: Bool
}

/// Turns an Explanation into Anki field values. Claude's text is escaped; only the Example keeps its `<b>`.
enum AnkiNote {
  /// In Japanese, the politeness badge is stored in Japanese too (the card prints the field as is).
  static func fields(
    for explanation: Explanation, directions: CardDirections,
    language: ExplanationLanguage = .english
  ) -> [String: String] {
    [
      "Word": escape(explanation.dictionaryForm),
      "Reading": escape(explanation.reading),
      "Meaning": escape(explanation.meaningEn),
      "Hint": escape(explanation.hint),
      "Usage": escape(explanation.usage),
      "Scenarios": scenariosHTML(explanation.scenarios),
      "FormalityLevel": explanation.formalityLevel.cardLabel(language),
      "FormalityNote": escape(explanation.formalityNote),
      "Example": exampleHTML(explanation.example.ja),
      "ExampleEN": escape(explanation.example.en),
      "JPEN": directions.jpToEn ? "y" : "",
      "ENJP": directions.enToJp ? "y" : "",
    ]
  }

  static func escape(_ text: String) -> String {
    text.replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
      .replacingOccurrences(of: "\"", with: "&quot;")
  }

  private static func scenariosHTML(_ scenarios: [String]) -> String {
    guard !scenarios.isEmpty else { return "" }
    return "<ul>" + scenarios.map { "<li>\(escape($0))</li>" }.joined() + "</ul>"
  }

  /// Field HTML → plain text for editing (`&amp;` → `&`); optionally keeps the Example's `<b>…</b>`.
  static func plainText(_ html: String, keepBold: Bool = false) -> String {
    var text = html.replacingOccurrences(of: "<br>", with: "\n")
    if keepBold {
      text = text.replacingOccurrences(of: "<b>", with: "\u{1}").replacingOccurrences(
        of: "</b>", with: "\u{2}")
    }
    text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
      .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
      .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&nbsp;", with: " ")
      .replacingOccurrences(of: "&amp;", with: "&")
    if keepBold {
      text = text.replacingOccurrences(of: "\u{1}", with: "<b>").replacingOccurrences(
        of: "\u{2}", with: "</b>")
    }
    return text
  }

  static func exampleHTML(_ sentence: String) -> String {
    guard let parts = BoldExample.split(sentence) else { return escape(sentence) }
    return escape(parts.before) + "<b>" + escape(parts.bold) + "</b>" + escape(parts.after)
  }
}
