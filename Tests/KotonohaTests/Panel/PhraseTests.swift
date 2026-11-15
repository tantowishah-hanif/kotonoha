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
      (5, true, entry([], [("ラス", ["*"])], pos: ["n"], glosses: ["lath"])),
      (6, true, entry([], [("デモ", ["*"])], pos: ["n"], glosses: ["demonstration"])),
      (7, true, entry([], [("テナント", ["*"])], pos: ["n"], glosses: ["tenant"])),
      (8, true, entry(["削除"], [("さくじょ", ["*"])], pos: ["n", "vs"], glosses: ["deletion"])),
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
    // No ログ or ラス from ログラス: it is listed whole, as not in the dictionary.
    #expect(try #require(phraseWords(m)).words == ["ログラス", "成長", "能力"])
    m.open(with: "ログラス")
    #expect(m.lookup == .notFound(word: "ログラス"))
  }

  @Test(arguments: [
    ("削除デモテナント", ["削除", "デモテナント"], [true, false]),
    ("デモテナントの削除", ["デモテナント", "削除"], [false, true]),
    ("テナントの削除", ["テナント", "削除"], [true, true]),
  ])
  func katakanaCompoundNotInTheDictionaryIsListedWhole(
    text: String, words: [String], inDictionary: [Bool]
  ) throws {
    let m = try model()
    m.open(with: text)
    let candidates = try #require(
      { if case .sentence(let c, _) = m.lookup { c } else { nil } }(), "got \(m.lookup)")
    #expect(candidates.map(\.word) == words)
    #expect(candidates.map(\.inDictionary) == inDictionary)
  }

  @Test func unknownKatakanaAloneIsNotFoundNotAListOfItself() throws {
    let m = try model(ai: true)
    m.open(with: "デモテナント")
    #expect(m.lookup == .notFound(word: "デモテナント"))
    #expect(m.canAskAI)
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
    // A saved Ask-AI result can be asked again (there's no Ask AI button while it is shown).
    #expect(m.canRegenerate)
    m.regenerate()
    #expect(m.draft == nil)
    #expect(m.ai != .idle)  // asked (no Claude Code in tests, so it fails)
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
