import Foundation
import Observation

/// One panel's lookup: look up → (AI on: i+1 example) → Add, or a sentence → extract words. Each panel has its
/// own; shared state (setup, decks, Known words, History, Claude Code) is in AppState.
@MainActor
@Observable
final class PanelModel {
  /// Search as you type: look up after this pause in typing (a lookup takes ~1 ms; the pause avoids churn).
  static let typingDelay: Duration = .milliseconds(250)
  /// While typing, Claude is only asked once the text has also been still for this long, so half-typed words
  /// never reach Claude or count against the plan.
  static let aiSettleDelay: Duration = .milliseconds(650)
  var copiedText = ""
  /// The input method is composing in the search box; its marked text isn't in `copiedText` yet.
  var isComposing = false
  var showsPlaceholder: Bool { copiedText.isEmpty && !isComposing }
  var lookup: Lookup = .idle
  var selectedEntryID: Int?
  var draft: Explanation?
  var exampleSource: ExampleSource = .none
  /// The current Explanation came from History (no Claude call was made).
  var fromHistory = false
  /// The selected entry's meanings in the Explanation language (English when it has none in Japanese).
  private(set) var definition: Definition?
  var ai: Progress = .idle
  /// With "hide translation" on: whether this lookup's Example translation has been revealed.
  var translationRevealed = false
  var directions = CardDirections(jpToEn: true, enToJp: false)
  var duplicate: Duplicate = .none
  var add: AddState = .idle
  var metrics = Metrics()
  var candidateStatus: [String: CandidateStatus] = [:]
  var sentenceTranslation: SentenceTranslation = .idle
  private(set) var notice: Notice?
  /// The word list's Word preview: the clicked or keyboard-highlighted word, looked up on this Mac only.
  private(set) var wordPreview: WordPreviewContent?
  /// Bumped by Tab in the search field: the word list takes keyboard focus.
  private(set) var listFocusRequest = 0
  /// Lookups actually run (for tests: typing must not run one per keystroke).
  private(set) var lookupCount = 0

  let app: AppState
  let origin: Origin
  private var aiTask: Task<Void, Never>?
  private var duplicateTask: Task<Void, Never>?
  private var searchTask: Task<Void, Never>?
  private var recordTask: Task<Void, Never>?
  private var statusTask: Task<Void, Never>?
  private var translateTask: Task<Void, Never>?
  /// The sentence being translated, kept only in memory for this panel (to retry after a download).
  private var sentenceText: String?
  private var lastLookedUp: String?
  private var lookupStart = ContinuousClock.now
  private var currentEntry: (entry: DictionaryEntry, word: String, reading: String)?
  /// Each entry's i+1 example, by entry ID. A started call keeps running when another entry is picked, so
  /// switching back shows its result (or its progress) instead of starting over.
  private var entryAI: [Int: EntryAI] = [:]

  private struct EntryAI {
    var draft: Explanation
    var source: ExampleSource
    var progress: Progress
    var task: Task<Void, Never>?
    /// Shown only if the AI call fails: the dictionary example, or on Regenerate the AI example that was on
    /// screen.
    var fallback: Explanation.Example?
    var fallbackSource: ExampleSource = .tatoeba
  }

  init(app: AppState, origin: Origin = .normal) {
    self.app = app
    self.origin = origin
  }

  /// Stops this panel's pending work (when its window closes).
  func cancel() {
    for task in [searchTask, aiTask, duplicateTask, recordTask, statusTask, translateTask] {
      task?.cancel()
    }
    for item in entryAI.values { item.task?.cancel() }
  }

  private var language: ExplanationLanguage { app.settings.explanationLanguage }
  private var savesHistory: Bool { origin == .normal && app.settings.keepHistory }

  // MARK: Look up

  func open(with clipboard: String, notice: Notice? = nil) {
    copiedText = clipboard.removingEmojiShortcodes
    if app.settings.aiEnabled, let client = app.claude {
      app.prewarmer.warm(client: client, knownWords: app.knownWords)
    }
    lookUp()
    self.notice = notice
  }

  /// The Screen Recording permission notice's button.
  func openScreenRecordingSettings() {
    ScreenCapture.openPermissionSettings()
  }

  /// Called on every edit of the search field: schedules a debounced lookup.
  /// The search field's clear button: empties the text and shows the empty panel.
  func clearSearch() {
    copiedText = ""
    lookUp()
  }

