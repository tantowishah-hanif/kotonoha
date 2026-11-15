import AppKit
import Foundation
import Testing

@testable import Kotonoha

@MainActor
@Suite struct SentenceTranslationTests {
  private func model(_ translator: RecordingTranslator, hide: Bool = false) throws -> PanelModel {
    let store = try makeStore(entries: [
      (1, true, entry(["成長"], [("せいちょう", ["*"])], pos: ["n", "vs"], glosses: ["growth"])),
      (2, true, entry(["能力"], [("のうりょく", ["*"])], pos: ["n"], glosses: ["ability"])),
      (3, true, entry(["検討"], [("けんとう", ["*"])], pos: ["n", "vs"], glosses: ["consideration"])),
    ])
    let settings = testSettings()
    settings.hideTranslation = hide
    return PanelModel(
      app: AppState(settings: settings, store: store, historyURL: nil, translator: translator))
  }

  @Test func aPhraseIsTranslatedNextToItsWords() async throws {
    let translator = RecordingTranslator()
    let m = try model(translator)
    m.open(with: "ノートラスで成長させたい能力")
    #expect(await eventually { m.sentenceTranslation == .done("EN: ノートラスで成長させたい能力") })
    guard case .sentence(let candidates, _) = m.lookup else {
      Issue.record("expected the word list, got \(m.lookup)")
      return
    }
    #expect(candidates.map(\.word) == ["ノートラス", "成長", "能力"])
    #expect(m.metrics.translation != nil)
  }

  @Test func aFullSentenceIsTranslatedAndNeverSaved() async throws {
    let translator = RecordingTranslator()
    let m = try model(translator)
    let sentence = "来週、能力の成長について検討しましょう。"
    m.open(with: sentence)
    #expect(await eventually { m.sentenceTranslation == .done("EN: \(sentence)") })
    #expect(m.app.history.entries.isEmpty)
    #expect(m.ai == .idle)
  }

  @Test func aDictionaryWordIsNotTranslated() async throws {
    let translator = RecordingTranslator()
    let m = try model(translator)
    m.open(with: "検討")
    try await Task.sleep(for: .milliseconds(100))
    #expect(m.sentenceTranslation == .idle)
    #expect(await translator.requests.isEmpty)
  }

  @Test func missingLanguagePackAsksForDownloadThenTranslates() async throws {
    let translator = RecordingTranslator(availability: .needsDownload)
    let m = try model(translator)
    m.open(with: "成長させたい能力")
    #expect(await eventually { m.sentenceTranslation == .needsDownload(waiting: false) })
    #expect(await translator.requests.isEmpty)
    await translator.setAvailability(.installed)
    // As after "Download Languages…" (without opening System Settings in a test): re-check finds it.
    m.open(with: "成長させたい能力")
    #expect(await eventually { m.sentenceTranslation == .done("EN: 成長させたい能力") })
  }

  @Test func unsupportedAndFailureKeepTheWordList() async throws {
    for translator in [
      RecordingTranslator(availability: .unsupported), RecordingTranslator(fails: true),
    ] {
      let m = try model(translator)
      m.open(with: "成長させたい能力")
      #expect(
        await eventually {
          if case .unavailable = m.sentenceTranslation { true } else { false }
        })
      guard case .sentence(let candidates, _) = m.lookup else {
        Issue.record("expected the word list, got \(m.lookup)")
        continue
      }
      #expect(!candidates.isEmpty)
    }
  }

  @Test func editingTheTextDropsAStaleTranslation() async throws {
    let translator = RecordingTranslator(delay: .milliseconds(300))
    let m = try model(translator)
    m.open(with: "成長させたい能力")
    #expect(await eventually { m.sentenceTranslation == .running })
    m.open(with: "検討")
    try await Task.sleep(for: .milliseconds(500))
    #expect(m.sentenceTranslation == .idle)
  }

  @Test func hideTranslationHidesItUntilRevealed() async throws {
    let m = try model(RecordingTranslator(), hide: true)
    m.open(with: "成長させたい能力")
    #expect(await eventually { if case .done = m.sentenceTranslation { true } else { false } })
    #expect(!m.showsTranslation)
    m.translationRevealed = true
    #expect(m.showsTranslation)
  }
}
