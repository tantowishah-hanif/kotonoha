import Foundation
import Observation

/// One panel's lookup: look up → (AI on: i+1 example) → Add, or a sentence → extract words. Each panel has its
/// own; shared state (setup, decks, Known words, History, Claude Code) is in AppState.
@MainActor
@Observable
final class PanelModel {
  enum Lookup: Equatable {
    case idle
    case blocked(String)
    case name(word: String, type: String)
    case notFound(word: String)
    case found(matched: String, entries: [DictionaryEntry])
    /// A copied sentence, or a short phrase that isn't one dictionary word (成長させたい能力): its words, found
    /// on this Mac. Never sent or saved. `phrase` is set for the short case, so AI can be asked about it whole.
    case sentence(candidates: [WordExtractor.Candidate], phrase: String? = nil)
  }

  enum Progress: Equatable {
    case idle
    case running(since: Date)
    case failed(String)
    case done
  }

  enum ExampleSource: Equatable {
    case none
    case tatoeba
    case ai
  }

  enum Duplicate: Equatable {
    case checking
    case none
    /// Same Word (and Reading, where the note has one) in a Checked deck: Add is blocked.
    case blocked(deck: String)
    case otherReadings([String])
    case unavailable
  }

  enum AddState: Equatable {
    case idle
    case adding
    case added(String)
    case failed(String)
  }

  /// Where the panel's text came from. Words opened from an extracted sentence are not saved to History.
  enum Origin: Equatable {
    case normal
    case extraction
  }

  enum Trigger {
    /// ⌥Space, Return, or picking an entry: run everything now.
    case submit
    /// Debounced search while typing: quiet about input errors, AI after it settles.
    case typing
  }

  /// What a candidate word from an extracted sentence already is, for the default selection.
  enum CandidateStatus: Equatable {
    case checking
    case new
    case known
    case inAnki(deck: String)
  }

  /// The on-device translation of an extracted sentence (ADR 0006).
  enum SentenceTranslation: Equatable {
    case idle
    case running
    case done(String)
    /// The Japanese → English pack isn't on this Mac; `waiting` once the user went to download it.
    case needsDownload(waiting: Bool)
    case unavailable(String)
  }

  /// Timings of the last lookup, for the performance checks.
  struct Metrics: Equatable {
    var lookup: Duration?
    var translation: Duration?
    var duplicateCheck: Duration?
    var aiExample: Duration?
    var aiDone: Duration?
  }

  /// Search as you type: look up after this pause in typing (a lookup takes ~1 ms; the pause avoids churn).
  static let typingDelay: Duration = .milliseconds(250)
  /// While typing, Claude is only asked once the text has also been still for this long, so half-typed words
  /// never reach Claude or count against the plan.
  static let aiSettleDelay: Duration = .milliseconds(650)
  /// Words opened at once from an extracted sentence: each opens a panel and, with AI on, one Claude call.
  nonisolated static let maxWordsToOpen = 5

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
  /// The dictionary's English gloss, shown under a Japanese Meaning in Japanese explanation mode.
  var englishGloss = ""
  var ai: Progress = .idle
  /// With "hide translation" on: whether this lookup's Example translation has been revealed.
  var translationRevealed = false
  var directions = CardDirections(jpToEn: true, enToJp: false)
  var duplicate: Duplicate = .none
  var add: AddState = .idle
  var metrics = Metrics()
  var candidateStatus: [String: CandidateStatus] = [:]
  var sentenceTranslation: SentenceTranslation = .idle
  var selectedCandidates: Set<String> = []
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

  private var language: ExplanationLanguage { app.settings.effectiveExplanationLanguage }
  private var savesHistory: Bool { origin == .normal && app.settings.keepHistory }

  // MARK: Look up

  func open(with clipboard: String) {
    copiedText = clipboard.trimmingCharacters(in: .whitespacesAndNewlines)
    lookUp()
  }

  /// Called on every edit of the search field: schedules a debounced lookup.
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
    englishGloss = ""
    translationRevealed = false
    ai = .idle
    duplicate = .none
    add = .idle
    candidateStatus = [:]
    sentenceTranslation = .idle
    sentenceText = nil
    selectedCandidates = []

