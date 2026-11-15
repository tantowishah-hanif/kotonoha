import Foundation
import Testing

@testable import Kotonoha

private let own = NoteType.name

@Suite struct DeckMoveTests {
  @Test func movesOnlyKotonohasCardsAndRemovesItsEmptyDeck() async throws {
    let anki = FakeAnki(
      decks: ["Default", "Japanese", "Japanese::Kotonoha", "Sentence Mining"],
      cards: [
        1: .init(deck: "Japanese::Kotonoha", model: own),
        2: .init(deck: "Japanese::Kotonoha", model: own),
        3: .init(deck: "Sentence Mining", model: "Basic"),
        4: .init(deck: "Japanese", model: "Basic"),
      ])
    let result = try await anki.client.moveOwnCards(
      from: "Japanese::Kotonoha", to: "Work::Kotonoha", mayDeleteOld: true)
    #expect(
      result == .init(deck: "Work::Kotonoha", moved: 2, createdDeck: true, removedOldDeck: true))
    #expect(anki.cards(in: "Work::Kotonoha") == [1, 2])
    #expect(anki.cards[3]?.deck == "Sentence Mining")
    #expect(anki.cards[4]?.deck == "Japanese")
    #expect(!anki.decks.contains("Japanese::Kotonoha"))
    #expect(anki.decks.contains("Japanese"))  // parents are never removed
  }

  @Test func otherCardsKeepTheOldDeck() async throws {
    let anki = FakeAnki(
      decks: ["Japanese", "Japanese::Kotonoha"],
      cards: [
        1: .init(deck: "Japanese::Kotonoha", model: own),
        2: .init(deck: "Japanese::Kotonoha", model: "Basic"),
      ])
    let result = try await anki.client.moveOwnCards(
      from: "Japanese::Kotonoha", to: "New", mayDeleteOld: true)
    #expect(result.moved == 1 && !result.removedOldDeck)
    #expect(anki.cards[2]?.deck == "Japanese::Kotonoha")
    #expect(anki.decks.contains("Japanese::Kotonoha"))
  }

  @Test func aDeckKotonohaDidntCreateIsNeverRemoved() async throws {
    let anki = FakeAnki(
      decks: ["Sentence Mining"], cards: [1: .init(deck: "Sentence Mining", model: own)])
    let result = try await anki.client.moveOwnCards(
      from: "Sentence Mining", to: "Japanese::Kotonoha", mayDeleteOld: false)
    #expect(result.moved == 1 && !result.removedOldDeck)
    #expect(anki.decks.contains("Sentence Mining"))
    #expect(!anki.actions.contains("deleteDecks"))
  }

  @Test func subdecksAreLeftAloneAndKeepTheirParent() async throws {
    let anki = FakeAnki(
      decks: ["Kotonoha", "Kotonoha::Old"],
      cards: [
        1: .init(deck: "Kotonoha", model: own),
        2: .init(deck: "Kotonoha::Old", model: own),
      ])
    let result = try await anki.client.moveOwnCards(
      from: "Kotonoha", to: "Moved", mayDeleteOld: true)
    #expect(result.moved == 1 && !result.removedOldDeck)
    #expect(anki.cards[2]?.deck == "Kotonoha::Old")
  }

  @Test func existingDeckWithOtherCasingIsReusedNotDuplicated() async throws {
    let anki = FakeAnki(
      decks: ["Japanese", "Japanese::Kotonoha", "Work"],
      cards: [
        1: .init(deck: "Japanese::Kotonoha", model: own), 2: .init(deck: "Work", model: "Basic"),
      ])
    let result = try await anki.client.moveOwnCards(
      from: "Japanese::Kotonoha", to: "work", mayDeleteOld: false)
    #expect(result.deck == "Work" && !result.createdDeck)
    #expect(anki.decks.filter { $0.lowercased() == "work" }.count == 1)
    #expect(anki.cards[2]?.deck == "Work")
  }

  @Test func movingIntoASubdeckOfTheOldDeckKeepsTheParent() async throws {
    let anki = FakeAnki(
      decks: ["Kotonoha"], cards: [1: .init(deck: "Kotonoha", model: own)])
    let result = try await anki.client.moveOwnCards(
      from: "Kotonoha", to: "Kotonoha::Work", mayDeleteOld: true)
    #expect(result.moved == 1 && !result.removedOldDeck)
    #expect(anki.decks.contains("Kotonoha"))
  }

  @Test func sameDeckOrMissingOldDeckMovesNothing() async throws {
    let anki = FakeAnki(decks: ["A"], cards: [1: .init(deck: "A", model: own)])
    #expect(try await anki.client.moveOwnCards(from: "A", to: "a", mayDeleteOld: true).moved == 0)
    #expect(anki.decks == ["A"])
    #expect(
      try await anki.client.moveOwnCards(from: "Gone", to: "B", mayDeleteOld: true).moved == 0)
    #expect(anki.cards[1]?.deck == "A")
  }

  @Test func defaultDeckIsNeverRemoved() async throws {
    let anki = FakeAnki(decks: ["Default"], cards: [1: .init(deck: "Default", model: own)])
    let result = try await anki.client.moveOwnCards(from: "Default", to: "K", mayDeleteOld: true)
    #expect(result.moved == 1 && !result.removedOldDeck)
    #expect(anki.decks.contains("Default"))
  }

  @Test func deckInfoCountsOwnAndOtherCards() async throws {
    let anki = FakeAnki(
      decks: ["Mining", "Mining::Sub"],
      cards: [
        1: .init(deck: "Mining", model: own), 2: .init(deck: "Mining", model: "Basic"),
        3: .init(deck: "Mining::Sub", model: "Basic"),
      ])
    let info = try await anki.client.deckInfo("mining")
    #expect(
      info == .init(name: "Mining", exists: true, ownCards: 1, otherCards: 2, hasSubdecks: true))
    #expect(try await anki.client.deckInfo("Nope").exists == false)
  }
}
