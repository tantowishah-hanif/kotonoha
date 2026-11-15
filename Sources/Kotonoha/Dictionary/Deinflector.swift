import Foundation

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
