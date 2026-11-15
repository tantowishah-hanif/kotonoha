import Foundation

/// Builds a deck path from the chosen group (parent deck, or top level) and the typed name.
enum DeckName {
  enum Problem: Error, Equatable {
    case empty
    case separator
    case quote

    var message: String {
      switch self {
      case .empty: "Enter a deck name."
      case .separator: "Pick the group above instead of typing “::”."
      case .quote: "Deck names can't contain quotation marks."
      }
    }
  }

  static func make(group: String?, name: String) throws(Problem) -> String {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { throw .empty }
    guard !name.contains("::") else { throw .separator }
    guard !name.contains("\"") else { throw .quote }
    guard let group, !group.isEmpty else { return name }
    return "\(group)::\(name)"
  }

  /// The group and name of an existing path: "Japanese::Kotonoha" → ("Japanese", "Kotonoha").
  static func split(_ path: String) -> (group: String?, name: String) {
    guard let range = path.range(of: "::", options: .backwards) else { return (nil, path) }
    return (String(path[..<range.lowerBound]), String(path[range.upperBound...]))
  }
}
