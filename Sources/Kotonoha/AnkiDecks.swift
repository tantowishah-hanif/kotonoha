import Foundation

/// Kotonoha's own deck: choosing it, and moving Kotonoha's cards when it changes. Only cards of Kotonoha's
/// note type are ever moved; other cards, other decks and their settings are never touched (ADR 0007).
extension AnkiClient {
  struct DeckInfo: Equatable, Sendable {
    /// Anki's spelling if the deck exists (deck names are case-insensitive), else the requested name.
    let name: String
    let exists: Bool
    /// Cards of Kotonoha's note type in the deck and its subdecks.
    let ownCards: Int
    /// Every other card in the deck and its subdecks.
    let otherCards: Int
    let hasSubdecks: Bool
  }

  struct MoveResult: Equatable, Sendable {
    let deck: String
    let moved: Int
    let createdDeck: Bool
    let removedOldDeck: Bool
  }

  func deckNames() async throws -> [String] {
    try await invoke("deckNames", as: [String].self)
  }

  func deckInfo(_ name: String) async throws -> DeckInfo {
    let names = try await deckNames()
    guard let canonical = Self.existing(name, in: names) else {
      return DeckInfo(name: name, exists: false, ownCards: 0, otherCards: 0, hasSubdecks: false)
    }
    let deck = Self.deckQuery(canonical)
    async let all = findCards(deck)
    async let own = findCards("\(deck) \(Self.ownNoteQuery)")
    let (allCards, ownCards) = try await (all, own)
    return DeckInfo(
      name: canonical, exists: true, ownCards: ownCards.count,
      otherCards: allCards.count - ownCards.count,
      hasSubdecks: Self.hasSubdecks(canonical, in: names))
  }

  /// Creates `deck` if it's missing; returns its name as Anki spells it and whether it was created.
  func ensureDeck(_ deck: String) async throws -> (name: String, created: Bool) {
    if let existing = Self.existing(deck, in: try await deckNames()) { return (existing, false) }
    _ = try await invoke("createDeck", ["deck": deck], as: Int.self)
    return (deck, true)
  }

  /// Moves the cards of Kotonoha's note type held directly in `old` (not in its subdecks) into `new`, creating
  /// `new` if needed. `old` is deleted only if `mayDeleteOld` (Kotonoha created it), it is now completely
  /// empty, has no subdecks, and isn't Anki's Default deck; it's re-checked right before deleting.
  func moveOwnCards(from old: String, to new: String, mayDeleteOld: Bool) async throws -> MoveResult
  {
    let target = try await ensureDeck(new)
    guard let source = Self.existing(old, in: try await deckNames()),
      source.caseInsensitiveCompare(target.name) != .orderedSame
    else {
      return MoveResult(
        deck: target.name, moved: 0, createdDeck: target.created, removedOldDeck: false)
    }
    let cards = try await findCards(
      "\(Self.deckQuery(source)) -\(Self.subdeckQuery(source)) \(Self.ownNoteQuery)")
    if !cards.isEmpty {
      try await invokeIgnoringResult("changeDeck", ["cards": cards, "deck": target.name])
    }
    var removed = false
    if mayDeleteOld, source.caseInsensitiveCompare("Default") != .orderedSame {
      let names = try await deckNames()
      let left = try await findCards(Self.deckQuery(source))
      if left.isEmpty, !Self.hasSubdecks(source, in: names) {
        // cardsToo is required by AnkiConnect; the deck was just verified to have no cards.
        try? await invokeIgnoringResult("deleteDecks", ["decks": [source], "cardsToo": true])
        removed = Self.existing(source, in: (try? await deckNames()) ?? [source]) == nil
      }
    }
    return MoveResult(
      deck: target.name, moved: cards.count, createdDeck: target.created, removedOldDeck: removed)
  }

  private func findCards(_ query: String) async throws -> [Int] {
    try await invoke("findCards", ["query": query], as: [Int].self)
  }

  static var ownNoteQuery: String { "\"note:\(escapeSearch(NoteType.name))\"" }
  static func deckQuery(_ deck: String) -> String { "\"deck:\(escapeDeck(deck))\"" }
  static func subdeckQuery(_ deck: String) -> String { "\"deck:\(escapeDeck(deck))::*\"" }

  static func existing(_ deck: String, in names: [String]) -> String? {
    names.first { $0.caseInsensitiveCompare(deck) == .orderedSame }
  }

  static func hasSubdecks(_ deck: String, in names: [String]) -> Bool {
    let prefix = deck.lowercased() + "::"
    return names.contains { $0.lowercased().hasPrefix(prefix) }
  }
}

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
