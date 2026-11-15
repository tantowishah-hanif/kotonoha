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

/// Small rule-based de-inflector for common verb and い-adjective forms (no external data).
enum Deinflector {
  private enum Base {
    case replace([String])  // suffix → each of these endings
    case masuStem  // 書き → 書く, 食べ → 食べる
    case aStem  // 書か → 書く, 食べ → 食べる
  }

  // Longest suffixes first so 〜ませんでした wins over 〜た.
  private static let rules: [(suffix: String, base: Base)] = [
    ("させていただきます", .replace(["る"])), ("ませんでした", .masuStem), ("くなかった", .replace(["い"])),
    ("ましょう", .masuStem), ("ました", .masuStem), ("ません", .masuStem), ("たかった", .masuStem),
    ("なかった", .aStem), ("くない", .replace(["い"])), ("かった", .replace(["い"])),
    ("させる", .replace(["る"])), ("られる", .replace(["る"])), ("ます", .masuStem), ("たい", .masuStem),
    ("ない", .aStem), ("れる", .aStem), ("せる", .aStem), ("くて", .replace(["い"])),
    ("って", .replace(["う", "つ", "る"])), ("った", .replace(["う", "つ", "る"])),
    ("んで", .replace(["ぬ", "ぶ", "む"])), ("んだ", .replace(["ぬ", "ぶ", "む"])),
    ("いて", .replace(["く"])), ("いた", .replace(["く"])), ("いで", .replace(["ぐ"])),
    ("いだ", .replace(["ぐ"])),
    ("して", .replace(["す"])), ("した", .replace(["す"])), ("いる", .replace(["て"])),
    ("て", .replace(["る"])), ("た", .replace(["る"])),
  ]

  private static let iToU: [Character: Character] = [
    "き": "く", "ぎ": "ぐ", "し": "す", "ち": "つ", "に": "ぬ", "び": "ぶ", "み": "む", "り": "る", "い": "う",
  ]
  private static let aToU: [Character: Character] = [
    "か": "く", "が": "ぐ", "さ": "す", "た": "つ", "な": "ぬ", "ば": "ぶ", "ま": "む", "ら": "る", "わ": "う",
  ]

  /// Possible dictionary forms, most likely first. Up to 3 rules deep (書かれました → 書かれる → 書く).
  static func candidates(for text: String, depth: Int = 3) -> [String] {
    guard depth > 0 else { return [] }
    var result: [String] = []
    for rule in rules where text.hasSuffix(rule.suffix) && text.count > rule.suffix.count {
      let stem = String(text.dropLast(rule.suffix.count))
      for base in bases(stem: stem, rule.base) where !result.contains(base) {
        result.append(base)
        result += candidates(for: base, depth: depth - 1).filter { !result.contains($0) }
      }
    }
    return result
  }

  private static func bases(stem: String, _ base: Base) -> [String] {
    switch base {
    case .replace(let endings):
      return endings.map { stem + $0 }
    case .masuStem:
      return [stem + "る"] + swapLast(of: stem, using: iToU)
    case .aStem:
      return [stem + "る"] + swapLast(of: stem, using: aToU)
    }
  }

  private static func swapLast(of stem: String, using table: [Character: Character]) -> [String] {
    guard let last = stem.last, let replacement = table[last] else { return [] }
    return [String(stem.dropLast()) + String(replacement)]
  }
}

extension Character {
  var isHiragana: Bool { unicodeScalars.allSatisfy { (0x3041...0x309F).contains($0.value) } }
  var isKatakana: Bool { unicodeScalars.allSatisfy { (0x30A0...0x30FF).contains($0.value) } }
  var isKanji: Bool {
    unicodeScalars.allSatisfy {
      (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value)
        || $0.value == 0x3005
    }
  }
}
