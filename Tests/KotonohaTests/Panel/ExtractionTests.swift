import AppKit
import Foundation
import Testing

@testable import Kotonoha

@MainActor
@Suite struct ExtractionTests {
  @Test func sentenceOpensTheExtractionList() throws {
    let app = try makeApp()
    let m = PanelModel(app: app)
    m.open(with: "稟議の確認が必要です。")
    guard case .sentence(let candidates, _) = m.lookup else {
      Issue.record("expected a sentence, got \(m.lookup)")
      return
    }
    #expect(candidates.map(\.word) == ["稟議", "確認", "必要"])  // の and する-like grammar skipped
    #expect(try #require(m.metrics.lookup) < .milliseconds(200))
    #expect(app.history.entries.isEmpty)  // sentences are never saved
  }

  @Test func tooLongOrEnglishSentencesAreBlocked() throws {
    let m = PanelModel(app: try makeApp())
    m.open(with: String(repeating: "稟議の確認が必要です。", count: 40))
    #expect(
      m.lookup
        == .blocked(tr("Too long to list its words (over 300 characters). Copy a shorter part.")))
    m.open(with: "Please check the approval request.")
    #expect(m.lookup == .blocked(tr("Japanese words only.")))
  }

  /// Slack copies custom emoji as `:name:` codes; they pushed a normal message over the 300-character limit.
  @Test func slackEmojiCodesAreRemovedBeforeExtracting() throws {
    let m = PanelModel(app: try makeApp())
    let slack =
      ":zyuuyou:リマインド:zyuuyou:\n"
      + String(repeating: "稟議の確認が必要です。:big_kansha::dogeza_neko1:\n", count: 12)
    #expect(slack.count > WordExtractor.maxSentenceLength)
    m.open(with: slack)
    let candidates = try #require(
      { if case .sentence(let c, _) = m.lookup { c } else { nil } }(), "got \(m.lookup)")
    #expect(candidates.map(\.word) == ["リマインド", "稟議", "確認", "必要"])  // リマインド: not in the fixture
    #expect(m.copiedText.contains(":") == false)
  }
}
