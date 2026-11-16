import Foundation
import Testing

@testable import Kotonoha

/// The CLI keeps running for 0.25–1.8 s after its result line; the answer must not wait for that.
@Suite struct ClaudeCodeClientTests {
  private static let reply = "EXAMPLE: <b>生物</b>を見た。\nTRANSLATION: I saw it.\nHINT: h"

  private static func seibutsu() throws -> DictionaryEntry {
    try JSONDecoder().decode(
      DictionaryEntry.self,
      from: Data(entry(["生物"], [("せいぶつ", ["*"])], pos: ["n"], glosses: ["living thing"]).utf8))
  }

  @Test(.timeLimit(.minutes(1))) func theExampleStreamEndsAtTheResultLine() async throws {
    let fake = try FakeClaude("\(FakeClaude.result(Self.reply))\nsleep 5")
    let start = ContinuousClock.now
    var last: Enrichment?
    for try await enrichment in fake.client.enrich(
      word: "生物", reading: "せいぶつ", entry: try Self.seibutsu(), knownWords: [])
    {
      last = enrichment
    }
    #expect(ContinuousClock.now - start < .seconds(2))
    #expect(last?.example.ja == "<b>生物</b>を見た。")
    #expect(last?.hint == "h")
  }

  @Test(.timeLimit(.minutes(1))) func askAIReturnsAtTheResultLine() async throws {
    let explanation: [String: Any] = [
      "is_word": true, "reason": "", "dictionary_form": "未学習", "reading": "みがくしゅう",
      "meaning_en": "not yet learned", "hint": "h", "usage": "", "scenarios": [],
      "example": ["ja": "<b>未学習</b>の単語。", "en": "An unlearned word."],
      "formality_level": "Neutral", "formality_note": "",
    ]
    let fake = try FakeClaude(
      FakeClaude.line(["type": "result", "is_error": false, "structured_output": explanation])
        + "\nsleep 5")
    let start = ContinuousClock.now
    let answer = try await fake.client.explain(word: "未学習")
    #expect(ContinuousClock.now - start < .seconds(2))
    #expect(answer.dictionaryForm == "未学習")
  }

  @Test func aCLIErrorIsReported() async throws {
    let fake = try FakeClaude(FakeClaude.result("boom", isError: true))
    await #expect(throws: ClaudeCodeClient.Failure.failed("boom")) {
      try await fake.client.explain(word: "未学習")
    }
  }

  @Test func exitingWithoutAResultReportsStderr() async throws {
    let fake = try FakeClaude("echo 'not logged in' >&2\nexit 1")
    await #expect(throws: ClaudeCodeClient.Failure.failed("not logged in")) {
      try await fake.client.explain(word: "未学習")
    }
  }
}
