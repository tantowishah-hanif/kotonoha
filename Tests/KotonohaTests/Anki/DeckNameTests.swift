import Foundation
import Testing

@testable import Kotonoha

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