  func textChanged() {
    guard copiedText != lastLookedUp else { return }  // e.g. the edit made by open(with:)
    searchTask?.cancel()
    searchTask = Task {
      try? await Task.sleep(for: Self.typingDelay)
      guard !Task.isCancelled else { return }
      lookUp(trigger: .typing)
    }
  }

  func lookUp(trigger: Trigger = .submit) {
    cancel()
    entryAI = [:]
    lastLookedUp = copiedText
    lookupCount += 1
    lookupStart = .now
    metrics = Metrics()
    draft = nil
    currentEntry = nil
    selectedEntryID = nil
    exampleSource = .none
    fromHistory = false
    definition = nil
    translationRevealed = false
    ai = .idle
    duplicate = .none
    add = .idle
    candidateStatus = [:]
    sentenceTranslation = .idle
    sentenceText = nil
    wordPreview = nil
    notice = nil

    let word: String
    do {
      word = try WordsOnlyRule.check(copiedText)
    } catch {
      if error == .notAWord, let sentence = WordsOnlyRule.extractableSentence(copiedText) {
        extract(sentence)
      } else if error == .notAWord, copiedText.count > WordExtractor.maxSentenceLength {
        lookup = .blocked(
          tr("Too long to list its words (over 300 characters). Copy a shorter part."))
      } else {
        // While typing, romaji in the input method or a half-typed word isn't worth a warning.
        let quiet = trigger == .typing
        lookup = copiedText.isEmpty || quiet ? .idle : .blocked(tr(error.message))
      }
      metrics.lookup = .now - lookupStart
      return
    }
    guard let store = app.store else {
      lookup = .blocked(app.setup.dictionary ?? tr("Dictionary unavailable."))
      return
    }
    switch WordLookup(store: store).lookUp(word) {
    case .found(let matched, let entries):
      lookup = .found(matched: matched, entries: entries)
      select(entries[0], form: matched, trigger: trigger)
    case .name(let type):
      lookup = .name(word: word, type: type)
    case .notFound:
      // Never sent automatically: unknown words may be client or project names.
      if savesHistory, let saved = app.history.find(word: word, language: language) {
        lookup = .notFound(word: word)
        show(saved)
        recordLater(trigger: trigger)
      } else if extract(word, phrase: word) {
        break  // a phrase of several words: show them
      } else {
        lookup = .notFound(word: word)
      }
    }
    metrics.lookup = .now - lookupStart
  }

  func select(entryID: Int) {
    guard case .found(let matched, let entries) = lookup,
      let entry = entries.first(where: { $0.id == entryID })
    else { return }
    lookupStart = .now
    select(entry, form: matched, trigger: .submit)
  }

  private func select(_ entry: DictionaryEntry, form: String, trigger: Trigger) {
    aiTask?.cancel()
    let word = entry.word(matching: form)
    let reading = entry.reading(for: word)
    let tatoeba = entry.example(for: word)
    currentEntry = (entry, word, reading)
    selectedEntryID = entry.id
    add = .idle
    fromHistory = false
    translationRevealed = false
    let definition = Definition(entry: entry, language: language, store: app.store)
    self.definition = definition
    exampleSource = tatoeba == nil ? .none : .tatoeba
    draft = Explanation(
      isWord: true, reason: "", dictionaryForm: word, reading: reading,
      meaningEn: definition.summary(), hint: "", usage: "", scenarios: [],
      example: tatoeba ?? .init(ja: "", en: ""), formalityLevel: entry.formalityLevel,
      formalityNote: "")
    checkDuplicate()

    // Already asked in this panel (done, failed or still running): show that, don't start over.
    if let started = entryAI[entry.id] {
      draft = started.draft
      exampleSource = started.source
      ai = started.progress
      return
    }
    ai = .idle

    // An AI result from History is reused as is: instant, and no Claude call. One saved before the
    // whole-word check (野 bolded inside 野球) is asked again instead.
    if app.settings.aiEnabled, savesHistory,
      let saved = app.history.find(word: word, reading: reading, language: language),
      saved.aiExample, BoldExample.isWholeWord(saved.explanation.example.ja)
    {
      show(saved)
      recordLater(trigger: trigger)
      return
    }
    guard app.settings.aiEnabled else {
      recordLater(trigger: trigger)
      return
    }
    enrich(after: trigger == .typing ? Self.aiSettleDelay : .zero)
  }

