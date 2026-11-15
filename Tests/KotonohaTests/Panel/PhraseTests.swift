import AppKit
import Foundation
import Testing

@testable import Kotonoha

@MainActor
@Suite struct PhraseTests {
  private func model(ai: Bool = false) throws -> PanelModel {
    let store = try makeStore(entries: [
      (1, true, entry(["成長"], [("せいちょう", ["*"])], pos: ["n", "vs"], glosses: ["growth"])),
      (2, true, entry(["能力"], [("のうりょく", ["*"])], pos: ["n"], glosses: ["ability"])),
      (3, true, entry([], [("ログ", ["*"])], pos: ["n"], glosses: ["log"])),
      (4, true, entry(["学習"], [("がくしゅう", ["*"])], pos: ["n", "vs"], glosses: ["study"])),
    ])
    let settings = testSettings()
    settings.aiEnabled = ai
    return PanelModel(app: AppState(settings: settings, store: store, historyURL: nil))
  }

  private func phraseWords(_ m: PanelModel) -> (words: [String], phrase: String?)? {
    guard case .sentence(let candidates, let phrase) = m.lookup else { return nil }
    return (candidates.map(\.word), phrase)
  }

  @Test func phraseOfSeveralWordsIsBrokenUp() throws {
    let m = try model()
    m.open(with: "成長させたい能力")
    let result = try #require(phraseWords(m), "expected the word list, got \(m.lookup)")
    #expect(result.words == ["成長", "能力"])
    #expect(result.phrase == "成長させたい能力")
  }

  @Test func katakanaNameIsNotChoppedIntoFragments() throws {
    let m = try model()
    m.open(with: "ログラスで成長させたい能力")
    #expect(try #require(phraseWords(m)).words == ["成長", "能力"])  // no ログ from ログラス
    m.open(with: "ログラス")
    #expect(m.lookup == .notFound(word: "ログラス"))
  }

  @Test func savedAskAIResultWinsOverBreakingUp() throws {
    let m = try model(ai: true)
    let saved = Explanation(
      isWord: true, reason: "", dictionaryForm: "未学習", reading: "みがくしゅう",
      meaningEn: "not yet learned",
      hint: "", usage: "", scenarios: [],
      example: .init(ja: "<b>未学習</b>の分野。", en: "An unstudied field."),
      formalityLevel: .neutral, formalityNote: "")
    m.app.history.record(saved, aiExample: true, language: .english)
    m.open(with: "未学習")
    #expect(m.lookup == .notFound(word: "未学習"))
    #expect(m.draft?.meaningEn == "not yet learned")
  }

  @Test func aSentenceLikePhraseIsNeverSentToAIWhole() throws {
    let m = try model(ai: true)
    m.open(with: "ログラスで成長させたい能力")
    #expect(!m.canAskAI)
    m.askAIAnyway()  // even if called directly
    #expect(m.ai == .idle)
    guard case .sentence = m.lookup else {
      Issue.record("expected the word list to stay, got \(m.lookup)")
      return
    }
  }

  @Test func aSingleUnknownWordOrCompoundCanBeAsked() throws {
    let m = try model(ai: true)
    m.open(with: "ログラス")
    #expect(m.canAskAI)
    m.open(with: "未学習")  // a kanji compound: its part 学習 is listed, but it is one word
    #expect(m.canAskAI)
    m.askAIAnyway()
    #expect(m.lookup == .notFound(word: "未学習"))
    guard case .failed = m.ai else {  // no Claude Code in tests: the attempt fails, but it was made
      Issue.record("expected an AI attempt, got \(m.ai)")
      return
    }
  }

}
