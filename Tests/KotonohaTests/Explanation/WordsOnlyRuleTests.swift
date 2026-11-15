import Testing

@testable import Kotonoha

@Suite struct WordsOnlyRuleTests {
  @Test(arguments: ["稟議", "検討させていただきます", "ログ", "人々", "ｶﾀｶﾅ", "  稟議\n"])
  func acceptsSingleJapaneseWords(_ text: String) throws {
    #expect(try WordsOnlyRule.check(text) == text.trimmingCharacters(in: .whitespacesAndNewlines))
  }

  @Test func rejectsEmpty() {
    #expect(throws: WordsOnlyRule.Violation.empty) { try WordsOnlyRule.check("  \n") }
  }

  @Test(arguments: [
    "来週までに稟議を通します。",
    "稟議、承認",
    "稟議\n承認",
    String(repeating: "あ", count: 31),
  ])
  func rejectsSentences(_ text: String) {
    #expect(throws: WordsOnlyRule.Violation.notAWord) { try WordsOnlyRule.check(text) }
  }

  @Test(arguments: ["approval", "123", "OK!"])
  func rejectsNonJapanese(_ text: String) {
    #expect(throws: WordsOnlyRule.Violation.notJapanese) { try WordsOnlyRule.check(text) }
  }
}
