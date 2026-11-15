import Foundation

/// Turns a raw Anki field value into a plain word or reading.
enum KnownWordCleaner {
  /// `<b>稟議</b>`, `稟議[りんぎ]`, `稟議、禀議` → `稟議`.
  static func word(from value: String) -> String {
    let text = stripMarkup(value).replacingOccurrences(
      of: #"\[[^\]]*\]"#, with: "", options: .regularExpression)
    let first = text.split(whereSeparator: { "、,;/・ \n\t".contains($0) }).first.map(String.init)
    return first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
  }

  /// `稟議[りんぎ]` → `りんぎ`; `りんぎ` → `りんぎ`; `せんい<br>Move to` → `せんい`.
  static func reading(from value: String) -> String {
    let text = stripMarkup(value.replacingOccurrences(of: "<br>", with: "\n"))
    if let bracket = text.range(of: #"\[([^\]]*)\]"#, options: .regularExpression) {
      return String(text[bracket].dropFirst().dropLast())
    }
    let firstLine = text.split(separator: "\n").first.map(String.init) ?? ""
    return String(firstLine.prefix { $0.isHiragana || $0 == "ー" || ("ァ"..."ヺ").contains($0) })
  }

  private static func stripMarkup(_ value: String) -> String {
    value.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
      .replacingOccurrences(of: "&nbsp;", with: " ")
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