  private func show(_ saved: HistoryEntry) {
    draft = saved.explanation
    exampleSource =
      saved.aiExample ? .ai : (saved.explanation.example.ja.isEmpty ? .none : .tatoeba)
    fromHistory = true
    ai = .idle
  }

  /// Asks Claude again for the current word, ignoring History.
  func regenerate() {
    guard app.settings.aiEnabled else { return }
    if case .notFound = lookup {
      draft = nil
      askAIAnyway()
      return
    }
    guard let current = currentEntry else { return }
    entryAI[current.entry.id]?.task?.cancel()
    entryAI[current.entry.id] = nil
    lookupStart = .now
    fromHistory = false
    // A failed Regenerate keeps the AI example that was on screen rather than dropping it.
    let shown = exampleSource == .ai ? draft?.example : nil
    enrich(after: .zero, keepingOnFailure: shown)
  }

  /// Starts the i+1 call for the selected entry. It runs in the background: picking another entry doesn't
  /// stop it. Until it answers, the example shows progress (not the old or the dictionary example); on
  /// failure the dictionary example is shown instead.
  private func enrich(after delay: Duration, keepingOnFailure kept: Explanation.Example? = nil) {
    guard let current = currentEntry, var base = draft else { return }
    let (entry, word, reading) = current
    let id = entry.id
    let knownWords = app.knownWords
    let language = language
    // A Japanese definition from the local dictionary needs no AI; only a word without one asks for it.
    let needsMeaning = language == .japanese && definition?.isLocal != true
    let fallback = kept ?? entry.example(for: word)
    base.example = .init(ja: "", en: "")
    entryAI[id]?.task?.cancel()
    entryAI[id] = EntryAI(
      draft: base, source: .none, progress: .idle, fallback: fallback,
      fallbackSource: kept == nil ? .tatoeba : .ai)
    showEntryAI(id)
    guard app.claude != nil || delay > .zero else {
      failAI(id, app.setup.claude ?? tr("AI unavailable."))
      return
    }
    // Progress shows right away, also while typing settles: the example area is never blank.
    updateAI(id, .running(since: .now))
    entryAI[id]?.task = Task { [weak self] in
      if delay > .zero {
        try? await Task.sleep(for: delay)
        guard !Task.isCancelled else { return }
      }
      guard let self else { return }
      guard let client = app.claude else {
        failAI(id, app.setup.claude ?? tr("AI unavailable."))
        return
      }
      let start = ContinuousClock.now
      do {
        // A sentence that puts the word inside a compound (野 in 野外) or doesn't mark it is rejected; the
        // model gets it right on a second try most of the time, so it is asked once more.
        for _ in 1...Self.exampleAttempts {
          let answer = client.enrich(
            word: word, reading: reading, entry: entry, knownWords: knownWords,
            needsMeaning: needsMeaning, prepared: app.prewarmer.take())
          // For the next call; not if AI was turned off while this one ran.
          if app.settings.aiEnabled { app.prewarmer.warm(client: client, knownWords: knownWords) }
          for try await enrichment in answer {
            guard !Task.isCancelled, var item = entryAI[id] else { return }
            item.draft.hint = enrichment.hint
            if needsMeaning, !enrichment.meaning.isEmpty {
              item.draft.meaningEn = enrichment.meaning
            }
            // Swap in the AI sentence only once its line is complete, so a half-written sentence never shows.
            // A rejected one isn't given up on at once: Haiku sometimes writes a corrected EXAMPLE line later in the
            // same reply (遷移: 3 of 10 replies).
            if enrichment.exampleComplete,
              let sentence = BoldExample.retarget(
                enrichment.example.ja, word: word, reading: reading)
            {
              if item.source != .ai, selectedEntryID == id { metrics.aiExample = .now - start }
              item.draft.example = .init(ja: sentence, en: enrichment.example.en)
              item.source = .ai
            }
            entryAI[id] = item
            showEntryAI(id)
          }
          guard !Task.isCancelled else { return }
          if entryAI[id]?.source == .ai { break }
        }
        guard !Task.isCancelled, let item = entryAI[id] else { return }
        if selectedEntryID == id { metrics.aiDone = .now - start }
        guard item.source == .ai else { throw ClaudeCodeClient.Failure.badExample }
        if savesHistory { app.history.record(item.draft, aiExample: true, language: language) }
        updateAI(id, .done)
      } catch {
        guard !Task.isCancelled, entryAI[id] != nil else { return }
        failAI(id, userMessage(error))
      }
    }
  }

