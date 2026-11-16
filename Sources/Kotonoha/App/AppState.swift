import Foundation
import Observation

/// State shared by every panel, Settings and the Library: the dictionary, setup checks, Anki decks and note
/// types, the Known-word list and the located Claude Code.
@MainActor
@Observable
final class AppState {
  /// Problems that stop something from working, each with how to fix it. `nil` when fine.
  struct Setup: Equatable {
    var dictionary: String?
    var claude: String?
    var anki: String?
  }

  var setup = Setup()
  var deckStats: [AnkiClient.DeckStats] = []
  var noteTypeFields: [String: [String]] = [:]
  var knownWordCount: Int?

  let settings: AppSettings
  let store: DictionaryStore?
  let history: HistoryStore
  /// On-device sentence translation (replaceable for tests and E2E snapshots).
  var translator: any SentenceTranslator
  /// The located Claude Code (set by checkSetup; tests point it at a stand-in executable).
  var claude: ClaudeCodeClient?
  let prewarmer = ClaudePrewarmer()
  private(set) var knownWords: Set<String> = []
  /// Tests point this at a fake AnkiConnect; the deck always follows the settings.
  var ankiOverride: AnkiClient?
  var anki: AnkiClient {
    var client = ankiOverride ?? settings.anki
    client.deck = settings.deck
    return client
  }

  /// `historyURL: nil` keeps History in memory (tests).
  init(
    settings: AppSettings, store: DictionaryStore? = nil,
    historyURL: URL? = HistoryStore.defaultURL,
    translator: any SentenceTranslator = Translators.system
  ) {
    self.settings = settings
    self.translator = translator
    history = HistoryStore(url: historyURL)
    if let store {
      self.store = store
    } else {
      do {
        self.store = try DictionaryStore()
      } catch {
        self.store = nil
        setup.dictionary = tr((error as? DictionaryStore.Failure)?.message ?? "\(error)")
      }
    }
    setup.anki = tr("Checking Anki…")
  }

  var wordFields: WordFields {
    WordFields.detect(noteTypes: noteTypeFields, overrides: settings.wordFieldOverrides)
  }

  // MARK: Setup

  /// Run at launch and whenever Settings change.
  func checkSetup() async {
    if !settings.aiEnabled { prewarmer.stop() }  // at once, not after the Anki checks below
    checkDefinitions()
    await refreshAnki()
    await moveLegacyDeck()
    guard settings.aiEnabled else {
      setup.claude = nil
      return
    }
    await checkClaude()
    await refreshKnownWords(force: false)
  }

  /// A dictionary built before Japanese definitions existed: Japanese mode would show English meanings.
  func checkDefinitions() {
    guard let store else { return }
    let missing = settings.explanationLanguage.definitionCode.map {
      !store.hasDefinitions(language: $0)
    }
    setup.dictionary =
      missing == true
      ? tr("Japanese definitions aren't installed. Run scripts/install.sh --update-dictionary.")
      : nil
  }

  private func checkClaude() async {
    if claude == nil { setup.claude = tr("Checking AI…") }
    let client = await ClaudeCodeClient.locate().map(ClaudeCodeClient.init(executable:))
    let found = (client, await client?.isLoggedIn() ?? false)
    claude = found.0
    setup.claude =
      switch found {
      case (nil, _):
        tr("Claude Code not found. Install it and run `claude` once to log in, or turn AI off.")
      case (_, false): tr("Claude Code isn't logged in. Run `claude` in Terminal and log in.")
      default: nil
      }
  }

  /// Makes `new` Kotonoha's deck: moves Kotonoha's own cards there and deletes the old deck only if
  /// Kotonoha created it and it's now empty (see `AnkiClient.moveOwnCards`).
  func changeDeck(to new: String) async throws -> AnkiClient.MoveResult {
    let old = settings.deck
    let result = try await anki.moveOwnCards(
      from: old, to: new, mayDeleteOld: settings.createdDeck(old))
    settings.deckMoved(
      from: old, to: result.deck, created: result.createdDeck, removedOld: result.removedOldDeck)
    await refreshAnki()
    return result
  }

  /// Once, for users still on the default deck: Kotonoha's cards in the pre-rename default deck
  /// (Japanese::Kotoba) move to the new default (Japanese::Kotonoha). Other cards there stay put.
  func moveLegacyDeck() async {
    guard settings.deckIsDefault, setup.anki == nil else { return }
    do {
      if !settings.legacyDeckMoved {
        if AnkiClient.existing(NoteType.legacyDeck, in: try await anki.deckNames()) != nil {
          _ = try await anki.moveOwnCards(
            from: NoteType.legacyDeck, to: settings.deck, mayDeleteOld: true)
          await refreshAnki()
        }
        settings.legacyDeckMoved = true
      }
      // Checked decks and Known-word choices saved before the move still name the old deck: once it's gone,
      // they follow Kotonoha's cards (otherwise its own cards stop counting as Known words).
      if AnkiClient.existing(NoteType.legacyDeck, in: try await anki.deckNames()) == nil {
        settings.choicesFollow(from: NoteType.legacyDeck, to: settings.deck)
      }
    } catch {
      return  // Anki went away: try again next launch
    }
  }

  func refreshAnki() async {
    do {
      _ = try await anki.version()
      let created = try await anki.ensureDeckAndNoteType()
      // The default deck counts as Kotonoha's even if it already existed (it's Kotonoha's name); it's still
      // only ever removed when empty.
      let isDefault = settings.deckIsDefault && settings.deck == NoteType.deck
      if created || isDefault, !settings.createdDeck(settings.deck) {
        settings.createdDecks.append(settings.deck)
      }
      async let stats = anki.deckStats()
      async let fields = anki.noteTypeFields()
      (deckStats, noteTypeFields) = try await (stats, fields)
      setup.anki = nil
    } catch is CancellationError {
      return
    } catch {
      setup.anki = tr("Anki isn't running, or AnkiConnect isn't installed (add-on 2055492159).")
    }
  }

  /// Re-reads the decks' card counts (after an Add, so Settings shows the new card).
  func refreshDeckStats() async {
    guard setup.anki == nil, let stats = try? await anki.deckStats() else { return }
    deckStats = stats
  }

  /// Loads the Known words from the disk cache, or rebuilds them from Anki when stale or `force`d.
  func refreshKnownWords(force: Bool) async {
    let modes = settings.resolvedKnownWordModes(deckStats)
    let started = modes.filter { $0.value == .started }.map(\.key)
    let all = modes.filter { $0.value == .all }.map(\.key)
    let source = KnownWordsCache.source(started: started, all: all)
    if !force, let cache = KnownWordsCache.load(), cache.isFresh(for: source) || setup.anki != nil {
      knownWords = Set(cache.words)
      knownWordCount = knownWords.count
      return
    }
    guard setup.anki == nil else { return }
    do {
      let words = try await anki.knownWords(
        startedDecks: started, allDecks: all, fields: wordFields)
      knownWords = words
      knownWordCount = words.count
      try? KnownWordsCache(words: words.sorted(), updated: .now, source: source).save()
    } catch {
      knownWordCount = nil
    }
  }
}
