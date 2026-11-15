import AppKit
import Foundation
import Testing

@testable import Kotonoha

@Suite struct ExampleTests {
  @Test func boldsTheFormUsedInTheSentence() {
    #expect(
      BoldExample.mark(in: "明日、お客様の会社に伺います。", candidates: ["伺います", "伺う"])
        == "明日、お客様の会社に<b>伺います</b>。")
  }

  @Test func fallsBackToTheStemForInflectedForms() {
    #expect(BoldExample.mark(in: "彼は本を書いた。", candidates: ["書く"]) == "彼は本を<b>書</b>いた。")
  }

  @Test func retargetsWhenTheModelBoldsTheWrongWord() {
    #expect(
      BoldExample.retarget("了解しました。明日までに資料を<b>確認</b>します。", word: "了解", reading: "りょうかい")
        == "<b>了解</b>しました。明日までに資料を確認します。")
    #expect(
      BoldExample.retarget("課長に<b>伺って</b>ください。", word: "伺う", reading: "うかがう")
        == "課長に<b>伺って</b>ください。")
    #expect(BoldExample.retarget("<b>資料</b>を送ります。", word: "稟議", reading: "りんぎ") == nil)
  }

  @Test func leavesSentenceAloneWhenNothingMatches() {
    #expect(BoldExample.mark(in: "これはペンです。", candidates: ["稟議"]) == "これはペンです。")
  }

  @Test func entryExampleUsesTatoebaPair() throws {
    let e = try JSONDecoder().decode(
      DictionaryEntry.self,
      from: Data(
        entry(
          ["検討"], [("けんとう", ["*"])], pos: ["n", "vs"], glosses: ["consideration"],
          example: (form: "検討", ja: "その問題を検討しましょう。", en: "Let's examine the problem.")
        ).utf8))
    #expect(
      e.example(for: "検討") == .init(ja: "その問題を<b>検討</b>しましょう。", en: "Let's examine the problem."))
  }

  @Test func oldDictionaryWithoutExamplesStillDecodes() throws {
    let e = try JSONDecoder().decode(
      DictionaryEntry.self,
      from: Data(entry(["稟議"], [("りんぎ", ["*"])], pos: ["n"], glosses: ["circular"]).utf8))
    #expect(e.example(for: "稟議") == nil)
  }
}

/// 野 (の) must not be "exemplified" by 野球 (やきゅう): the bold has to be a word of its own.
@Suite struct WholeWordExampleTests {
  @Test func boldInsideACompoundIsRejected() {
    #expect(!BoldExample.isWholeWord("来週の<b>野</b>球大会に、社員が参加します。"))
    #expect(!BoldExample.isWholeWord("<b>野</b>原で休憩しました。"))
    #expect(!BoldExample.isWholeWord("<b>ソフト</b>ウェアを更新します。"))
    #expect(
      BoldExample.retarget("来週の<b>野</b>球大会に、社員が参加します。", word: "野", reading: "の") == nil)
  }

  @Test func standaloneWordsInflectionsAndNeighboursPass() {
    #expect(BoldExample.isWholeWord("<b>野</b>に咲く花を見ました。"))
    #expect(BoldExample.isWholeWord("課長に<b>伺い</b>ました。"))
    #expect(BoldExample.isWholeWord("<b>会議</b>資料を共有します。"))
    #expect(BoldExample.isWholeWord("<b>検討</b>会を開きます。"))
    #expect(BoldExample.isWholeWord("今日は<b>生物</b>の授業です。"))
    #expect(BoldExample.isWholeWord("太字なし。"))
  }

  @Test func aOneKanaReadingIsNotTheWord() {
    // The model bolded the particle の instead of 野 (read の): re-mark 野.
    #expect(
      BoldExample.retarget("野<b>の</b>花を会議室に飾りましょう。", word: "野", reading: "の")
        == "<b>野</b>の花を会議室に飾りましょう。")
    #expect(BoldExample.retarget("<b>の</b>んびりします。", word: "野", reading: "の") == nil)
    #expect(BoldExample.isTarget("なまもの", word: "生物", reading: "なまもの"))
  }

  @Test func remarksAStandaloneOccurrenceWhenTheFirstIsInACompound() {
    #expect(
      BoldExample.retarget("<b>野</b>球の後、野に出ました。", word: "野", reading: "の")
        == "野球の後、<b>野</b>に出ました。")
  }

  @MainActor
  @Test func aBadExampleSavedInHistoryIsNotReused() throws {
    let store = try makeStore(entries: [
      (1, true, entry(["野"], [("の", ["*"])], pos: ["n"], glosses: ["field"]))
    ])
    let settings = testSettings()
    settings.aiEnabled = true
    let app = AppState(settings: settings, store: store, historyURL: nil)
    let bad = Explanation(
      isWord: true, reason: "", dictionaryForm: "野", reading: "の", meaningEn: "field",
      hint: "", usage: "", scenarios: [],
      example: .init(ja: "来週の<b>野</b>球大会に参加します。", en: "baseball"),
      formalityLevel: .neutral, formalityNote: "")
    app.history.record(bad, aiExample: true, language: .english)
    let m = PanelModel(app: app)
    m.open(with: "野")
    #expect(!m.fromHistory)
    #expect(m.draft?.example.ja != bad.example.ja)
  }
}