  /// The AI call failed: show the dictionary example in its place (if there is one) and say so.
  private func failAI(_ id: Int, _ message: String) {
    guard var item = entryAI[id] else { return }
    if item.source != .ai, let fallback = item.fallback {
      item.draft.example = fallback
      item.source = item.fallbackSource
    }
    entryAI[id] = item
    showEntryAI(id)
    let showingTatoeba = item.source == .tatoeba
    updateAI(
      id, .failed(showingTatoeba ? message + " " + tr("Showing the dictionary example.") : message))
  }

  /// Puts an entry's AI state on screen if it is the selected entry.
  private func showEntryAI(_ id: Int) {
    guard selectedEntryID == id, let item = entryAI[id] else { return }
    draft = item.draft
    exampleSource = item.source
  }

  private func updateAI(_ id: Int, _ progress: Progress) {
    entryAI[id]?.progress = progress
    if selectedEntryID == id { ai = progress }
  }

  /// Only a single word may go to AI as a whole. A phrase made of dictionary words joined by hiragana
  /// (particles, inflections: ノートラスで成長させたい能力) is a sentence: its words can be opened, but it is never
  /// sent whole. A kanji/katakana compound (未学習) or text with no dictionary words in it (ノートラス) is a word.
  var canAskAI: Bool {
    switch lookup {
    case .notFound: true
    case .sentence(_, let phrase?): !phrase.contains(where: \.isHiragana)
    default: false
    }
  }

  /// For words missing from the dictionary (AI on only): the strongest model supplies everything (~10 s).
  func askAIAnyway() {
    guard app.settings.aiEnabled, canAskAI else { return }
    let word: String
    switch lookup {
    case .notFound(let notFound): word = notFound
    case .sentence(_, let phrase?):
      word = phrase
      lookup = .notFound(word: phrase)  // the answer is shown like any unknown word's
    default: return
    }
    let language = language
    startAI { [weak self] client in
      let explanation = try await client.explain(word: word, language: language)
      guard let self, !Task.isCancelled else { return }
      guard explanation.isWord else { throw NotAWord(reason: explanation.reason) }
      draft = explanation
      exampleSource = .ai
      fromHistory = false
      checkDuplicate()
      if savesHistory { app.history.record(explanation, aiExample: true, language: language) }
    }
  }

  private struct NotAWord: Error {
    let reason: String
  }

  private func startAI(
    after delay: Duration = .zero,
    _ work: @escaping @MainActor (ClaudeCodeClient) async throws -> Void
  ) {
    aiTask?.cancel()
    if delay == .zero {
      // Immediate start (⌥Space, Return, Ask AI): show progress right away, not a tick later.
      guard app.claude != nil else {
        ai = .failed(app.setup.claude ?? tr("AI unavailable."))
        return
      }
      ai = .running(since: .now)
    }
    aiTask = Task {
      if delay > .zero {
        try? await Task.sleep(for: delay)
        guard !Task.isCancelled else { return }
      }
      guard let claude = app.claude else {
        ai = .failed(app.setup.claude ?? tr("AI unavailable."))
        return
      }
      if delay > .zero { ai = .running(since: .now) }
      do {
        try await work(claude)
        guard !Task.isCancelled else { return }
        ai = .done
      } catch let error as NotAWord {
        ai = .failed(tr("Not a word: %@", error.reason))
      } catch {
        guard !Task.isCancelled else { return }
        ai = .failed(userMessage(error))  // Ask AI: a word not in the dictionary has no example to fall back on
      }
    }
  }

  /// Records a non-AI lookup in History: right away for ⌥Space/Return, after typing settles otherwise, so
  /// half-typed words that happen to be dictionary words (検 on the way to 検討) aren't saved.
  private func recordLater(trigger: Trigger) {
    guard savesHistory else { return }
    recordTask?.cancel()
    recordTask = Task {
      if trigger == .typing {
        try? await Task.sleep(for: Self.aiSettleDelay)
        guard !Task.isCancelled else { return }
      }
      guard let draft else { return }
      app.history.record(draft, aiExample: exampleSource == .ai, language: language)
    }
  }

  // MARK: Extracting words from a sentence

