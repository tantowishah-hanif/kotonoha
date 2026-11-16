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

  private func answer(
    _ fake: FakeClaude, knownWords: Set<String> = [], prepared: ClaudeCodeClient.Prepared? = nil
  )
    async throws -> Enrichment?
  {
    var last: Enrichment?
    for try await enrichment in fake.client.enrich(
      word: "生物", reading: "せいぶつ", entry: try Self.seibutsu(), knownWords: knownWords,
      prepared: prepared)
    {
      last = enrichment
    }
    return last
  }

  /// The prompt is sent over stdin, so a process launched ahead (before the word was known) is called the same way.
  @Test func theWordGoesOverStdinNotTheCommandLine() async throws {
    let fake = try FakeClaude(FakeClaude.result(Self.reply))
    #expect(try await answer(fake)?.example.ja == "<b>生物</b>を見た。")
    #expect(fake.arguments.contains("--input-format stream-json"))
    #expect(fake.arguments.contains("生物") == false)
    let message = try #require(fake.messages.first)
    let object = try #require(
      try JSONSerialization.jsonObject(with: Data(message.utf8)) as? [String: Any])
    let content = try #require((object["message"] as? [String: Any])?["content"] as? String)
    #expect(object["type"] as? String == "user")
    #expect(content.contains("生物"))
  }

  @Test func aProcessLaunchedAheadIsUsed() async throws {
    let fake = try FakeClaude(FakeClaude.result(Self.reply))
    let prepared = fake.client.prepareEnrich(knownWords: ["猫"])
    #expect(await eventually { fake.launches == 1 })
    #expect(fake.calls == 0)  // nothing is sent until the call
    #expect(try await answer(fake, knownWords: ["猫"], prepared: prepared) != nil)
    #expect(fake.launches == 1)
    #expect(fake.calls == 1)
  }

  @Test func aProcessLaunchedForOtherKnownWordsIsReplaced() async throws {
    let fake = try FakeClaude(FakeClaude.result(Self.reply))
    let prepared = fake.client.prepareEnrich(knownWords: ["猫"])
    #expect(await eventually { fake.launches == 1 })
    #expect(try await answer(fake, knownWords: ["犬"], prepared: prepared) != nil)
    // ≥ 1: the new process may also be stopped at its result line before it exits by itself.
    #expect(await eventually { fake.terminations >= 1 })
    #expect(prepared.isUsable == false)
    #expect(fake.launches == 2)
    #expect(fake.calls == 1)
  }

  @Test func aProcessThatExitedIsReplaced() async throws {
    let fake = try FakeClaude(FakeClaude.result(Self.reply), firstLaunchExits: true)
    let prepared = fake.client.prepareEnrich(knownWords: [])
    #expect(await eventually(timeout: .seconds(5)) { prepared.isUsable == false })
    #expect(try await answer(fake, prepared: prepared)?.hint == "h")
    #expect(fake.launches == 2)
  }

  /// Logged out or crashed: no result line, so the CLI's own message is shown.
  @Test func anExampleCallEndingWithoutAResultReportsStderr() async throws {
    let fake = try FakeClaude("echo 'not logged in' >&2\nexit 1")
    await #expect(throws: ClaudeCodeClient.Failure.failed("not logged in")) {
      _ = try await answer(fake)
    }
  }

  @Test func askAIExitingCleanlyWithoutAResultIsMalformed() async throws {
    let fake = try FakeClaude("echo 'something else'")
    await #expect(throws: ClaudeCodeClient.Failure.malformedResponse) {
      try await fake.client.explain(word: "未学習")
    }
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
