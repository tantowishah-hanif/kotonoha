import AppKit
import Foundation
import Testing

@testable import Kotonoha

@MainActor
@Suite struct HistoryTests {
  @Test func recordsFindsAndMovesToTop() {
    let history = HistoryStore(url: nil)
    history.record(aiExplanation, aiExample: true, language: .english)
    var other = aiExplanation
    other.dictionaryForm = "確認"
    other.reading = "かくにん"
    history.record(other, aiExample: false, language: .english)
    #expect(history.entries.map(\.word) == ["確認", "検討"])
    history.record(aiExplanation, aiExample: true, language: .english)
    #expect(history.entries.map(\.word) == ["検討", "確認"])
    #expect(history.entries[0].lookups == 2)
    #expect(history.find(word: "検討", reading: "けんとう", language: .english) != nil)
    #expect(history.find(word: "検討", reading: "けんとう", language: .japanese) == nil)
  }

  @Test func aiExampleIsNeverReplacedByADictionaryOne() {
    let history = HistoryStore(url: nil)
    history.record(aiExplanation, aiExample: true, language: .english)
    var plain = aiExplanation
    plain.example = .init(ja: "その問題を<b>検討</b>しましょう。", en: "Let's examine the problem.")
    history.record(plain, aiExample: false, language: .english)
    #expect(history.entries[0].aiExample)
    #expect(history.entries[0].explanation.example == aiExplanation.example)
  }

  @Test func persistsSearchesAndClears() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "kb-history-\(UUID()).json")
    let history = HistoryStore(url: url)
    history.record(aiExplanation, aiExample: true, language: .english)
    history.flush()
    let reloaded = HistoryStore(url: url)
    #expect(reloaded.entries.map(\.word) == ["検討"])
    #expect(reloaded.search("consid").count == 1)
    #expect(reloaded.search("けんとう").count == 1)
    #expect(reloaded.search("zzz").isEmpty)
    reloaded.clear()
    reloaded.flush()
    #expect(HistoryStore(url: url).entries.isEmpty)
  }

  @Test func reopeningAWordUsesHistoryWithoutClaude() throws {
    let app = try makeApp(ai: true)
    app.history.record(aiExplanation, aiExample: true, language: .english)
    let m = PanelModel(app: app)
    m.open(with: "検討")
    #expect(m.fromHistory)
    #expect(m.exampleSource == .ai)
    #expect(m.draft?.example == aiExplanation.example)
    #expect(m.ai == .idle)  // no Claude Code in tests: a call would have failed
  }

  @Test func lookupsAreRecordedButNotHalfTypedOrExtractedOnes() async throws {
    let app = try makeApp()
    let m = PanelModel(app: app)
    m.open(with: "稟議")
    #expect(await eventually { app.history.entries.map(\.word) == ["稟議"] })

    m.copiedText = "検討"
    m.textChanged()
    try await Task.sleep(for: PanelModel.typingDelay + .milliseconds(100))
    #expect(app.history.entries.count == 1)  // typed, not yet settled
    #expect(await eventually { app.history.entries.map(\.word) == ["検討", "稟議"] })

    let extracted = PanelModel(app: app, origin: .extraction)
    extracted.open(with: "確認")
    try await Task.sleep(for: .milliseconds(50))
    #expect(!app.history.entries.contains { $0.word == "確認" })
  }

  @Test func keepHistoryOffRecordsNothing() async throws {
    let app = try makeApp(keepHistory: false)
    PanelModel(app: app).open(with: "稟議")
    try await Task.sleep(for: .milliseconds(50))
    #expect(app.history.entries.isEmpty)
  }
}