  /// Shows the words of `sentence`. For a short `phrase` (looked up as a word but not found), only if any
  /// words were found; returns whether the extraction list is shown.
  @discardableResult
  private func extract(_ sentence: String, phrase: String? = nil) -> Bool {
    guard let store = app.store else {
      lookup = .blocked(app.setup.dictionary ?? tr("Dictionary unavailable."))
      return false
    }
    let candidates = WordExtractor(store: store, language: language).extract(sentence)
    // Only unknown katakana (テストサーバー itself): show "not found" and Ask AI, not a list of itself.
    if phrase != nil, !candidates.contains(where: \.inDictionary) { return false }
    lookup = .sentence(candidates: candidates, phrase: phrase)
    candidateStatus = Dictionary(uniqueKeysWithValues: candidates.map { ($0.id, .checking) })
    if let first = candidates.first { preview(first) }
    statusTask = Task { await checkCandidates(candidates) }
    sentenceText = sentence
    translate()
    return true
  }

  /// Translates the sentence on this Mac. With the pack missing and `waitForDownload`, re-checks every 2 s
  /// (up to 10 min) while the user downloads it in System Settings, then translates.
  private func translate(waitForDownload: Bool = false) {
    translateTask?.cancel()
    guard let text = sentenceText else { return }
    let translator = app.translator
    sentenceTranslation = waitForDownload ? .needsDownload(waiting: true) : .running
    translateTask = Task {
      var status = await translator.status()
      let deadline = ContinuousClock.now + .seconds(600)
      while waitForDownload, status == .needsDownload, ContinuousClock.now < deadline {
        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled else { return }
        status = await translator.status()
      }
      guard !Task.isCancelled else { return }
      switch status {
      case .needsDownload:
        sentenceTranslation = .needsDownload(waiting: false)
        return
      case .unsupported:
        sentenceTranslation = .unavailable(tr("Translation isn't available on this Mac."))
        return
      case .installed:
        break
      }
      sentenceTranslation = .running
      let start = ContinuousClock.now
      do {
        let result = try await translator.translate(text)
        guard !Task.isCancelled else { return }
        metrics.translation = .now - start
        sentenceTranslation = .done(result)
      } catch {
        guard !Task.isCancelled else { return }
        sentenceTranslation = .unavailable(tr("Couldn't translate on this Mac."))
      }
    }
  }

  /// Opens System Settings to download Japanese → English, and translates as soon as it's installed.
  func downloadTranslationLanguages() {
    Translators.openLanguageSettings()
    translate(waitForDownload: true)
  }

  /// Marks each word as known / already in Anki / new / not in the dictionary, for its tag.
  private func checkCandidates(_ candidates: [WordExtractor.Candidate]) async {
    let known = app.knownWords
    if app.deckStats.isEmpty || app.noteTypeFields.isEmpty { await app.refreshAnki() }
    let decks = app.settings.resolvedCheckedDecks(app.deckStats)
    let fields = app.wordFields
    let anki = app.anki
    let ankiUp = app.setup.anki == nil
    var status: [String: CandidateStatus] = [:]
    await withTaskGroup(of: (String, CandidateStatus).self) { group in
      for candidate in candidates {
        group.addTask {
          if ankiUp,
            let hits = try? await anki.duplicates(
              of: candidate.word, inDecks: decks, fields: fields),
            case .blocked(let deck) = PanelModel.duplicate(from: hits, reading: candidate.reading)
          {
            return (candidate.id, .inAnki(deck: deck))
          }
          if !candidate.inDictionary { return (candidate.id, .notInDictionary) }
          return (candidate.id, known.contains(candidate.word) ? .known : .new)
        }
      }
      for await (id, value) in group { status[id] = value }
    }
    guard !Task.isCancelled else { return }
    candidateStatus = status
  }

  /// Shows `candidate` in the Word preview. Local only: nothing is sent, and History records nothing.
  func preview(_ candidate: WordExtractor.Candidate) {
    guard wordPreview?.candidate != candidate, let store = app.store else { return }
    wordPreview = WordPreviewContent(candidate: candidate, store: store, language: language)
  }

  /// Moves the Word preview to the next (`1`) or previous (`-1`) word, stopping at either end.
  func moveHighlight(by offset: Int) {
    guard case .sentence(let candidates, _) = lookup, !candidates.isEmpty else { return }
    let current = candidates.firstIndex { $0 == wordPreview?.candidate } ?? 0
    preview(candidates[min(max(current + offset, 0), candidates.count - 1)])
  }

  /// Tab in the search field: the word list takes focus, if there is one.
  func focusWordList() -> Bool {
    guard case .sentence(let candidates, _) = lookup, !candidates.isEmpty else { return false }
    listFocusRequest += 1
    return true
  }

