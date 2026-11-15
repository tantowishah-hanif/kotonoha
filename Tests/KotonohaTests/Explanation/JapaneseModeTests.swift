import AppKit
import Foundation
import Testing

@testable import Kotonoha

/// Japanese explanation mode: Japanese definitions from the local dictionary (Japanese Wiktionary), no
/// translations, and AI only for the i+1 example (plus a definition for words the dictionary lacks).
@MainActor
@Suite struct JapaneseModeTests {
  private static let ringiDefinition = "文書を回覧して関与者の承認を得、決定する方法。"

  private func app(ai: Bool = false, claude: ClaudeCodeClient? = nil, definitions: Bool = true)
    throws -> AppState
  {
    let store = try makeStore(
      entries: [
        (1, false, entry(["稟議"], [("りんぎ", ["*"])], pos: ["n"], glosses: ["circular"])),
        (2, true, entry(["確認"], [("かくにん", ["*"])], pos: ["n", "vs"], glosses: ["confirmation"])),
        (
          3, true,
          entry(
            ["検討"], [("けんとう", ["*"])], pos: ["n", "vs"], glosses: ["consideration"],
            example: (form: "検討", ja: "その問題を検討しましょう。", en: "Let's examine the problem."))
        ),
      ],
      definitions: definitions
        ? [1: [Self.ringiDefinition, "第二の意味。"], 3: ["よく調べて考えること。"]] : [:])
    let settings = testSettings()
    settings.aiEnabled = ai
    settings.keepHistory = false
    settings.explanationLanguage = .japanese
    let app = AppState(settings: settings, store: store, historyURL: nil)
    app.claude = claude
    return app
  }

  /// A stand-in `claude` that answers once with `reply`.
  private func fakeClaude(reply: String) throws -> ClaudeCodeClient {
    let dir = FileManager.default.temporaryDirectory.appending(path: "kb-fake-\(UUID())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let result = String(
      decoding: try JSONSerialization.data(withJSONObject: [
        "type": "result", "is_error": false, "result": reply,
      ]), as: UTF8.self)
    let script = dir.appending(path: "claude")
    try "#!/bin/sh\nprintf '%s\\n' '\(result)'\n".write(
      to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    return ClaudeCodeClient(executable: script)
  }

  @Test func japaneseMeaningComesFromTheDictionaryWithoutAI() throws {
    let m = PanelModel(app: try app())
    m.open(with: "稟議")
    #expect(m.draft?.meaningEn == "\(Self.ringiDefinition)／第二の意味。")
    #expect(m.showsEnglishMeaningFallback == false)
    #expect(m.ai == .idle)
  }

  @Test func wordWithoutAJapaneseDefinitionShowsEnglishMarkedAsSuch() throws {
    let m = PanelModel(app: try app())
    m.open(with: "確認")
    #expect(m.draft?.meaningEn == "confirmation")
    #expect(m.showsEnglishMeaningFallback)
  }

  @Test func examplesHaveNoTranslationInJapanese() throws {
    let m = PanelModel(app: try app())
    m.open(with: "検討")
    #expect(m.draft?.example.ja == "その問題を<b>検討</b>しましょう。")
    #expect(m.draft?.example.en == "")
  }

  @Test func aiWritesOnlyTheExampleWhenTheDictionaryHasTheMeaning() async throws {
    let claude = try fakeClaude(reply: "EXAMPLE: 来週までに<b>稟議</b>を回します。\nHINT: 社内の書面承認")
    let m = PanelModel(app: try app(ai: true, claude: claude))
    m.open(with: "稟議")
    #expect(await eventually(timeout: .seconds(5)) { m.ai == .done })
    #expect(m.exampleSource == .ai)
    #expect(m.draft?.example.ja == "来週までに<b>稟議</b>を回します。")
    #expect(m.draft?.example.en == "")
    #expect(m.draft?.hint == "社内の書面承認")
    #expect(m.draft?.meaningEn.hasPrefix(Self.ringiDefinition) == true)
  }

  @Test func aiWritesTheMeaningForAWordWithoutOne() async throws {
    let claude = try fakeClaude(
      reply: "MEANING: 確かにそうだと認めること。\nEXAMPLE: 内容を<b>確認</b>します。\nHINT: 確かめる")
    let m = PanelModel(app: try app(ai: true, claude: claude))
    m.open(with: "確認")
    #expect(await eventually(timeout: .seconds(5)) { m.ai == .done })
    #expect(m.draft?.meaningEn == "確かにそうだと認めること。")
    #expect(m.showsEnglishMeaningFallback == false)
  }

  @Test func promptAsksForAMeaningOnlyWhenNeededAndNeverForATranslation() throws {
    let e = try JSONDecoder().decode(
      DictionaryEntry.self,
      from: Data(entry(["稟議"], [("りんぎ", ["*"])], pos: ["n"], glosses: ["circular"]).utf8))
    let withDefinition = ExplanationPrompt.enrichmentInput(
      word: "稟議", reading: "りんぎ", entry: e, language: .japanese)
    #expect(withDefinition.contains("MEANING:") == false)
    #expect(withDefinition.contains("TRANSLATION:") == false)
    let without = ExplanationPrompt.enrichmentInput(
      word: "稟議", reading: "りんぎ", entry: e, language: .japanese, needsMeaning: true)
    #expect(without.contains("MEANING:"))
    #expect(
      ExplanationPrompt.enrichmentInput(word: "稟議", reading: "りんぎ", entry: e).contains(
        "TRANSLATION:"))
    #expect(ExplanationPrompt.fullSystem(language: .japanese).contains("Leave example.en empty"))
  }

