import Foundation
import Testing

@testable import Kotonoha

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
    // A saved choice without Kotonoha's own deck (renamed, or chosen before it existed) still checks it:
    // otherwise the same word could be added twice.
    settings.checkedDecks = ["ログラス"]
    #expect(settings.resolvedCheckedDecks(stats) == ["ログラス", NoteType.deck])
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
