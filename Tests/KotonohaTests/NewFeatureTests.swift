import AppKit
import Foundation
import Testing

@testable import Kotonoha

@MainActor
private func makeApp(ai: Bool = false, keepHistory: Bool = true) throws -> AppState {
  let store = try makeStore(
    entries: [
      (
        1, true,
        entry(
          ["検討"], [("けんとう", ["*"])], pos: ["n", "vs"], glosses: ["consideration"],
          example: (form: "検討", ja: "その問題を検討しましょう。", en: "Let's examine the problem."))
      ),
      (2, false, entry(["稟議"], [("りんぎ", ["*"])], pos: ["n"], glosses: ["circular"])),
      (3, true, entry(["確認"], [("かくにん", ["*"])], pos: ["n", "vs"], glosses: ["confirmation"])),
      (4, true, entry(["必要"], [("ひつよう", ["*"])], pos: ["adj-na", "n"], glosses: ["necessary"])),
      (5, true, entry([], [("ソフトウェアエンジニア", ["*"])], pos: ["n"], glosses: ["software engineer"])),
      (6, true, entry([], [("の", ["*"])], pos: ["prt"], glosses: ["of"])),
      (7, true, entry([], [("する", ["*"])], pos: ["vs-i"], glosses: ["to do"])),
    ], names: [:])
  let settings = testSettings()
  settings.aiEnabled = ai
  settings.keepHistory = keepHistory
  return AppState(settings: settings, store: store, historyURL: nil)
}

private let aiExplanation = Explanation(
  isWord: true, reason: "", dictionaryForm: "検討", reading: "けんとう", meaningEn: "consideration",
  hint: "examine before deciding", usage: "", scenarios: [],
  example: .init(ja: "来週、仕様を<b>検討</b>します。", en: "We'll examine the spec next week."),
  formalityLevel: .neutral, formalityNote: "")

@MainActor
@Suite struct HistoryTests {
  @Test func recordsFindsAndMovesToTop() {
    let history = HistoryStore(url: nil)
    history.record(aiExplanation, aiExample: true, language: .english)
    var other = aiExplanation
    other.dictionaryForm = "確認"
    other.reading = "かくにん"
    history.record(other, aiExample: false, language: .english)
    #expect(history.entries.map(\.word) == ["確認", "検討"])
    history.record(aiExplanation, aiExample: true, language: .english)
    #expect(history.entries.map(\.word) == ["検討", "確認"])
    #expect(history.entries[0].lookups == 2)
    #expect(history.find(word: "検討", reading: "けんとう", language: .english) != nil)
    #expect(history.find(word: "検討", reading: "けんとう", language: .japanese) == nil)
  }

  @Test func aiExampleIsNeverReplacedByADictionaryOne() {
    let history = HistoryStore(url: nil)
    history.record(aiExplanation, aiExample: true, language: .english)
    var plain = aiExplanation
    plain.example = .init(ja: "その問題を<b>検討</b>しましょう。", en: "Let's examine the problem.")
    history.record(plain, aiExample: false, language: .english)
    #expect(history.entries[0].aiExample)
    #expect(history.entries[0].explanation.example == aiExplanation.example)
  }