    let word: String
    do {
      word = try WordsOnlyRule.check(copiedText)
    } catch {
      if error == .notAWord, let sentence = WordsOnlyRule.extractableSentence(copiedText) {
        extract(sentence)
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
    englishGloss = entry.meaning()
    exampleSource = tatoeba == nil ? .none : .tatoeba
    draft = Explanation(
      isWord: true, reason: "", dictionaryForm: word, reading: reading,
      meaningEn: entry.meaning(), hint: "", usage: "", scenarios: [],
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
    if let tatoeba = current.entry.example(for: current.word) {
      draft?.example = tatoeba
      exampleSource = .tatoeba
    }
    enrich(after: .zero)
  }

  /// Starts the i+1 call for the selected entry. It runs in the background: picking another entry doesn't
  /// stop it. On failure the entry keeps its dictionary example.
  private func enrich(after delay: Duration) {
    guard let current = currentEntry, let base = draft else { return }
    let (entry, word, reading) = current
    let id = entry.id
    let knownWords = app.knownWords
    let language = language
    entryAI[id]?.task?.cancel()
    entryAI[id] = EntryAI(draft: base, source: exampleSource, progress: .idle)
    if delay == .zero {
      // Immediate start (⌥Space, Return, Regenerate): show progress right away, not a tick later.
      guard app.claude != nil else {
        updateAI(id, .failed(app.setup.claude ?? tr("AI unavailable.")))
        return
      }
      updateAI(id, .running(since: .now))
    }
    entryAI[id]?.task = Task { [weak self] in
      if delay > .zero {
        try? await Task.sleep(for: delay)
        guard !Task.isCancelled else { return }
      }
      guard let self else { return }
      guard let client = app.claude else {
        updateAI(id, .failed(app.setup.claude ?? tr("AI unavailable.")))
        return
      }
      if delay > .zero { updateAI(id, .running(since: .now)) }
      let start = ContinuousClock.now
      do {
        for try await enrichment in client.enrich(
          word: word, reading: reading, entry: entry, knownWords: knownWords, language: language)
        {
          guard !Task.isCancelled, var item = entryAI[id] else { return }
          item.draft.hint = enrichment.hint
          if !enrichment.meaning.isEmpty { item.draft.meaningEn = enrichment.meaning }
          // Swap in the AI sentence only once it is complete (its translation has started), so the Tatoeba
          // example doesn't flicker into a half-written sentence.
          if !enrichment.example.en.isEmpty,
            let sentence = BoldExample.retarget(enrichment.example.ja, word: word, reading: reading)
          {
            if item.source != .ai, selectedEntryID == id { metrics.aiExample = .now - start }
            item.draft.example = .init(ja: sentence, en: enrichment.example.en)
            item.source = .ai
          }
          entryAI[id] = item
          if selectedEntryID == id {
            draft = item.draft
            exampleSource = item.source
          }
        }
        guard !Task.isCancelled, let item = entryAI[id] else { return }
        if selectedEntryID == id { metrics.aiDone = .now - start }
        guard item.source == .ai else { throw ClaudeCodeClient.Failure.badExample }
        if savesHistory { app.history.record(item.draft, aiExample: true, language: language) }
        updateAI(id, .done)
      } catch {
        guard !Task.isCancelled, let item = entryAI[id] else { return }
        let message = tr(
          (error as? ClaudeCodeClient.Failure)?.message ?? error.localizedDescription)
        updateAI(
          id,
          .failed(
            item.source == .tatoeba
              ? message + " " + tr("Showing the dictionary example.") : message))
      }
    }
  }

  private func updateAI(_ id: Int, _ progress: Progress) {
    entryAI[id]?.progress = progress
    if selectedEntryID == id { ai = progress }
  }

  /// Only a single word may go to AI as a whole. A phrase made of dictionary words joined by hiragana
  /// (particles, inflections: ログラスで成長させたい能力) is a sentence: its words can be opened, but it is never
  /// sent whole. A kanji/katakana compound (未学習) or text with no dictionary words in it (ログラス) is a word.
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
        let message = tr(
          (error as? ClaudeCodeClient.Failure)?.message ?? error.localizedDescription)
        ai = .failed(
          exampleSource == .tatoeba
            ? message + " " + tr("Showing the dictionary example.") : message)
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
    let candidates = WordExtractor(store: store).extract(sentence)
    if phrase != nil, candidates.isEmpty { return false }
    lookup = .sentence(candidates: candidates, phrase: phrase)
    candidateStatus = Dictionary(uniqueKeysWithValues: candidates.map { ($0.id, .checking) })
    selectedCandidates = Self.defaultSelection(candidates, status: [:], known: app.knownWords)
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

  /// Marks each word as known / already in Anki / new, then preselects up to `maxWordsToOpen` new words.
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
          return (candidate.id, known.contains(candidate.word) ? .known : .new)
        }
      }
      for await (id, value) in group { status[id] = value }
    }
    guard !Task.isCancelled else { return }
    candidateStatus = status
    selectedCandidates = Self.defaultSelection(candidates, status: status, known: known)
  }

  nonisolated static func defaultSelection(
    _ candidates: [WordExtractor.Candidate], status: [String: CandidateStatus], known: Set<String>
  ) -> Set<String> {
    let fresh = candidates.filter { candidate in
      switch status[candidate.id] {
      case .inAnki, .known: false
      default: !known.contains(candidate.word)
      }
    }
    return Set(fresh.prefix(maxWordsToOpen).map(\.id))
  }

  func toggle(_ candidate: WordExtractor.Candidate) {
    if selectedCandidates.contains(candidate.id) {
      selectedCandidates.remove(candidate.id)
    } else if selectedCandidates.count < Self.maxWordsToOpen {
      selectedCandidates.insert(candidate.id)
    }
  }

  /// The selected words, in sentence order, to open as panels.
  var wordsToOpen: [String] {
    guard case .sentence(let candidates, _) = lookup else { return [] }
    return candidates.filter { selectedCandidates.contains($0.id) }.map(\.word)
  }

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

  var canAdd: Bool {
    guard let draft, !draft.dictionaryForm.isEmpty, app.setup.anki == nil, add != .adding,
      directions.jpToEn || directions.enToJp
    else { return false }
    if case .blocked = duplicate { return false }
    if duplicate == .checking { return false }
    if case .running = ai { return false }
    return true
  }

  func addToAnki() {
    guard let draft, canAdd else { return }
    add = .adding
    let fields = AnkiNote.fields(for: draft, directions: directions)
    let cards = (directions.jpToEn ? 1 : 0) + (directions.enToJp ? 1 : 0)
    Task {
      var failure: (any Error)?
      do { _ = try await app.anki.addNote(fields: fields) } catch { failure = error }
      // The user may have moved on to another word while the note was being added.
      guard self.draft?.dictionaryForm == draft.dictionaryForm else { return }
      if let failure {
        add = .failed(tr((failure as? AnkiClient.Failure)?.message ?? failure.localizedDescription))
      } else {
        add = .added(tr("Added 「%@」 (%d card(s)).", draft.dictionaryForm, cards))
        duplicate = .blocked(deck: app.settings.deck)
      }
    }
  }
}
