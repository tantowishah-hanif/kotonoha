import Foundation
import Testing

@testable import Kotonoha

/// Real dictionary file, real Anki (read-only) and real Claude Code.
/// Run with: KOTONOHA_LIVE=1 scripts/test.sh --filter Live
@Suite(
  .enabled(if: ProcessInfo.processInfo.environment["KOTONOHA_LIVE"] == "1"), .serialized,
  .timeLimit(.minutes(3)))
struct LiveTests {
  private static let words = ["検討させていただきます", "伺いました", "確認いたします", "共有", "稟議", "生物", "対応"]

  @Test func dictionaryLookupIsWellUnderOneSecond() throws {
    let store = try DictionaryStore()
    let lookup = WordLookup(store: store)
    var slowest = Duration.zero
    for text in Self.words {
      let start = ContinuousClock.now
      guard case .found(let matched, let entries) = lookup.lookUp(text) else {
        Issue.record("\(text) not found")
        continue
      }
      _ = entries[0].example(for: matched)
      slowest = max(slowest, .now - start)
    }
    print("LIVE slowest dictionary lookup: \(slowest)")
    #expect(slowest < .milliseconds(100))
  }

  /// Apple's on-device translation; reported as skipped until Japanese → English is downloaded.
  @Test(
    .enabled("Japanese → English is downloaded") {
      await Translators.system.status() == .installed
    })
  func sentenceTranslatesOnThisMac() async throws {
    let translator = Translators.system
    for sentence in ["ノートラスで成長させたい能力", "お客様のご要望を確認したうえで、対応方針を検討させていただきます。"] {
      let start = ContinuousClock.now
      let english = try await translator.translate(sentence)
      print("LIVE translation \(ContinuousClock.now - start): \(sentence) → \(english)")
      #expect(!english.isEmpty && english != sentence)
      #expect(ContinuousClock.now - start < .seconds(1))
    }
  }

  @Test func duplicateCheckAndKnownWordsAgainstRealAnki() async throws {
    let anki = AnkiClient()
    _ = try await anki.version()
    let start = ContinuousClock.now
    async let statsTask = anki.deckStats()
    async let fieldsTask = anki.noteTypeFields()
    let (stats, noteTypes) = try await (statsTask, fieldsTask)
    let fields = WordFields.detect(noteTypes: noteTypes, overrides: [:])
    print(
      "LIVE Anki context: \(stats.count) decks, \(noteTypes.count) note types in \(ContinuousClock.now - start)"
    )

    let checkStart = ContinuousClock.now
    let decks = AppSettings.leafDecks(stats).filter { $0.started > 0 }.map(\.name)
    let hits = try await anki.duplicates(of: "遷移", inDecks: decks, fields: fields)
    print("LIVE duplicate check for 遷移: \(hits) in \(ContinuousClock.now - checkStart)")
    #expect(ContinuousClock.now - checkStart < .milliseconds(500))
  }

  @Test func iPlusOneExampleStreamsQuickly() async throws {
    let store = try DictionaryStore()
    let client = ClaudeCodeClient(executable: try #require(await ClaudeCodeClient.locate()))
    let known = Set(KnownWordsCache.load()?.words ?? [])
    var times: [Double] = []
    for word in ["検討", "共有", "確認", "了解"] {
      guard case .found(_, let entries) = WordLookup(store: store).lookUp(word) else {
        Issue.record("\(word) not found in the dictionary")
        continue
      }
      let start = Date()
      var exampleAt: Double?
      var last = ExplanationPrompt.enrichment(fromStreamedText: "")
      for try await enrichment in client.enrich(
        word: word, reading: entries[0].reading(for: word), entry: entries[0], knownWords: known)
      {
        if exampleAt == nil, !enrichment.example.en.isEmpty {
          exampleAt = Date().timeIntervalSince(start)
        }
        last = enrichment
      }
      let example = exampleAt ?? Date().timeIntervalSince(start)
      times.append(example)
      print("LIVE i+1 \(word): example \(String(format: "%.1f", example))s → \(last.example.ja)")
      #expect(BoldExample.split(last.example.ja) != nil)
      #expect(!last.hint.isEmpty)
    }
    let sorted = times.sorted()
    try #require(sorted.isEmpty == false)
    print(
      "LIVE i+1 example times (known words: \(known.count)): median \(sorted[sorted.count / 2])s, max \(sorted.last ?? 0)s"
    )
  }

  @Test func extractsWordsFromWorkSentencesQuickly() throws {
    let extractor = WordExtractor(store: try DictionaryStore())
    for sentence in [
      "来週までに稟議を通す必要があります。",
      "お客様のご要望を確認したうえで、対応方針を検討させていただきます。",
      "新しい機能をリリースする前に、チームで仕様を共有しましょう。",
      "本日中にご対応いただけますと幸いです。",
    ] {
      let start = ContinuousClock.now
      let words = extractor.extract(sentence)
      let elapsed = ContinuousClock.now - start
      print(
        "LIVE extract (\(elapsed)): \(sentence) → \(words.map { "\($0.word)【\($0.reading)】" }.joined(separator: " "))"
      )
      #expect(elapsed < .milliseconds(200))
      #expect(!words.isEmpty)
    }
  }
}