  @Test func persistsSearchesAndClears() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "kb-history-\(UUID()).json")
    let history = HistoryStore(url: url)
    history.record(aiExplanation, aiExample: true, language: .english)
    history.flush()
    let reloaded = HistoryStore(url: url)
    #expect(reloaded.entries.map(\.word) == ["検討"])
    #expect(reloaded.search("consid").count == 1)
    #expect(reloaded.search("けんとう").count == 1)
    #expect(reloaded.search("zzz").isEmpty)
    reloaded.clear()
    reloaded.flush()
    #expect(HistoryStore(url: url).entries.isEmpty)
  }

  @Test func reopeningAWordUsesHistoryWithoutClaude() throws {
    let app = try makeApp(ai: true)
    app.history.record(aiExplanation, aiExample: true, language: .english)
    let m = PanelModel(app: app)
    m.open(with: "検討")
    #expect(m.fromHistory)
    #expect(m.exampleSource == .ai)
    #expect(m.draft?.example == aiExplanation.example)
    #expect(m.ai == .idle)  // no Claude Code in tests: a call would have failed
  }

  @Test func lookupsAreRecordedButNotHalfTypedOrExtractedOnes() async throws {
    let app = try makeApp()
    let m = PanelModel(app: app)
    m.open(with: "稟議")
    #expect(await eventually { app.history.entries.map(\.word) == ["稟議"] })

    m.copiedText = "検討"
    m.textChanged()
    try await Task.sleep(for: PanelModel.typingDelay + .milliseconds(100))
    #expect(app.history.entries.count == 1)  // typed, not yet settled
    #expect(await eventually { app.history.entries.map(\.word) == ["検討", "稟議"] })

    let extracted = PanelModel(app: app, origin: .extraction)
    extracted.open(with: "確認")
    try await Task.sleep(for: .milliseconds(50))
    #expect(!app.history.entries.contains { $0.word == "確認" })
  }

  @Test func keepHistoryOffRecordsNothing() async throws {
    let app = try makeApp(keepHistory: false)
    PanelModel(app: app).open(with: "稟議")
    try await Task.sleep(for: .milliseconds(50))
    #expect(app.history.entries.isEmpty)
  }
}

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

@MainActor
@Suite struct ExtractionTests {
  @Test func sentenceOpensTheExtractionList() throws {
    let app = try makeApp()
    let m = PanelModel(app: app)
    m.open(with: "稟議の確認が必要です。")
    guard case .sentence(let candidates, _) = m.lookup else {
      Issue.record("expected a sentence, got \(m.lookup)")
      return
    }
    #expect(candidates.map(\.word) == ["稟議", "確認", "必要"])  // の and する-like grammar skipped
    #expect(try #require(m.metrics.lookup) < .milliseconds(200))
    #expect(app.history.entries.isEmpty)  // sentences are never saved
  }

  @Test func defaultSelectionSkipsKnownAndInAnkiAndIsCapped() {
    let words = ["一", "二", "三", "四", "五", "六", "七"].map {
      WordExtractor.Candidate(surface: $0, word: $0, reading: $0, meaning: "")
    }
    let status: [String: PanelModel.CandidateStatus] = [
      words[0].id: .inAnki(deck: "N3"), words[1].id: .known,
    ]
    let selected = PanelModel.defaultSelection(words, status: status, known: [])
    #expect(!selected.contains(words[0].id) && !selected.contains(words[1].id))
    #expect(selected.count == PanelModel.maxWordsToOpen)
  }

  @Test func selectionIsLimited() throws {
    let m = PanelModel(app: try makeApp())
    m.open(with: "稟議の確認が必要です。")
    for id in m.selectedCandidates { _ = id }
    guard case .sentence(let candidates, _) = m.lookup else { return }
    m.selectedCandidates = Set(["a", "b", "c", "d", "e"])
    m.toggle(candidates[0])
    #expect(m.selectedCandidates.count == PanelModel.maxWordsToOpen)  // full: no sixth
  }

  @Test func tooLongOrEnglishSentencesAreBlocked() throws {
    let m = PanelModel(app: try makeApp())
    m.open(with: String(repeating: "稟議の確認が必要です。", count: 40))
    guard case .blocked = m.lookup else {
      Issue.record("expected blocked for a very long text, got \(m.lookup)")
      return
    }
    m.open(with: "Please check the approval request.")
    #expect(m.lookup == .blocked(tr("Japanese words only.")))
  }
}

@MainActor
@Suite struct LocalizationTests {
  @Test func translatesAndFormats() {
    #expect(L10n.translate("Add to Anki", japanese: true) == "Anki に追加")
    #expect(L10n.translate("Already in %@", japanese: true, ["ログラス"]) == "ログラス に追加済み")
    #expect(L10n.translate("Open %d", japanese: true, [3]) == "3 語を開く")
    #expect(L10n.translate("Add to Anki", japanese: false) == "Add to Anki")
    #expect(L10n.translate("Open %d", japanese: false, [3]) == "Open 3")
    #expect(L10n.isJapanese(.japanese) && !L10n.isJapanese(.english))
  }

