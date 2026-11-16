import AppKit
import Foundation
import Testing

@testable import Kotonoha

/// Switching between a word's entries (の: 乃, 野…) must not restart or drop their AI examples.
@MainActor
@Suite struct EntrySwitchTests {
  private static let good = "EXAMPLE: <b>生物</b>を見た。\nTRANSLATION: I saw it.\nHINT: h"
  /// Puts 見た, not the word, in bold: rejected.
  private static let bad = "EXAMPLE: 授業を<b>見た</b>。\nTRANSLATION: I saw the class.\nHINT: h"

  /// A stand-in `claude` that waits, then answers (or fails).
  private func fakeClaude(fails: Bool = false) throws -> (ClaudeCodeClient, FakeClaude) {
    let fake = try FakeClaude(
      "sleep 0.6\n"
        + (fails ? FakeClaude.result("boom", isError: true) : FakeClaude.result(Self.good)))
    return (fake.client, fake)
  }

  /// A stand-in `claude` whose first answer doesn't contain the word (rejected) and later answers do.
  private func fakeClaudeRejectedFirst() throws -> (ClaudeCodeClient, FakeClaude) {
    let fake = try FakeClaude(
      """
      if [ "$(wc -l < "$(dirname "$0")/calls.log")" -le 1 ]; then
        \(FakeClaude.result(Self.bad))
      else
        \(FakeClaude.result(Self.good))
      fi
      """)
    return (fake.client, fake)
  }

  @Test func aRejectedSentenceIsAskedOnceMore() async throws {
    let (client, fake) = try fakeClaudeRejectedFirst()
    let m = try model(client)
    m.open(with: "生物")
    #expect(await eventually(timeout: .seconds(5)) { m.ai == .done })
    #expect(m.exampleSource == .ai)
    #expect(m.draft?.example.ja == "<b>生物</b>を見た。")
    #expect(fake.calls == 2)
  }

  /// Haiku sometimes rejects its own first sentence (移行 for 遷移) and writes a corrected EXAMPLE line in the
  /// same reply: that one is used, without a second call.
  @Test func aSentenceCorrectedLaterInTheSameReplyIsUsed() async throws {
    let fake = try FakeClaude(
      """
      \(FakeClaude.delta("EXAMPLE: 授業を<b>見た</b>。\n"))
      \(FakeClaude.delta("EXAMPLE: <b>生物</b>を見た。\nTRANSLATION: I saw it.\nHINT: h"))
      \(FakeClaude.result("EXAMPLE: 授業を<b>見た</b>。\n" + Self.good))
      """)
    let m = try model(fake.client)
    m.open(with: "生物")
    #expect(await eventually(timeout: .seconds(5)) { m.ai == .done })
    #expect(m.exampleSource == .ai)
    #expect(m.draft?.example.ja == "<b>生物</b>を見た。")
    #expect(fake.calls == 1)
  }

  private func model(_ client: ClaudeCodeClient) throws -> PanelModel {
    let store = try makeStore(entries: [
      (
        1, true,
        entry(
          ["生物"], [("せいぶつ", ["*"])], pos: ["n"], glosses: ["living thing"],
          example: (form: "生物", ja: "<b>生物</b>の授業。", en: "Biology class."))
      ),
      (
        2, false,
        entry(
          ["生物"], [("なまもの", ["*"])], pos: ["n"], glosses: ["raw food"],
          example: (form: "生物", ja: "<b>生物</b>は早めに。", en: "Eat raw food soon."))
      ),
    ])
    let settings = testSettings()
    settings.aiEnabled = true
    settings.keepHistory = false
    let app = AppState(settings: settings, store: store, historyURL: nil)
    app.claude = client
    return PanelModel(app: app)
  }

  private func entryIDs(_ m: PanelModel) throws -> [Int] {
    guard case .found(_, let entries) = m.lookup else { throw CancellationError() }
    return entries.map(\.id)
  }

  @Test func switchingEntriesKeepsEachCallRunning() async throws {
    let (client, fake) = try fakeClaude()
    let m = try model(client)
    m.open(with: "生物")
    let ids = try entryIDs(m)
    #expect(ids.count == 2)
    let first = try #require(m.selectedEntryID)
    let second = try #require(ids.first { $0 != first })
    m.select(entryID: second)
    m.select(entryID: first)
    guard case .running = m.ai else {
      Issue.record("the first entry's call should still be running, got \(m.ai)")
      return
    }
    #expect(await eventually(timeout: .seconds(5)) { m.ai == .done })
    #expect(m.exampleSource == .ai)
    m.select(entryID: second)
    #expect(await eventually(timeout: .seconds(5)) { m.ai == .done })
    #expect(m.exampleSource == .ai)
    #expect(m.draft?.reading != nil)
    m.select(entryID: first)  // back again: shown from this panel, no new call
    #expect(m.ai == .done && m.exampleSource == .ai)
    #expect(fake.calls == 2)
  }

  @Test func regenerateShowsProgressNotTheOldExample() async throws {
    let (client, fake) = try fakeClaude()
    let m = try model(client)
    m.open(with: "生物")
    #expect(await eventually(timeout: .seconds(5)) { m.ai == .done })
    #expect(m.exampleSource == .ai)
    #expect(m.canRegenerate)
    m.regenerate()
    #expect(m.isAIRunning)
    #expect(m.draft?.example.ja == "")  // the old AI example is gone while the new one is written
    #expect(m.canRegenerate == false)
    #expect(await eventually(timeout: .seconds(5)) { m.ai == .done })
    #expect(m.draft?.example.ja == "<b>生物</b>を見た。")
    #expect(fake.calls == 2)
  }

  @Test func aFailedRegenerateKeepsTheAIExampleThatWasShown() async throws {
    let (client, _) = try fakeClaude()
    let m = try model(client)
    m.open(with: "生物")
    #expect(await eventually(timeout: .seconds(5)) { m.ai == .done })
    let (failing, _) = try fakeClaude(fails: true)
    m.app.claude = failing
    m.regenerate()
    #expect(
      await eventually(timeout: .seconds(5)) {
        if case .failed = m.ai { true } else { false }
      })
    #expect(m.exampleSource == .ai)
    #expect(m.draft?.example.ja == "<b>生物</b>を見た。")
  }

  @Test func aFailedCallFallsBackToTheDictionaryExample() async throws {
    let (client, fake) = try fakeClaude(fails: true)
    let m = try model(client)
    m.open(with: "生物")
    let first = try #require(m.selectedEntryID)
    #expect(m.draft?.example.ja == "")  // while AI works, progress shows, not the dictionary example
    #expect(m.exampleSource == .none)
    #expect(
      await eventually(timeout: .seconds(5)) {
        if case .failed = m.ai { true } else { false }
      })
    #expect(m.exampleSource == .tatoeba)  // the dictionary example only as the fallback
    #expect(BoldExample.plain(m.draft?.example.ja ?? "") == "生物の授業。")
    let second = try #require(try entryIDs(m).first { $0 != first })
    m.select(entryID: second)
    m.select(entryID: first)  // the failure is kept; Regenerate retries, switching doesn't
    #expect(m.exampleSource == .tatoeba)
    try await Task.sleep(for: .milliseconds(100))
    #expect(fake.calls == 2)
  }
}
