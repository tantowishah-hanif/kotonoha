import Foundation
import Testing

@testable import Kotonoha

@MainActor
@Suite struct DeckSettingTests {
  private func settings() -> AppSettings {
    testSettings()
  }

  @Test func defaultIsJapaneseKotonoha() {
    let s = settings()
    #expect(s.deck == "Japanese::Kotonoha" && s.deckIsDefault)
  }

  @Test func checkedDecksAndKnownModesFollowTheMove() {
    let s = settings()
    s.checkedDecks = ["Japanese::Kotonoha", "Mining"]
    s.knownWordModes = ["Japanese::Kotonoha": .started]
    s.createdDecks = ["Japanese::Kotonoha"]
    s.deckMoved(from: "Japanese::Kotonoha", to: "Work::K", created: true, removedOld: true)
    #expect(s.deck == "Work::K" && !s.deckIsDefault)
    #expect(s.checkedDecks == ["Mining", "Work::K"])
    #expect(s.knownWordModes == ["Work::K": .started])
    #expect(s.createdDecks == ["Work::K"])
  }

  @Test func changeDeckMovesAndRemembers() async throws {
    let anki = FakeAnki(
      decks: ["Japanese", "Japanese::Kotonoha", "Mining"],
      cards: [
        1: .init(deck: "Japanese::Kotonoha", model: NoteType.name),
        2: .init(deck: "Mining", model: "Basic"),
      ])
    let s = settings()
    s.createdDecks = ["Japanese::Kotonoha"]
    let app = AppState(settings: s, store: try makeStore(entries: []), historyURL: nil)
    app.ankiOverride = anki.client
    let result = try await app.changeDeck(to: "Mining")
    #expect(result.moved == 1 && result.removedOldDeck)
    #expect(s.deck == "Mining")
    #expect(!s.createdDeck("Mining"))  // existed already: never Kotonoha's to delete
    #expect(anki.cards[2]?.deck == "Mining")
  }
}