  /// Every `tr("…")` string in the app has a Japanese translation, so no English slips into the Japanese UI.
  @Test func everyInterfaceStringIsTranslated() throws {
    let sources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appending(path: "Sources/Kotonoha")
    let regex = try NSRegularExpression(pattern: #"tr\(\s*"((?:[^"\\]|\\.)*)""#)
    let files = try #require(
      FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
    )
    .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
    #expect(files.count > 10, "no sources found under \(sources.path)")
    var missing: [String] = []
    for file in files {
      let text = try String(contentsOf: file, encoding: .utf8)
      for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
        let key = String(text[try #require(Range(match.range(at: 1), in: text))])
          .replacingOccurrences(
            of: "\\\"", with: "\"")
        if L10n.ja[key] == nil { missing.append(key) }
      }
    }
    #expect(missing.isEmpty, "untranslated: \(missing)")
  }
}

@MainActor
@Suite struct HideTranslationTests {
  @Test func offByDefaultAndPersisted() {
    let defaults = UserDefaults(suiteName: "kb-test-\(UUID())")!
    #expect(AppSettings(defaults: defaults).hideTranslation == false)
    AppSettings(defaults: defaults).hideTranslation = true
    #expect(AppSettings(defaults: defaults).hideTranslation == true)
  }

  @Test func hiddenUntilRevealedAndHiddenAgainForTheNextWord() throws {
    let app = try makeApp()
    let m = PanelModel(app: app)
    m.open(with: "検討")
    #expect(m.showsTranslation)  // setting off: shown as before
    app.settings.hideTranslation = true
    #expect(!m.showsTranslation)
    m.translationRevealed = true
    #expect(m.showsTranslation)
    m.open(with: "稟議")
    #expect(!m.showsTranslation)  // each lookup starts hidden
  }
}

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
    var saved = Explanation(
      isWord: true, reason: "", dictionaryForm: "未学習", reading: "みがくしゅう",
      meaningEn: "not yet learned",
      hint: "", usage: "", scenarios: [],
      example: .init(ja: "<b>未学習</b>の分野。", en: "An unstudied field."),
      formalityLevel: .neutral, formalityNote: "")
    m.app.history.record(saved, aiExample: true, language: .english)
    m.open(with: "未学習")
    #expect(m.lookup == .notFound(word: "未学習"))
    #expect(m.draft?.meaningEn == "not yet learned")
    saved.reading = ""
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

/// Records every text it is asked to translate; status and result are configurable.
private actor RecordingTranslator: SentenceTranslator {
  var availability: TranslatorStatus
  var delay: Duration
  var fails: Bool
  private(set) var requests: [String] = []

  init(availability: TranslatorStatus = .installed, delay: Duration = .zero, fails: Bool = false) {
    self.availability = availability
    self.delay = delay
    self.fails = fails
  }

  func setAvailability(_ status: TranslatorStatus) { availability = status }
  func status() async -> TranslatorStatus { availability }

  func translate(_ text: String) async throws -> String {
    requests.append(text)
    if delay > .zero { try? await Task.sleep(for: delay) }
    if fails { throw CancellationError() }
    return "EN: \(text)"
  }
}

@MainActor
@Suite struct SentenceTranslationTests {
  private func model(_ translator: RecordingTranslator, hide: Bool = false) throws -> PanelModel {
    let store = try makeStore(entries: [
      (1, true, entry(["成長"], [("せいちょう", ["*"])], pos: ["n", "vs"], glosses: ["growth"])),
      (2, true, entry(["能力"], [("のうりょく", ["*"])], pos: ["n"], glosses: ["ability"])),
      (3, true, entry(["検討"], [("けんとう", ["*"])], pos: ["n", "vs"], glosses: ["consideration"])),
    ])
    let settings = testSettings()
    settings.hideTranslation = hide
    return PanelModel(
      app: AppState(settings: settings, store: store, historyURL: nil, translator: translator))
  }

