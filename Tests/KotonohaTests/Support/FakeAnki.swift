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
