import Foundation

/// AnkiConnect over http://127.0.0.1:8765 (API version 6). Anki is the only store (ADR 0001).
struct AnkiClient: Sendable {
  enum Failure: Error, Equatable {
    case notRunning
    case anki(String)
    case malformedResponse

    var message: String {
      switch self {
      case .notRunning: "Anki not running (or AnkiConnect not installed)."
      case .anki(let message): "Anki error: \(message)"
      case .malformedResponse: "Unexpected reply from AnkiConnect."
      }
    }
  }

  struct DeckStats: Equatable, Sendable, Identifiable {
    let name: String
    let total: Int
    let started: Int
    var id: String { name }
  }

  /// A note in a Checked deck whose word field equals the Word.
  struct DuplicateHit: Equatable, Sendable {
    let deck: String
    /// Kana reading from the note's reading field, if it has one.
    let reading: String?
  }

  struct LibraryNote: Equatable, Sendable, Identifiable {
    let id: Int
    let fields: [String: String]
    let cardCount: Int
    /// Note IDs are creation timestamps in milliseconds.
    var added: Date { Date(timeIntervalSince1970: Double(id) / 1000) }
    func field(_ name: String) -> String { fields[name] ?? "" }
  }

  static let defaultEndpoint = URL(string: "http://127.0.0.1:8765")!
  /// The deck Kotonoha adds to (overridable for end-to-end tests).
  var deck = NoteType.deck
  /// AnkiConnect's address; its port can be changed in AnkiConnect's add-on config.
  var endpoint = AnkiClient.defaultEndpoint
  var session: URLSession = .shared

  func version() async throws -> Int {
    try await invoke("version", as: Int.self)
  }

  /// Creates the deck and note type if missing, and brings an existing note type's templates and CSS up to date.
  /// Returns whether the deck had to be created.
  @discardableResult
  func ensureDeckAndNoteType() async throws -> Bool {
    let deckCreated = try await ensureDeck(deck).created
    let models = try await invoke("modelNames", as: [String].self)
    guard models.contains(NoteType.name) else {
      let params: [String: Any] = [
        "modelName": NoteType.name,
        "inOrderFields": NoteType.fields,
        "css": NoteType.css,
        "isCloze": false,
        "cardTemplates": NoteType.templates.map {
          ["Name": $0.name, "Front": $0.front, "Back": $0.back]
        },
      ]
      _ = try await invoke("createModel", params, as: Ignored.self)
      return deckCreated
    }
    struct Template: Decodable, Equatable {
      let Front: String
      let Back: String
    }
    let current = try await invoke(
      "modelTemplates", ["modelName": NoteType.name], as: [String: Template].self)
    let wanted = Dictionary(
      uniqueKeysWithValues: NoteType.templates.map {
        ($0.name, Template(Front: $0.front, Back: $0.back))
      })
    if current != wanted {
      let templates = wanted.mapValues { ["Front": $0.Front, "Back": $0.Back] }
      try await invokeIgnoringResult(
        "updateModelTemplates", ["model": ["name": NoteType.name, "templates": templates]])
    }
    struct Styling: Decodable { let css: String }
    let styling = try await invoke(
      "modelStyling", ["modelName": NoteType.name], as: Styling.self)
    if styling.css != NoteType.css {
      try await invokeIgnoringResult(
        "updateModelStyling", ["model": ["name": NoteType.name, "css": NoteType.css]])
    }
    return deckCreated
  }

  // MARK: Decks and note types (Settings)