  @Test func aPhraseIsTranslatedNextToItsWords() async throws {
    let translator = RecordingTranslator()
    let m = try model(translator)
    m.open(with: "ログラスで成長させたい能力")
    #expect(await eventually { m.sentenceTranslation == .done("EN: ログラスで成長させたい能力") })
    guard case .sentence(let candidates, _) = m.lookup else {
      Issue.record("expected the word list, got \(m.lookup)")
      return
    }
    #expect(candidates.map(\.word) == ["成長", "能力"])
    #expect(m.metrics.translation != nil)
  }

  @Test func aFullSentenceIsTranslatedAndNeverSaved() async throws {
    let translator = RecordingTranslator()
    let m = try model(translator)
    let sentence = "来週、能力の成長について検討しましょう。"
    m.open(with: sentence)
    #expect(await eventually { m.sentenceTranslation == .done("EN: \(sentence)") })
    #expect(m.app.history.entries.isEmpty)
    #expect(m.ai == .idle)
  }

  @Test func aDictionaryWordIsNotTranslated() async throws {
    let translator = RecordingTranslator()
    let m = try model(translator)
    m.open(with: "検討")
    try await Task.sleep(for: .milliseconds(100))
    #expect(m.sentenceTranslation == .idle)
    #expect(await translator.requests.isEmpty)
  }

  @Test func missingLanguagePackAsksForDownloadThenTranslates() async throws {
    let translator = RecordingTranslator(availability: .needsDownload)
    let m = try model(translator)
    m.open(with: "成長させたい能力")
    #expect(await eventually { m.sentenceTranslation == .needsDownload(waiting: false) })
    #expect(await translator.requests.isEmpty)
    await translator.setAvailability(.installed)
    // As after "Download Languages…" (without opening System Settings in a test): re-check finds it.
    m.open(with: "成長させたい能力")
    #expect(await eventually { m.sentenceTranslation == .done("EN: 成長させたい能力") })
  }

  @Test func unsupportedAndFailureKeepTheWordList() async throws {
    for translator in [
      RecordingTranslator(availability: .unsupported), RecordingTranslator(fails: true),
    ] {
      let m = try model(translator)
      m.open(with: "成長させたい能力")
      #expect(
        await eventually {
          if case .unavailable = m.sentenceTranslation { true } else { false }
        })
      guard case .sentence(let candidates, _) = m.lookup else {
        Issue.record("expected the word list, got \(m.lookup)")
        continue
      }
      #expect(!candidates.isEmpty)
    }
  }

  @Test func editingTheTextDropsAStaleTranslation() async throws {
    let translator = RecordingTranslator(delay: .milliseconds(300))
    let m = try model(translator)
    m.open(with: "成長させたい能力")
    #expect(await eventually { m.sentenceTranslation == .running })
    m.open(with: "検討")
    try await Task.sleep(for: .milliseconds(500))
    #expect(m.sentenceTranslation == .idle)
  }

  @Test func hideTranslationHidesItUntilRevealed() async throws {
    let m = try model(RecordingTranslator(), hide: true)
    m.open(with: "成長させたい能力")
    #expect(await eventually { if case .done = m.sentenceTranslation { true } else { false } })
    #expect(!m.showsTranslation)
    m.translationRevealed = true
    #expect(m.showsTranslation)
  }
}

@Suite struct LoginItemTests {
  private let installed = "/Users/me/Applications/Kotonoha.app"

