import Foundation

/// Input boundary: only a single Japanese word may leave the machine.
enum WordsOnlyRule {
  static let maxLength = 30

  enum Violation: Error, Equatable {
    case empty
    case notAWord
    case notJapanese

    var message: String {
      switch self {
      case .empty: "Copy a word first."
      case .notAWord: "Words only — edit down to the word."
      case .notJapanese: "Japanese words only."
      }
    }
  }

  /// Returns the trimmed word, or throws if the copied text must not be sent.
  static func check(_ copiedText: String) throws(Violation) -> String {
    let word = copiedText.trimmingCharacters(in: .whitespacesAndNewlines)
    if word.isEmpty { throw .empty }
    // Checked first so a long English sentence says "Japanese words only", not "words only".
    if !word.unicodeScalars.contains(where: isKanaOrKanji) { throw .notJapanese }
    if word.count > maxLength || word.contains(where: \.isNewline) || word.contains("。")
      || word.contains("、")
    {
      throw .notAWord
    }
    return word
  }

  private static func isKanaOrKanji(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x3005,  // 々
      0x3040...0x309F,  // Hiragana
      0x30A0...0x30FF,  // Katakana
      0x3400...0x4DBF,  // CJK Extension A
      0x4E00...0x9FFF,  // CJK Unified Ideographs
      0xFF66...0xFF9F:  // Half-width Katakana
      true
    default:
      false
    }
  }
}
