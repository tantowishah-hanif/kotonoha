import AppKit
import Foundation
import Testing

@testable import Kotonoha

/// Japanese explanation mode: Japanese definitions from the local dictionary (Japanese Wiktionary), no
/// example translation in the panel (the card keeps it, hidden), an English Hint for the EN→JP card, and AI
/// only for the i+1 example (plus a definition for words the dictionary lacks).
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

  @Test func panelHidesTheTranslationButTheCardKeepsIt() throws {
    let m = PanelModel(app: try app())
    m.open(with: "検討")
    #expect(m.draft?.example.ja == "その問題を<b>検討</b>しましょう。")
    #expect(m.hidesExampleTranslation)
    let draft = try #require(m.draft)
    let fields = AnkiNote.fields(
      for: draft, directions: CardDirections(jpToEn: true, enToJp: false), language: .japanese)
    #expect(
      fields["ExampleEN"] == "Let's examine the problem.")
    let english = PanelModel(app: try app())
    english.app.settings.explanationLanguage = .english
    english.open(with: "検討")
    #expect(english.hidesExampleTranslation == false)
  }

  @Test func aiWritesOnlyTheExampleWhenTheDictionaryHasTheMeaning() async throws {
    let claude = try fakeClaude(
      reply:
        "EXAMPLE: 来週までに<b>稟議</b>を回します。\nTRANSLATION: I will circulate it by next week.\nHINT: formal written approval"
    )
    let m = PanelModel(app: try app(ai: true, claude: claude))
    m.open(with: "稟議")
    #expect(await eventually(timeout: .seconds(5)) { m.ai == .done })
    #expect(m.exampleSource == .ai)
    #expect(m.draft?.example.ja == "来週までに<b>稟議</b>を回します。")
    #expect(m.draft?.example.en == "I will circulate it by next week.")  // for the card's hidden translation
    #expect(m.draft?.hint == "formal written approval")  // the EN→JP card's English side
    #expect(m.draft?.meaningEn.hasPrefix(Self.ringiDefinition) == true)
  }

  @Test func aiWritesTheMeaningForAWordWithoutOne() async throws {
    let claude = try fakeClaude(
      reply:
        "MEANING: 確かにそうだと認めること。\nEXAMPLE: 内容を<b>確認</b>します。\nTRANSLATION: I will check it.\nHINT: verify"
    )
    let m = PanelModel(app: try app(ai: true, claude: claude))
    m.open(with: "確認")
    #expect(await eventually(timeout: .seconds(5)) { m.ai == .done })
    #expect(m.draft?.meaningEn == "確かにそうだと認めること。")
    #expect(m.showsEnglishMeaningFallback == false)
  }

  @Test func promptAsksForAMeaningOnlyWhenNeededAndAlwaysForAnEnglishTranslationAndHint() throws {
    let e = try JSONDecoder().decode(
      DictionaryEntry.self,
      from: Data(entry(["稟議"], [("りんぎ", ["*"])], pos: ["n"], glosses: ["circular"]).utf8))
    let withDefinition = ExplanationPrompt.enrichmentInput(word: "稟議", reading: "りんぎ", entry: e)
    #expect(withDefinition.contains("MEANING:") == false)
    #expect(withDefinition.contains("TRANSLATION: its English translation"))
    #expect(withDefinition.contains("HINT: 2-5 English words"))
    let without = ExplanationPrompt.enrichmentInput(
      word: "稟議", reading: "りんぎ", entry: e, needsMeaning: true)
    #expect(without.contains("MEANING:"))
    #expect(without.contains("TRANSLATION:"))
    #expect(
      ExplanationPrompt.fullSystem(language: .japanese).contains(
        "Keep hint and example.en in English"))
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