  @Test func turnsOnOnceForAnInstalledApp() {
    #expect(LoginItem.shouldEnableOnLaunch(configured: false, isE2E: false, bundlePath: installed))
    #expect(
      LoginItem.shouldEnableOnLaunch(
        configured: false, isE2E: false, bundlePath: "/Applications/Kotonoha.app"))
  }

  @Test func neverAgainAfterTheUserChose() {
    #expect(!LoginItem.shouldEnableOnLaunch(configured: true, isE2E: false, bundlePath: installed))
  }

  @Test func neverForTestRunsOrBuildCopies() {
    #expect(!LoginItem.shouldEnableOnLaunch(configured: false, isE2E: true, bundlePath: installed))
    for path in [
      "/Users/me/projects/Kotonoha/build/Kotonoha.app",
      "/Users/me/projects/Kotonoha/.build/debug/Kotonoha",
    ] {
      #expect(!LoginItem.shouldEnableOnLaunch(configured: false, isE2E: false, bundlePath: path))
    }
  }
}

/// Switching between a word's entries (の: 乃, 野…) must not restart or drop their AI examples.
@MainActor
@Suite struct EntrySwitchTests {
  /// A stand-in `claude` that logs each call, waits, then answers (or fails).
  private func fakeClaude(fails: Bool = false) throws -> (ClaudeCodeClient, URL) {
    let dir = FileManager.default.temporaryDirectory.appending(path: "kb-fake-\(UUID())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let log = dir.appending(path: "calls.log")
    let answer =
      fails
      ? #"{"type":"result","is_error":true,"result":"boom"}"#
      : #"{"type":"result","is_error":false,"result":"EXAMPLE: <b>生物</b>を見た。\nTRANSLATION: I saw it.\nHINT: h"}"#
    let script = dir.appending(path: "claude")
    try """
    #!/bin/sh
    echo call >> '\(log.path)'
    sleep 0.6
    printf '%s\\n' '\(answer)'
    """.write(to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    return (ClaudeCodeClient(executable: script), log)
  }

  private func calls(_ log: URL) -> Int {
    ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").count
  }

  private func model(_ client: ClaudeCodeClient) throws -> PanelModel {
    let store = try makeStore(entries: [
      (
        1, true,
        entry(
          ["生物"], [("せいぶつ", ["*"])], pos: ["n"], glosses: ["living thing"],
          example: (form: "生物", ja: "<b>生物</b>の授業。", en: "Biology class."))
      ),
      (
        2, false,
        entry(
          ["生物"], [("なまもの", ["*"])], pos: ["n"], glosses: ["raw food"],
          example: (form: "生物", ja: "<b>生物</b>は早めに。", en: "Eat raw food soon."))
      ),
    ])
    let settings = testSettings()
    settings.aiEnabled = true
    settings.keepHistory = false
    let app = AppState(settings: settings, store: store, historyURL: nil)
    app.claude = client
    return PanelModel(app: app)
  }

  private func entryIDs(_ m: PanelModel) throws -> [Int] {
    guard case .found(_, let entries) = m.lookup else { throw CancellationError() }
    return entries.map(\.id)
  }

  @Test func switchingEntriesKeepsEachCallRunning() async throws {
    let (client, log) = try fakeClaude()
    let m = try model(client)
    m.open(with: "生物")
    let ids = try entryIDs(m)
    #expect(ids.count == 2)
    let first = try #require(m.selectedEntryID)
    let second = try #require(ids.first { $0 != first })
    m.select(entryID: second)
    m.select(entryID: first)
    guard case .running = m.ai else {
      Issue.record("the first entry's call should still be running, got \(m.ai)")
      return
    }
    #expect(await eventually(timeout: .seconds(5)) { m.ai == .done })
    #expect(m.exampleSource == .ai)
    m.select(entryID: second)
    #expect(await eventually(timeout: .seconds(5)) { m.ai == .done })
    #expect(m.exampleSource == .ai)
    #expect(m.draft?.reading != nil)
    m.select(entryID: first)  // back again: shown from this panel, no new call
    #expect(m.ai == .done && m.exampleSource == .ai)
    #expect(calls(log) == 2)
  }

  @Test func aFailedCallFallsBackToTheDictionaryExample() async throws {
    let (client, log) = try fakeClaude(fails: true)
    let m = try model(client)
    m.open(with: "生物")
    let first = try #require(m.selectedEntryID)
    let tatoeba = m.draft?.example
    #expect(
      await eventually(timeout: .seconds(5)) {
        if case .failed = m.ai { true } else { false }
      })
    #expect(m.exampleSource == .tatoeba)
    #expect(m.draft?.example == tatoeba)
    let second = try #require(try entryIDs(m).first { $0 != first })
    m.select(entryID: second)
    m.select(entryID: first)  // the failure is kept; Regenerate retries, switching doesn't
    #expect(m.exampleSource == .tatoeba)
    try await Task.sleep(for: .milliseconds(100))
    #expect(calls(log) == 2)
  }
}

@Suite struct LegacyMigrationTests {
  @Test func settingsCarryOverWithoutOverwritingOrTheLoginFlag() throws {
    let defaults = try #require(UserDefaults(suiteName: "kb-test-\(UUID())"))
    defaults.set(false, forKey: "keepHistory")
    LegacyMigration.copySettings(
      from: [
        "aiEnabled": true, "keepHistory": true, LoginItem.configuredKey: true,
        "NSStatusItem Preferred Position KotobaBar": 300.0,
      ], to: defaults)
    #expect(defaults.bool(forKey: "aiEnabled"))
    #expect(defaults.bool(forKey: "keepHistory") == false)  // already set in the new app: kept
    #expect(defaults.object(forKey: LoginItem.configuredKey) == nil)
    #expect(defaults.double(forKey: "NSStatusItem Preferred Position Kotonoha") == 300)
  }

