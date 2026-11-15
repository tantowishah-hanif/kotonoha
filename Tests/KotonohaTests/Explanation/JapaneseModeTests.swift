import AppKit
import Foundation
import Testing

@testable import Kotonoha

@MainActor
@Suite struct JapaneseModeTests {
  @Test func japaneseNeedsAI() throws {
    let app = try makeApp(ai: false)
    app.settings.explanationLanguage = .japanese
    #expect(app.settings.effectiveExplanationLanguage == .english)
    app.settings.aiEnabled = true
    #expect(app.settings.effectiveExplanationLanguage == .japanese)
  }

  @Test func promptAsksForAJapaneseDefinitionAndParsesIt() throws {
    let e = try JSONDecoder().decode(
      DictionaryEntry.self,
      from: Data(entry(["稟議"], [("りんぎ", ["*"])], pos: ["n"], glosses: ["circular"]).utf8))
    let input = ExplanationPrompt.enrichmentInput(
      word: "稟議", reading: "りんぎ", entry: e, language: .japanese)
    #expect(input.contains("MEANING:"))
    #expect(
      !ExplanationPrompt.enrichmentInput(word: "稟議", reading: "りんぎ", entry: e).contains("MEANING:"))
    let parsed = ExplanationPrompt.enrichment(
      fromStreamedText:
        "MEANING: 関係者に書類を回して承認を得ること。\nEXAMPLE: <b>稟議</b>を回す。\nTRANSLATION: Circulate it.\nHINT: 社内承認"
    )
    #expect(parsed.meaning == "関係者に書類を回して承認を得ること。")
    #expect(parsed.hint == "社内承認")
    #expect(ExplanationPrompt.fullSystem(language: .japanese).contains("natural Japanese"))
  }
}