  /// Every deck with its card count and how many cards have been studied (not new).
  func deckStats() async throws -> [DeckStats] {
    let names = try await invoke("deckNames", as: [String].self)
    return try await withThrowingTaskGroup(of: DeckStats.self) { group in
      for name in names {
        group.addTask {
          let deckQuery = "\"deck:\(Self.escapeDeck(name))\""
          async let total = invoke("findCards", ["query": deckQuery], as: [Int].self)
          async let new = invoke("findCards", ["query": "\(deckQuery) is:new"], as: [Int].self)
          let (all, unstarted) = try await (total, new)
          return DeckStats(name: name, total: all.count, started: all.count - unstarted.count)
        }
      }
      var stats: [DeckStats] = []
      for try await stat in group { stats.append(stat) }
      return stats.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
  }

  /// Field names of every note type.
  func noteTypeFields() async throws -> [String: [String]] {
    let models = try await invoke("modelNames", as: [String].self)
    return try await withThrowingTaskGroup(of: (String, [String]).self) { group in
      for model in models {
        group.addTask {
          (model, try await invoke("modelFieldNames", ["modelName": model], as: [String].self))
        }
      }
      var fields: [String: [String]] = [:]
      for try await (model, names) in group { fields[model] = names }
      return fields
    }
  }

  // MARK: Duplicates and Known words

  /// Notes in `decks` whose word field (any of `wordFields`) is exactly `word`. New cards count too.
  func duplicates(
    of word: String, inDecks decks: [String], fields: WordFields
  ) async throws -> [DuplicateHit] {
    let wordFields = Set(fields.wordField.values)
    guard !decks.isEmpty, !wordFields.isEmpty else { return [] }
    let deckClause = decks.map { "\"deck:\(Self.escapeDeck($0))\"" }.joined(separator: " OR ")
    let fieldClause = wordFields.sorted().map { "\"\($0):\(Self.escapeSearch(word))\"" }
      .joined(separator: " OR ")
    let cardIDs = try await invoke(
      "findCards", ["query": "(\(deckClause)) (\(fieldClause))"], as: [Int].self)
    guard !cardIDs.isEmpty else { return [] }
    struct Card: Decodable {
      let deckName: String
      let note: Int
    }
    let cards = try await invoke("cardsInfo", ["cards": cardIDs], as: [Card].self)
    let notes = try await notesInfo(Array(Set(cards.map(\.note))))
    let byID = Dictionary(uniqueKeysWithValues: notes.map { ($0.noteId, $0) })
    var seen = Set<String>()
    return cards.compactMap { card in
      guard let note = byID[card.note], seen.insert("\(card.deckName)|\(card.note)").inserted
      else { return nil }
      let reading = fields.readingField[note.modelName].flatMap { note.fields[$0]?.value }
        .map(KnownWordCleaner.reading(from:))
      return DuplicateHit(deck: card.deckName, reading: reading?.isEmpty == true ? nil : reading)
    }
  }

  /// Known words: the word field of started cards in `startedDecks`, plus every card in `allDecks`.
  func knownWords(startedDecks: [String], allDecks: [String], fields: WordFields) async throws
    -> Set<String>
  {
    func query(_ decks: [String], suffix: String) -> String? {
      guard !decks.isEmpty else { return nil }
      let clause = decks.map { "\"deck:\(Self.escapeDeck($0))\"" }.joined(separator: " OR ")
      return "(\(clause))\(suffix)"
    }
    var noteIDs = Set<Int>()
    for q in [query(startedDecks, suffix: " -is:new"), query(allDecks, suffix: "")].compactMap({
      $0
    }) {
      noteIDs.formUnion(try await invoke("findNotes", ["query": q], as: [Int].self))
    }
    var words = Set<String>()
    let ids = Array(noteIDs)
    for start in stride(from: 0, to: ids.count, by: 1000) {
      for note in try await notesInfo(Array(ids[start..<min(start + 1000, ids.count)])) {
        guard let field = fields.wordField[note.modelName], let value = note.fields[field]?.value
        else { continue }
        let word = KnownWordCleaner.word(from: value)
        if !word.isEmpty { words.insert(word) }
      }
    }
    return words
  }

  // MARK: Adding and the Library

  /// Adds one note to the Kotonoha deck; returns its note ID. Duplicates are checked by the app first.
  func addNote(fields: [String: String]) async throws -> Int {
    let note: [String: Any] = [
      "deckName": deck,
      "modelName": NoteType.name,
      "fields": fields,
      "tags": [NoteType.tag],
      "options": ["allowDuplicate": true],
    ]
    return try await invoke("addNote", ["note": note], as: Int.self)
  }

  /// Every note of Kotonoha's note type, newest first.
  func libraryNotes() async throws -> [LibraryNote] {
    let ids = try await invoke(
      "findNotes", ["query": "\"note:\(Self.escapeSearch(NoteType.name))\""], as: [Int].self)
    var notes: [LibraryNote] = []
    for start in stride(from: 0, to: ids.count, by: 1000) {
      notes += try await notesInfo(Array(ids[start..<min(start + 1000, ids.count)])).map {
        LibraryNote(
          id: $0.noteId, fields: $0.fields.mapValues(\.value), cardCount: $0.cards?.count ?? 0)
      }
    }
    return notes.sorted { $0.id > $1.id }
  }

  func updateNote(id: Int, fields: [String: String]) async throws {
    try await invokeIgnoringResult(
      "updateNoteFields", ["note": ["id": id, "fields": fields] as [String: Any]])
  }

  func deleteNote(id: Int) async throws {
    try await invokeIgnoringResult("deleteNotes", ["notes": [id]])
  }

  func showInAnki(noteID: Int) async throws {
    _ = try await invoke("guiBrowse", ["query": "nid:\(noteID)"], as: [Int].self)
  }

  // MARK: Plumbing

  private struct NoteInfo: Decodable {
    struct Field: Decodable { let value: String }
    let noteId: Int
    let modelName: String
    let fields: [String: Field]
    let cards: [Int]?
  }

  private func notesInfo(_ ids: [Int]) async throws -> [NoteInfo] {
    guard !ids.isEmpty else { return [] }
    return try await invoke("notesInfo", ["notes": ids], as: [NoteInfo].self)
  }

  /// Anki search syntax treats these characters specially inside a quoted term.
  static func escapeSearch(_ text: String) -> String {
    var escaped = ""
    for character in text {
      if "\\\"*_:".contains(character) { escaped.append("\\") }
      escaped.append(character)
    }
    return escaped
  }

  /// Like `escapeSearch`, but keeps `::` so subdeck paths still work.
  static func escapeDeck(_ name: String) -> String {
    var escaped = ""
    for character in name {
      if "\\\"*_".contains(character) { escaped.append("\\") }
      escaped.append(character)
    }
    return escaped
  }

  func invoke<Result: Decodable>(
    _ action: String, _ params: [String: Any] = [:], as _: Result.Type
  ) async throws -> Result {
    try Self.decode(try await send(action, params), as: Result.self)
  }

  /// For actions whose result is `null` on success (updateNoteFields, deleteNotes, …).
  func invokeIgnoringResult(_ action: String, _ params: [String: Any] = [:]) async throws {
    try Self.checkError(try await send(action, params))
  }

  private func send(_ action: String, _ params: [String: Any]) async throws -> Data {
    var request = URLRequest(url: endpoint, timeoutInterval: 30)
    request.httpMethod = "POST"
    request.httpBody = try JSONSerialization.data(withJSONObject: [
      "action": action, "version": 6, "params": params,
    ])
    do {
      return try await session.data(for: request).0
    } catch let error as URLError where error.code == .cancelled {
      // A superseded panel task, not a missing Anki: callers must not report "Anki isn't running".
      throw CancellationError()
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      throw Failure.notRunning
    }
  }

  static func decode<Result: Decodable>(_ data: Data, as _: Result.Type) throws -> Result {
    guard let envelope = try? JSONDecoder().decode(Envelope<Result>.self, from: data) else {
      throw Failure.malformedResponse
    }
    if let error = envelope.error { throw Failure.anki(error) }
    guard let result = envelope.result else { throw Failure.malformedResponse }
    return result
  }

  static func checkError(_ data: Data) throws {
    guard let envelope = try? JSONDecoder().decode(Envelope<Ignored>.self, from: data) else {
      throw Failure.malformedResponse
    }
    if let error = envelope.error { throw Failure.anki(error) }
  }
}

private struct Envelope<Result: Decodable>: Decodable {
  let result: Result?
  let error: String?
}

/// For actions whose result we ignore.
private struct Ignored: Decodable {
  init(from decoder: Decoder) throws {}
}

/// Which field holds the word (and optionally the reading) in each note type.
struct WordFields: Equatable, Sendable {
  var wordField: [String: String] = [:]
  var readingField: [String: String] = [:]

