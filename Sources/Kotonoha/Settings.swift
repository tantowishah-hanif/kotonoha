import Foundation
import Observation

/// How a deck contributes Known words for i+1 examples.
enum KnownWordMode: String, CaseIterable, Sendable {
  case none
  case started
  case all
}

/// User settings, stored in UserDefaults. `nil` deck choices mean "use the defaults computed from the decks".
@MainActor
@Observable
final class AppSettings {
  private enum Key {
    static let aiEnabled = "aiEnabled"
    static let checkedDecks = "checkedDecks"
    static let knownWordModes = "knownWordModes"
    static let wordFieldOverrides = "wordFieldOverrides"
    static let deck = "KotonohaDeck"
    static let ankiConnectURL = "AnkiConnectURL"
    static let keepHistory = "keepHistory"
    static let explanationLanguage = "explanationLanguage"
    static let appLanguage = "appLanguage"
    static let hideTranslation = "hideTranslation"
    static let createdDecks = "createdDecks"
    static let legacyDeckMoved = "legacyDeckMoved"
  }

  private let defaults: UserDefaults

  var aiEnabled: Bool {
    didSet { defaults.set(aiEnabled, forKey: Key.aiEnabled) }
  }
  var checkedDecks: [String]? {
    didSet { defaults.set(checkedDecks, forKey: Key.checkedDecks) }
  }
  var knownWordModes: [String: KnownWordMode]? {
    didSet { defaults.set(knownWordModes?.mapValues(\.rawValue), forKey: Key.knownWordModes) }
  }
  var wordFieldOverrides: [String: String] {
    didSet { defaults.set(wordFieldOverrides, forKey: Key.wordFieldOverrides) }
  }
  /// Keep a History of looked-up words on this Mac (default on).
  var keepHistory: Bool {
    didSet { defaults.set(keepHistory, forKey: Key.keepHistory) }
  }
  /// Language of the Meaning and AI-written parts. Japanese needs AI (JMdict has no Japanese definitions).
  var explanationLanguage: ExplanationLanguage {
    didSet { defaults.set(explanationLanguage.rawValue, forKey: Key.explanationLanguage) }
  }
  /// Hide the Example's English translation behind a "Show translation" button, to try reading it first.
  var hideTranslation: Bool {
    didSet { defaults.set(hideTranslation, forKey: Key.hideTranslation) }
  }
  /// Language of the app's own interface; `.system` follows macOS.
  var appLanguage: AppLanguage {
    didSet { defaults.set(appLanguage.rawValue, forKey: Key.appLanguage) }
  }

