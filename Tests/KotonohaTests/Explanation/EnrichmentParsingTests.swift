import Foundation
import Testing

@testable import Kotonoha

@Suite struct EnrichmentParsingTests {
  private let reply = """
    EXAMPLE: 来週までに<b>稟議</b>を回してください。
    TRANSLATION: Please circulate the approval request by next week.
    HINT: formal written internal approval
    """

  @Test func parsesCompleteReply() {
    let enrichment = ExplanationPrompt.enrichment(fromStreamedText: reply)
    #expect(enrichment.example.ja == "来週までに<b>稟議</b>を回してください。")
    #expect(enrichment.example.en == "Please circulate the approval request by next week.")
    #expect(enrichment.hint == "formal written internal approval")
  }

  @Test func parsesPartialReplyAsItStreams() {
    let partial = ExplanationPrompt.enrichment(fromStreamedText: "EXAMPLE: 来週までに<b>稟議</b>を\nTRANS")
    #expect(partial.example.ja == "来週までに<b>稟議</b>を")
    #expect(partial.example.en.isEmpty)
  }

  @Test func acceptsMissingExampleLabel() {
    let enrichment = ExplanationPrompt.enrichment(
      fromStreamedText: "<b>検討</b>の結果、見直します。\n\nTRANSLATION: We'll revise it.\nHINT: examine")
    #expect(enrichment.example.ja == "<b>検討</b>の結果、見直します。")
    #expect(enrichment.example.en == "We'll revise it.")
  }

  @Test func keepsOnlyTheFirstBoldSpan() {
    let enrichment = ExplanationPrompt.enrichment(
      fromStreamedText: "EXAMPLE: わからない<b>点</b>は、課長に<b>伺って</b>ください。")
    #expect(enrichment.example.ja == "わからない<b>点</b>は、課長に伺ってください。")
    #expect(BoldExample.split(enrichment.example.ja) != nil)
  }

  @Test func readsStreamEvents() throws {
    let delta =
      #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"EXAMPLE: "}}}"#
    #expect(try ClaudeCodeClient.streamEvent(delta) == .text("EXAMPLE: "))
    let thinking =
      #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"x"}}}"#
    #expect(try ClaudeCodeClient.streamEvent(thinking) == .other)
    #expect(
      try ClaudeCodeClient.streamEvent(#"{"type":"result","is_error":false,"result":"HINT: x"}"#)
        == .final("HINT: x"))
    #expect(throws: ClaudeCodeClient.Failure.failed("Not logged in")) {
      try ClaudeCodeClient.streamEvent(
        #"{"type":"result","is_error":true,"result":"Not logged in"}"#)
    }
  }

  @Test func sendsOnlyTheDictionaryEntryAndKnownWords() throws {
    let e = try JSONDecoder().decode(
      DictionaryEntry.self,
      from: Data(entry(["稟議"], [("りんぎ", ["*"])], pos: ["n", "vs"], glosses: ["circular"]).utf8))
    let input = ExplanationPrompt.enrichmentInput(word: "稟議", reading: "りんぎ", entry: e)
    #expect(input.hasPrefix("Word: 稟議\nReading: りんぎ\nSenses:\n1. (n,vs) circular\n"))
    let system = ExplanationPrompt.iPlusOneSystem(knownWords: ["会議", "資料", "確認"])
    #expect(system.contains("会議、確認、資料"))  // sorted: stable, so it caches across calls
    #expect(ExplanationPrompt.iPlusOneSystem(knownWords: []).contains("no list available"))
  }
}
