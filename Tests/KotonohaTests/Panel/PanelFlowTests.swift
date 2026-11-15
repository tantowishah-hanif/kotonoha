import Foundation
import Testing

@testable import Kotonoha

@MainActor
@Suite struct PanelFlowTests {
  private func model(ai: Bool = false) throws -> PanelModel {
    let store = try makeStore(
      entries: [
        (
          1, true,
          entry(
            ["検討"], [("けんとう", ["*"])], pos: ["n", "vs"], glosses: ["consideration"],
            example: (form: "検討", ja: "その問題を検討しましょう。", en: "Let's examine the problem."))
        ),
        (2, false, entry(["稟議"], [("りんぎ", ["*"])], pos: ["n"], glosses: ["circular"])),
        (3, true, entry(["生物"], [("せいぶつ", ["*"])], pos: ["n"], glosses: ["living thing"])),
        (4, false, entry(["生物"], [("なまもの", ["*"])], pos: ["n"], glosses: ["raw food"])),
      ], names: ["佐藤": "surname"])
    let settings = testSettings()
    settings.aiEnabled = ai
    return PanelModel(app: AppState(settings: settings, store: store, historyURL: nil))
  }

  @Test func dictionaryResultIsImmediateWithTatoebaExample() throws {
    let m = try model()
    m.open(with: "検討させていただきます\n")
    #expect(m.lookup == .found(matched: "検討", entries: m.lookupEntries))
    #expect(m.draft?.dictionaryForm == "検討")
    #expect(m.draft?.example.ja == "その問題を<b>検討</b>しましょう。")
    #expect(m.exampleSource == .tatoeba)
    #expect(m.ai == .idle)  // AI off: nothing is sent
    #expect(m.directions == CardDirections(jpToEn: true, enToJp: false))
    #expect(try #require(m.metrics.lookup) < .milliseconds(100))
  }

  @Test func wordWithoutExampleShowsNone() throws {
    let m = try model()
    m.open(with: "稟議")
    #expect(m.exampleSource == .none)
    #expect(m.draft?.example.ja == "")
  }

  @Test func edgeCasesNeverReachTheDictionaryOrClaude() throws {
    let m = try model(ai: true)
    m.open(with: "")
    #expect(m.lookup == .idle)
    m.open(with: "来週までに稟議を通します。")
    guard case .sentence = m.lookup else {  // a sentence becomes the extraction list, never a lookup
      Issue.record("expected the extraction list, got \(m.lookup)")
      return
    }
    #expect(m.ai == .idle)
    m.open(with: "approval")
    #expect(m.lookup == .blocked(tr("Japanese words only.")))
    m.open(with: "佐藤")
    #expect(m.lookup == .name(word: "佐藤", type: "surname"))
    m.open(with: "ノートラス")
    #expect(m.lookup == .notFound(word: "ノートラス"))
    #expect(m.ai == .idle)  // unknown words are only sent on an explicit click
  }

  @Test func homographPickerSwitchesEntry() throws {
    let m = try model()
    m.open(with: "生物")
    #expect(m.lookupEntries.map(\.id) == [3, 4])
    m.select(entryID: 4)
    #expect(m.draft?.reading == "なまもの")
    #expect(m.draft?.meaningEn == "raw food")
  }

  @Test func aiOnWithoutClaudeKeepsTheDictionaryCard() throws {
    let m = try model(ai: true)
    m.open(with: "検討")
    guard case .failed = m.ai else {
      Issue.record("expected an AI failure without Claude Code, got \(m.ai)")
      return
    }
    #expect(m.exampleSource == .tatoeba)
  }

  @Test func typingRunsOneDebouncedLookup() async throws {
    let m = try model()
    for text in ["検", "検討", "検討さ", "検討させていただきます"] {
      m.copiedText = text
      m.textChanged()
      try await Task.sleep(for: .milliseconds(40))  // faster than the typing delay
    }
    #expect(m.lookupCount == 0)
    #expect(await eventually { m.lookupCount == 1 })
    try await Task.sleep(for: PanelModel.typingDelay)
    #expect(m.lookupCount == 1)  // and only one
    #expect(m.draft?.dictionaryForm == "検討")
    #expect(try #require(m.metrics.lookup) < .milliseconds(50))
  }

  @Test func typingIsQuietAboutHalfTypedInput() async throws {
    let m = try model()
    m.copiedText = "kentou"  // romaji while the input method is composing
    m.textChanged()
    #expect(await eventually { m.lookupCount == 1 })
    #expect(m.lookup == .idle)
    m.lookUp()  // Return
    #expect(m.lookup == .blocked(tr("Japanese words only.")))
  }

  @Test func aiWaitsUntilTypingSettles() async throws {
    let m = try model(ai: true)
    m.copiedText = "検討"
    m.textChanged()
    #expect(await eventually { m.draft?.dictionaryForm == "検討" })
    #expect(m.isAIRunning)  // progress shows, but Claude isn't asked yet (no attempt has failed)
    m.copiedText = "検討さ"  // still typing: the pending AI call is cancelled
    m.textChanged()
    let attempted = await eventually {
      if case .failed = m.ai { return true }
      return false
    }
    #expect(attempted, "expected one AI attempt after settling, got \(m.ai)")  // no Claude Code in tests
    #expect(m.lookupCount == 2)
  }

  @Test func openingThePanelDoesNotLookUpTwice() async throws {
    let m = try model()
    m.open(with: "検討")
    m.textChanged()  // SwiftUI reports the programmatic edit too
    try await Task.sleep(for: PanelModel.typingDelay + .milliseconds(200))
    #expect(m.lookupCount == 1)
  }

  @Test func panelsShareSetupButKeepTheirOwnLookup() throws {
    let first = try model()
    let second = PanelModel(app: first.app)
    first.open(with: "検討")
    second.open(with: "稟議")
    #expect(first.draft?.dictionaryForm == "検討")
    #expect(second.draft?.dictionaryForm == "稟議")
    first.app.setup.anki = "Anki isn't running"
    #expect(!first.canAdd && !second.canAdd)  // one shared setup
  }

  @Test func addIsDisabledWithoutAnki() throws {
    let m = try model()
    m.open(with: "検討")
    m.app.setup.anki = "Anki isn't running"
    #expect(!m.canAdd)
  }
}

extension PanelModel {
  fileprivate var lookupEntries: [DictionaryEntry] {
    if case .found(_, let entries) = lookup { return entries }
    return []
  }
}