  /// One line of `entry`'s meaning in the Explanation language (the entry picker's rows).
  func shortMeaning(of entry: DictionaryEntry) -> String {
    Definition(entry: entry, language: language, store: app.store).summary(maxSenses: 1)
  }

  /// Whether the Meaning shown is the English fallback for a word without a Japanese definition (AI didn't
  /// replace it).
  var showsEnglishMeaningFallback: Bool {
    guard let definition, definition.isEnglishFallback, let draft else { return false }
    return draft.meaningEn == definition.summary()
  }

  /// Calls per i+1 example: one more when the first sentence is rejected.
  static let exampleAttempts = 2

  /// Japanese mode shows no example translation in the panel. It's still kept: the card has it behind
  /// "Show translation".
  var hidesExampleTranslation: Bool { language == .japanese }

  // MARK: Anki

  private func checkDuplicate() {
    duplicateTask?.cancel()
    guard let draft else { return }
    duplicate = .checking
    let start = ContinuousClock.now
    duplicateTask = Task {
      if app.deckStats.isEmpty || app.noteTypeFields.isEmpty { await app.refreshAnki() }
      guard !Task.isCancelled else { return }
      guard app.setup.anki == nil else {
        duplicate = .unavailable
        return
      }
      do {
        let hits = try await app.anki.duplicates(
          of: draft.dictionaryForm, inDecks: app.settings.resolvedCheckedDecks(app.deckStats),
          fields: app.wordFields)
        guard !Task.isCancelled else { return }
        duplicate = Self.duplicate(from: hits, reading: draft.reading)
      } catch {
        guard !Task.isCancelled else { return }
        duplicate = .unavailable
      }
      metrics.duplicateCheck = .now - start
    }
  }

  /// A hit blocks unless it has a different Reading (a homograph such as 生物 せいぶつ / なまもの).
  nonisolated static func duplicate(from hits: [AnkiClient.DuplicateHit], reading: String)
    -> Duplicate
  {
    if let blocking = hits.first(where: { hit in
      hit.reading.map { sameReading($0, reading) } ?? true
    }) {
      return .blocked(deck: blocking.deck)
    }
    let others = hits.compactMap(\.reading)
    return others.isEmpty ? .none : .otherReadings(Array(Set(others)).sorted())
  }

  nonisolated static func sameReading(_ a: String, _ b: String) -> Bool {
    func hiragana(_ s: String) -> String {
      s.applyingTransform(.hiraganaToKatakana, reverse: true) ?? s
    }
    return hiragana(a) == hiragana(b)
  }

  /// Whether the Example translation is shown: always, unless the setting hides it until revealed.
  var showsTranslation: Bool { !app.settings.hideTranslation || translationRevealed }

  var isAIRunning: Bool {
    if case .running = ai { return true }
    return false
  }

  /// A new AI example (or, for a word not in the dictionary, a new explanation) can be asked for: AI on, not
  /// already running, and a result on screen.
  var canRegenerate: Bool {
    guard app.settings.aiEnabled, !isAIRunning, draft != nil else { return false }
    if case .notFound = lookup { return true }
    return currentEntry != nil
  }

  var canAdd: Bool {
    guard let draft, !draft.dictionaryForm.isEmpty, app.setup.anki == nil, add != .adding,
      directions.jpToEn || directions.enToJp
    else { return false }
    if case .blocked = duplicate { return false }
    if duplicate == .checking { return false }
    if isAIRunning { return false }
    return true
  }

  func addToAnki() {
    guard let draft, canAdd else { return }
    add = .adding
    let fields = AnkiNote.fields(for: draft, directions: directions, language: language)
    let cards = (directions.jpToEn ? 1 : 0) + (directions.enToJp ? 1 : 0)
    Task {
      var failure: (any Error)?
      do { _ = try await app.anki.addNote(fields: fields) } catch { failure = error }
      if failure == nil { await app.refreshDeckStats() }  // Settings' card counts, whatever is on screen now
      // The user may have moved on to another word while the note was being added.
      guard self.draft?.dictionaryForm == draft.dictionaryForm else { return }
      if let failure {
        add = .failed(userMessage(failure))
      } else {
        add = .added(tr("Added 「%@」 (%d card(s)).", draft.dictionaryForm, cards))
        duplicate = .blocked(deck: app.settings.deck)
      }
    }
  }
}
