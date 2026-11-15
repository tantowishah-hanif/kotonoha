import Foundation
import Testing

@testable import Kotonoha

/// An in-memory AnkiConnect: decks and cards (deck + note type), enough for the deck actions Kotonoha uses.
final class FakeAnki: @unchecked Sendable {
  struct Card: Equatable {
    var deck: String
    let model: String
  }

  private static let lock = NSLock()
  nonisolated(unsafe) private static var instances: [String: FakeAnki] = [:]

  let host = "fake-\(UUID().uuidString.lowercased())"
  var decks: [String]
  var cards: [Int: Card]
  var actions: [String] = []

  init(decks: [String], cards: [Int: Card]) {
    self.decks = decks
    self.cards = cards
    Self.lock.withLock { Self.instances[host] = self }
  }

  static func instance(for host: String) -> FakeAnki? { lock.withLock { instances[host] } }

  var client: AnkiClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [FakeAnkiProtocol.self]
    return AnkiClient(
      deck: NoteType.deck, endpoint: URL(string: "http://\(host)")!,
      session: URLSession(configuration: configuration))
  }

  func cards(in deck: String) -> [Int] {
    cards.filter { $0.value.deck == deck }.map(\.key).sorted()
  }

  func handle(_ action: String, _ params: [String: Any]) -> Any? {
    lock { actions.append(action) }
    switch action {
    case "deckNames": return decks
    case "createDeck":
      let deck = params["deck"] as! String
      // Like Anki: creating "A::B" also creates "A"; names are case-insensitive.
      var path: [String] = []
      for part in deck.components(separatedBy: "::") {
        path.append(part)
        let name = path.joined(separator: "::")
        if !decks.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
          decks.append(name)
        }
      }
      return 1
    case "findCards": return matching(params["query"] as! String)
    case "changeDeck":
      for id in params["cards"] as! [Int] { cards[id]?.deck = params["deck"] as! String }
      return nil
    case "deleteDecks":
      for deck in params["decks"] as! [String] {
        let prefix = deck.lowercased() + "::"
        decks.removeAll {
          $0.caseInsensitiveCompare(deck) == .orderedSame || $0.lowercased().hasPrefix(prefix)
        }
        cards = cards.filter { $0.value.deck.caseInsensitiveCompare(deck) != .orderedSame }
      }
      return nil
    default: return nil
    }
  }

  private func lock(_ body: () -> Void) { Self.lock.withLock(body) }

  /// Understands `"deck:X"`, `-"deck:X::*"` and `"note:Y"` terms, as Kotonoha writes them.
  private func matching(_ query: String) -> [Int] {
    let regex = try! NSRegularExpression(pattern: #"(-?)"((?:[^"\\]|\\.)*)""#)
    let terms = regex.matches(in: query, range: NSRange(query.startIndex..., in: query)).map {
      (
        negated: !Range($0.range(at: 1), in: query)!.isEmpty,
        text: String(query[Range($0.range(at: 2), in: query)!]).replacingOccurrences(
          of: #"\\(.)"#, with: "$1", options: .regularExpression)
      )
    }
    return cards.filter { _, card in
      terms.allSatisfy { term in
        let hit: Bool
        if term.text.hasPrefix("deck:") {
          let deck = String(term.text.dropFirst(5)).lowercased()
          let name = card.deck.lowercased()
          hit =
            deck.hasSuffix("::*")
            ? name.hasPrefix(String(deck.dropLast()))
            : (name == deck || name.hasPrefix(deck + "::"))
        } else if term.text.hasPrefix("note:") {
          hit = card.model == String(term.text.dropFirst(5))
        } else {
          hit = true
        }
        return hit != term.negated
      }
    }.map(\.key).sorted()
  }
}

final class FakeAnkiProtocol: URLProtocol {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    let body =
      request.httpBody ?? request.httpBodyStream.map { stream -> Data in
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
          let count = stream.read(&buffer, maxLength: buffer.count)
          if count <= 0 { break }
          data.append(buffer, count: count)
        }
        return data
      } ?? Data()
    let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
    let anki = FakeAnki.instance(for: request.url?.host ?? "")
    let result = anki?.handle(
      json["action"] as? String ?? "", json["params"] as? [String: Any] ?? [:])
    let data = try! JSONSerialization.data(withJSONObject: [
      "result": result ?? NSNull(), "error": NSNull(),
    ])
    client?.urlProtocol(
      self,
      didReceive: HTTPURLResponse(
        url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
      cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: data)
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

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

@Suite struct DeckNameTests {
  @Test func buildsPathsAndRejectsBadNames() throws {
    #expect(try DeckName.make(group: "Japanese", name: " Kotonoha ") == "Japanese::Kotonoha")
    #expect(try DeckName.make(group: nil, name: "Kotonoha") == "Kotonoha")
    #expect(throws: DeckName.Problem.empty) { try DeckName.make(group: "Japanese", name: "  ") }
    #expect(throws: DeckName.Problem.separator) { try DeckName.make(group: nil, name: "A::B") }
    #expect(throws: DeckName.Problem.quote) { try DeckName.make(group: nil, name: "a\"b") }
    #expect(DeckName.split("Japanese::Work::Kotonoha") == ("Japanese::Work", "Kotonoha"))
    #expect(DeckName.split("Kotonoha") == (nil, "Kotonoha"))
  }
}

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
        1: .init(deck: "Japanese::Kotonoha", model: own), 2: .init(deck: "Mining", model: "Basic"),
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
