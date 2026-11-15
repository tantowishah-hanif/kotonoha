import Foundation
import Testing

@testable import Kotonoha

@MainActor
@Suite struct WordPreviewTests {
  private func model(ai: Bool = false) throws -> PanelModel {
    let store = try makeStore(entries: [
      (
        1, true,
        entry(
          ["検討"], [("けんとう", ["*"])], pos: ["n", "vs"], glosses: ["consideration"],
          example: (form: "検討", ja: "その問題を検討しましょう。", en: "Let's examine the problem."))
      ),
      (2, true, entry(["必要"], [("ひつよう", ["*"])], pos: ["adj-na", "n"], glosses: ["necessary"])),
      (3, true, entry(["生物"], [("せいぶつ", ["*"])], pos: ["n"], glosses: ["living thing"])),
      (4, false, entry(["生物"], [("なまもの", ["*"])], pos: ["n"], glosses: ["raw food"])),
      (5, true, entry([], [("デモ", ["*"])], pos: ["n"], glosses: ["demonstration"])),
      (6, true, entry([], [("テナント", ["*"])], pos: ["n"], glosses: ["tenant"])),
    ])
    let settings = testSettings()
    settings.aiEnabled = ai
    return PanelModel(app: AppState(settings: settings, store: store, historyURL: nil))
  }

  private func candidates(_ m: PanelModel) throws -> [WordExtractor.Candidate] {
    try #require({ if case .sentence(let c, _) = m.lookup { c } else { nil } }(), "got \(m.lookup)")
  }

  @Test func previewStartsOnTheFirstWordWithItsEntryAndExample() throws {
    let m = try model()
    m.open(with: "検討が必要です。")
    let preview = try #require(m.wordPreview)
    #expect(preview.candidate.word == "検討")
    #expect(preview.meanings == ["consideration"])
    #expect(preview.example?.ja == "その問題を<b>検討</b>しましょう。")
  }

  @Test func highlightMovesAndStopsAtBothEnds() throws {
    let m = try model()
    m.open(with: "検討が必要です。")
    m.moveHighlight(by: -1)
    #expect(m.wordPreview?.candidate.word == "検討")
    m.moveHighlight(by: 1)
    #expect(m.wordPreview?.candidate.word == "必要")
    m.moveHighlight(by: 5)
    #expect(m.wordPreview?.candidate.word == "必要")
  }

  @Test func wordWithSeveralEntriesNamesTheOtherReadings() throws {
    let m = try model()
    m.open(with: "生物が必要です。")
    let preview = try #require(m.wordPreview)
    #expect(preview.candidate.word == "生物")
    #expect(preview.entry?.reading(for: "生物") == "せいぶつ")
    #expect(preview.otherReadings == ["なまもの"])
  }

  @Test func wordNotInTheDictionaryHasNoEntry() throws {
    let m = try model()
    m.open(with: "デモテナントが必要です。")
    let unknown = try #require(try candidates(m).first { $0.inDictionary == false })
    m.preview(unknown)
    #expect(m.wordPreview?.entry == nil)
    #expect(m.wordPreview?.meanings.isEmpty == true)
  }

  @Test func previewingSendsAndRecordsNothing() throws {
    let m = try model(ai: true)
    m.open(with: "検討が必要です。")
    for candidate in try candidates(m) { m.preview(candidate) }
    #expect(m.ai == .idle)
    #expect(m.app.history.entries.isEmpty)
  }

  @Test func tabFocusesTheListOnlyWhenThereIsOne() throws {
    let m = try model()
    m.open(with: "検討")
    #expect(m.focusWordList() == false)
    m.open(with: "検討が必要です。")
    let before = m.listFocusRequest
    #expect(m.focusWordList())
    #expect(m.listFocusRequest == before + 1)
  }
}