  /// Japanese explanations only when AI is on; otherwise the dictionary's English.
  var effectiveExplanationLanguage: ExplanationLanguage {
    aiEnabled ? explanationLanguage : .english
  }
  /// The deck Kotonoha adds to (Settings → Kotonoha deck; end-to-end tests override it with -KotonohaDeck).
  /// Change it with `AppState.changeDeck`, which also moves Kotonoha's cards in Anki.
  var deck: String {
    didSet { defaults.set(deck, forKey: Key.deck) }
  }
  /// Whether the deck was ever chosen (or overridden); if not, the default is in use.
  var deckIsDefault: Bool { defaults.object(forKey: Key.deck) == nil }
  /// Decks Kotonoha created itself: only these may be deleted, and only once empty, when the deck changes.
  var createdDecks: [String] {
    didSet { defaults.set(createdDecks, forKey: Key.createdDecks) }
  }
  /// The old default deck (Japanese::Kotoba) was moved to the new default once.
  var legacyDeckMoved: Bool {
    didSet { defaults.set(legacyDeckMoved, forKey: Key.legacyDeckMoved) }
  }
  /// AnkiConnect's address (`defaults write <bundle id> AnkiConnectURL http://127.0.0.1:<port>` for a custom port).
  let ankiConnectURL: URL

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    aiEnabled = defaults.bool(forKey: Key.aiEnabled)
    checkedDecks = defaults.stringArray(forKey: Key.checkedDecks)
    knownWordModes = (defaults.dictionary(forKey: Key.knownWordModes) as? [String: String])?
      .compactMapValues(KnownWordMode.init(rawValue:))
    wordFieldOverrides =
      defaults.dictionary(forKey: Key.wordFieldOverrides) as? [String: String] ?? [:]
    keepHistory = defaults.object(forKey: Key.keepHistory) as? Bool ?? true
    hideTranslation = defaults.bool(forKey: Key.hideTranslation)
    explanationLanguage =
      defaults.string(forKey: Key.explanationLanguage).flatMap(ExplanationLanguage.init(rawValue:))
      ?? .english
    appLanguage =
      defaults.string(forKey: Key.appLanguage).flatMap(AppLanguage.init(rawValue:)) ?? .system
    deck = defaults.string(forKey: Key.deck) ?? NoteType.deck
    createdDecks = defaults.stringArray(forKey: Key.createdDecks) ?? []
    legacyDeckMoved = defaults.bool(forKey: Key.legacyDeckMoved)
    ankiConnectURL =
      defaults.string(forKey: Key.ankiConnectURL).flatMap(URL.init(string:))
      ?? AnkiClient.defaultEndpoint
  }

  var anki: AnkiClient { AnkiClient(deck: deck, endpoint: ankiConnectURL) }

  func createdDeck(_ deck: String) -> Bool {
    createdDecks.contains { $0.caseInsensitiveCompare(deck) == .orderedSame }
  }

  /// After Kotonoha's deck moved from `old` to `new`: Checked decks and Known-word choices follow it.
  func deckMoved(from old: String, to new: String, created: Bool, removedOld: Bool) {
    let same = { (name: String) in name.caseInsensitiveCompare(old) == .orderedSame }
    if var checked = checkedDecks {
      checked.removeAll { same($0) || $0.caseInsensitiveCompare(new) == .orderedSame }
      checkedDecks = checked + [new]
    }
    if var modes = knownWordModes, let key = modes.keys.first(where: same), let mode = modes[key] {
      modes[key] = nil
      modes[new] = modes[new] ?? mode
      knownWordModes = modes
    }
    if created, !createdDeck(new) { createdDecks.append(new) }
    if removedOld { createdDecks.removeAll(where: same) }
    deck = new
  }

  // MARK: Resolved deck choices

  /// Decks that hold cards directly (a parent deck's search would include all its subdecks).
  nonisolated static func leafDecks(_ stats: [AnkiClient.DeckStats]) -> [AnkiClient.DeckStats] {
    let names = stats.map(\.name)
    return stats.filter { deck in !names.contains { $0.hasPrefix(deck.name + "::") } }
  }

  /// Default Checked decks: every started leaf deck, plus Kotonoha's own deck.
  func resolvedCheckedDecks(_ stats: [AnkiClient.DeckStats]) -> [String] {
    if let checkedDecks { return checkedDecks }
    let started = Self.leafDecks(stats).filter { $0.started > 0 }.map(\.name)
    return started.contains(deck) ? started : started + [deck]
  }

  /// Default Known-word modes: started leaf decks count their started cards; unstarted JLPT N5/N4 decks count
  /// every card (a learner past N3 knows them without having studied those decks).
  func resolvedKnownWordModes(_ stats: [AnkiClient.DeckStats]) -> [String: KnownWordMode] {
    if let knownWordModes { return knownWordModes }
    var modes: [String: KnownWordMode] = [:]
    for deck in Self.leafDecks(stats) {
      if deck.started > 0 {
        modes[deck.name] = .started
      } else if deck.name.contains("N5") || deck.name.contains("N4") {
        modes[deck.name] = .all
      }
    }
    return modes
  }
}

/// Known words cached on disk so i+1 examples don't re-read thousands of notes from Anki each time.
struct KnownWordsCache: Codable, Equatable, Sendable {
  var words: [String]
  var updated: Date
  /// Identifies the deck choices the list was built from; a change invalidates the cache.
  var source: String

  static var url: URL {
    URL.applicationSupportDirectory.appending(path: "Kotonoha/known-words.json")
  }

  static func source(started: [String], all: [String]) -> String {
    "started:\(started.sorted().joined(separator: "|"))\nall:\(all.sorted().joined(separator: "|"))"
  }

  static func load(from url: URL = url) -> KnownWordsCache? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(KnownWordsCache.self, from: data)
  }

  func save(to url: URL = url) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(self).write(to: url, options: .atomic)
  }

  func isFresh(for source: String, now: Date = .now) -> Bool {
    self.source == source && now.timeIntervalSince(updated) < 24 * 60 * 60
  }
}