  /// Auto-detects fields for every note type, then applies the user's overrides.
  static func detect(noteTypes: [String: [String]], overrides: [String: String]) -> WordFields {
    var result = WordFields()
    for (model, fields) in noteTypes {
      if let field = overrides[model] ?? detectWord(in: fields) { result.wordField[model] = field }
      if let field = detectReading(in: fields) { result.readingField[model] = field }
    }
    return result
  }

  static func detectWord(in fields: [String]) -> String? {
    let preferred = [
      "Word", "VocabKanji", "Expression", "Vocab", "Vocabulary", "Japanese", "Kanji", "Front",
    ]
    if let exact = preferred.first(where: fields.contains) { return exact }
    return fields.first { name in
      let lower = name.lowercased()
      return ["word", "vocab", "expression"].contains { lower.contains($0) }
    } ?? fields.first
  }

  static func detectReading(in fields: [String]) -> String? {
    let preferred = ["Reading", "VocabFurigana", "VocabKana", "Kana", "Furigana", "Hiragana"]
    if let exact = preferred.first(where: fields.contains) { return exact }
    return fields.first { name in
      let lower = name.lowercased()
      return ["reading", "kana", "furigana"].contains { lower.contains($0) }
    }
  }
}

/// Turns a raw Anki field value into a plain word or reading.
enum KnownWordCleaner {
  /// `<b>稟議</b>`, `稟議[りんぎ]`, `稟議、禀議` → `稟議`.
  static func word(from value: String) -> String {
    let text = stripMarkup(value).replacingOccurrences(
      of: #"\[[^\]]*\]"#, with: "", options: .regularExpression)
    let first = text.split(whereSeparator: { "、,;/・ \n\t".contains($0) }).first.map(String.init)
    return first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
  }

  /// `稟議[りんぎ]` → `りんぎ`; `りんぎ` → `りんぎ`; `せんい<br>Move to` → `せんい`.
  static func reading(from value: String) -> String {
    let text = stripMarkup(value.replacingOccurrences(of: "<br>", with: "\n"))
    if let bracket = text.range(of: #"\[([^\]]*)\]"#, options: .regularExpression) {
      return String(text[bracket].dropFirst().dropLast())
    }
    let firstLine = text.split(separator: "\n").first.map(String.init) ?? ""
    return String(firstLine.prefix { $0.isHiragana || $0 == "ー" || ("ァ"..."ヺ").contains($0) })
  }

  private static func stripMarkup(_ value: String) -> String {
    value.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
      .replacingOccurrences(of: "&nbsp;", with: " ")
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