  @Test func dataFolderMovesOnceAndNeverOverwrites() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "kb-mig-\(UUID())")
    let old = root.appending(path: "KotobaBar")
    let new = root.appending(path: "Kotonoha")
    try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
    try Data("db".utf8).write(to: old.appending(path: "dictionary.sqlite"))
    LegacyMigration.moveFolder(from: old, to: new)
    #expect(FileManager.default.fileExists(atPath: new.appending(path: "dictionary.sqlite").path))
    #expect(!FileManager.default.fileExists(atPath: old.path))

    try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
    try Data("other".utf8).write(to: old.appending(path: "dictionary.sqlite"))
    try Data("[]".utf8).write(to: old.appending(path: "history.json"))
    LegacyMigration.moveFolder(from: old, to: new)  // missing files move, existing ones aren't overwritten
    #expect(try Data(contentsOf: new.appending(path: "dictionary.sqlite")) == Data("db".utf8))
    #expect(FileManager.default.fileExists(atPath: new.appending(path: "history.json").path))
    #expect(FileManager.default.fileExists(atPath: old.appending(path: "dictionary.sqlite").path))
  }

  @Test func runsOnlyOnce() throws {
    let defaults = try #require(UserDefaults(suiteName: "kb-test-\(UUID())"))
    let root = FileManager.default.temporaryDirectory.appending(path: "kb-mig-\(UUID())")
    LegacyMigration.run(defaults: defaults, support: root)
    #expect(defaults.bool(forKey: LegacyMigration.doneKey))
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

@MainActor
@Suite struct SearchPlaceholderTests {
  @Test func hiddenWhileTheInputMethodComposes() throws {
    let m = PanelModel(app: try makeApp())
    #expect(m.showsPlaceholder)
    m.isComposing = true
    #expect(!m.showsPlaceholder)
    m.isComposing = false
    m.copiedText = "検討"
    #expect(!m.showsPlaceholder)
  }

  @Test func textViewReportsMarkedText() {
    let textView = ComposingTextView(usingTextLayoutManager: false)
    var composing = false
    textView.onComposingChange = { composing = $0 }
    func mark(_ text: String) {
      textView.setMarkedText(
        text, selectedRange: NSRange(location: text.count, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
    }
    mark("ひ")
    #expect(composing)
    textView.unmarkText()  // committed
    #expect(!composing)
    mark("ど")
    #expect(composing)
    mark("")  // cancelled
    #expect(!composing)
  }
}