  @Test(arguments: [
    ("EXAMPLE: <b>稟議</b>を回", false, false),
    ("EXAMPLE: <b>稟議</b>を回す。\n", false, true),
    ("EXAMPLE: <b>稟議</b>を回す。\nHINT: 社", false, true),
    ("EXAMPLE: <b>稟議</b>を回す。", true, true),
  ])
  func exampleIsCompleteOnceItsLineEnds(text: String, final: Bool, complete: Bool) {
    #expect(
      ExplanationPrompt.enrichment(fromStreamedText: text, complete: final).exampleComplete
        == complete)
  }

  @Test func cardBadgeIsJapaneseInJapaneseMode() {
    let explanation = Explanation(
      isWord: true, reason: "", dictionaryForm: "伺う", reading: "うかがう", meaningEn: "聞く。",
      hint: "", usage: "", scenarios: [], example: .init(ja: "", en: ""), formalityLevel: .humble,
      formalityNote: "")
    let directions = CardDirections(jpToEn: true, enToJp: false)
    #expect(AnkiNote.fields(for: explanation, directions: directions)["FormalityLevel"] == "Humble")
    #expect(
      AnkiNote.fields(for: explanation, directions: directions, language: .japanese)[
        "FormalityLevel"]
        == "謙譲")
  }

  @Test func sentenceWordsAndPreviewUseJapaneseDefinitions() throws {
    let m = PanelModel(app: try app())
    m.open(with: "稟議と検討が必要です。")
    let candidates = try #require({ if case .sentence(let c, _) = m.lookup { c } else { nil } }())
    #expect(candidates.first?.meaning == Self.ringiDefinition)
    #expect(m.wordPreview?.meanings == [Self.ringiDefinition, "第二の意味。"])
  }

  @Test func missingJapaneseDefinitionsAreReported() throws {
    let old = try app(definitions: false)
    old.checkDefinitions()
    #expect(old.setup.dictionary != nil)
    old.settings.explanationLanguage = .english
    old.checkDefinitions()
    #expect(old.setup.dictionary == nil)
    let current = try app()
    current.checkDefinitions()
    #expect(current.setup.dictionary == nil)
  }
}
