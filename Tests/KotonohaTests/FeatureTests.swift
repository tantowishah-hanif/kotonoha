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

@Suite struct DeckAndFieldTests {
  @Test func detectsWordAndReadingFields() {
    #expect(
      WordFields.detectWord(in: ["SentKanji", "VocabKanji", "VocabFurigana"]) == "VocabKanji")
    #expect(WordFields.detectWord(in: ["Front", "Back"]) == "Front")
    #expect(WordFields.detectWord(in: ["Japanese", "Reading", "Meaning"]) == "Japanese")
    #expect(WordFields.detectWord(in: ["Foo", "MyWordField"]) == "MyWordField")
    #expect(
      WordFields.detectReading(in: ["SentKanji", "VocabKanji", "VocabFurigana"]) == "VocabFurigana")
    #expect(WordFields.detectReading(in: ["Front", "Back"]) == nil)
  }

  @Test func overridesWinOverDetection() {
    let fields = WordFields.detect(
      noteTypes: ["Basic+": ["Front", "Back"], "jp.takoboto": ["Japanese", "Reading"]],
      overrides: ["Basic+": "Back"])
    #expect(fields.wordField == ["Basic+": "Back", "jp.takoboto": "Japanese"])
    #expect(fields.readingField == ["jp.takoboto": "Reading"])
  }

  @Test func cleansFieldValues() {
    #expect(KnownWordCleaner.word(from: "<b>稟議</b>") == "稟議")
    #expect(KnownWordCleaner.word(from: "稟議[りんぎ]") == "稟議")
    #expect(KnownWordCleaner.word(from: "稟議、禀議") == "稟議")
    #expect(KnownWordCleaner.word(from: "&nbsp;遷移 ") == "遷移")
    #expect(KnownWordCleaner.reading(from: "稟議[りんぎ]") == "りんぎ")
    #expect(KnownWordCleaner.reading(from: "せんい<br>Move to") == "せんい")
    #expect(KnownWordCleaner.reading(from: "アサイン") == "アサイン")
  }

  @Test func duplicateRules() {
    typealias Hit = AnkiClient.DuplicateHit
    #expect(PanelModel.duplicate(from: [], reading: "りんぎ") == .none)
    #expect(
      PanelModel.duplicate(from: [Hit(deck: "ログラス", reading: nil)], reading: "せんい")
        == .blocked(deck: "ログラス"))
    #expect(
      PanelModel.duplicate(from: [Hit(deck: "N3", reading: "セイブツ")], reading: "せいぶつ")
        == .blocked(deck: "N3"))
    #expect(
      PanelModel.duplicate(from: [Hit(deck: "N3", reading: "せいぶつ")], reading: "なまもの")
        == .otherReadings(["せいぶつ"]))
  }

  @MainActor @Test func defaultDecksFollowStudyProgress() {
    let settings = testSettings()
    let stats: [AnkiClient.DeckStats] = [
      .init(name: "Ankidrone", total: 10, started: 4),
      .init(name: "Ankidrone::1. JLPT Tango N5", total: 5, started: 0),
      .init(name: "Ankidrone::3. JLPT Tango N3", total: 3, started: 3),
      .init(name: "Ankidrone::5. JLPT Tango N1", total: 2, started: 0),
      .init(name: "ログラス", total: 9, started: 2),
    ]
    #expect(AppSettings.leafDecks(stats).map(\.name).contains("Ankidrone") == false)
    #expect(
      settings.resolvedCheckedDecks(stats) == [
        "Ankidrone::3. JLPT Tango N3", "ログラス", NoteType.deck,
      ])
    #expect(
      settings.resolvedKnownWordModes(stats)
        == [
          "Ankidrone::1. JLPT Tango N5": .all, "Ankidrone::3. JLPT Tango N3": .started,
          "ログラス": .started,
        ])
    settings.checkedDecks = ["ログラス"]
    #expect(settings.resolvedCheckedDecks(stats) == ["ログラス"])
  }

  @Test func knownWordsCacheExpiresAndFollowsDeckChoice() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "kb-known-\(UUID()).json")
    let source = KnownWordsCache.source(started: ["B", "A"], all: ["N5"])
    try KnownWordsCache(words: ["会議"], updated: .now, source: source).save(to: url)
    let cache = try #require(KnownWordsCache.load(from: url))
    #expect(cache.isFresh(for: KnownWordsCache.source(started: ["A", "B"], all: ["N5"])))
    #expect(!cache.isFresh(for: KnownWordsCache.source(started: ["A"], all: ["N5"])))
    #expect(!cache.isFresh(for: source, now: .now.addingTimeInterval(25 * 3600)))
  }

  @Test func libraryTextRoundTrips() {
    #expect(
      AnkiNote.plainText("to understand &lt;formally&gt; &amp; more")
        == "to understand <formally> & more")
    #expect(AnkiNote.plainText("ご依頼の件、<b>承知</b>しました。", keepBold: true) == "ご依頼の件、<b>承知</b>しました。")
    #expect(AnkiNote.exampleHTML("A & <b>B</b>") == "A &amp; <b>B</b>")
  }
}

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
    m.open(with: "ログラス")
    #expect(m.lookup == .notFound(word: "ログラス"))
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
    #expect(m.ai == .idle)  // not asked yet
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
