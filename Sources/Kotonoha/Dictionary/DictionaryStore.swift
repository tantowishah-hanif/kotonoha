import Foundation
import SQLite3

/// Read-only access to the local JMdict/JMnedict SQLite file built by scripts/build-dictionary.py.
final class DictionaryStore: @unchecked Sendable {
  enum Failure: Error, Equatable {
    case missing(path: String)
    case unreadable(String)

    var message: String {
      switch self {
      case .missing:
        "Dictionary not installed. Run scripts/install.sh (or scripts/build-dictionary.py)."
      case .unreadable(let detail): "Dictionary can't be read: \(detail)"
      }
    }
  }

  static var defaultURL: URL {
    URL.applicationSupportDirectory.appending(path: "Kotonoha/dictionary.sqlite")
  }

  // Serialized by `lock`: SQLite handles must not be used from two threads at once.
  private let db: OpaquePointer
  private let lock = NSLock()

  init(url: URL = DictionaryStore.defaultURL) throws {
    guard FileManager.default.fileExists(atPath: url.path) else {
      throw Failure.missing(path: url.path)
    }
    var handle: OpaquePointer?
    guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let handle
    else {
      let detail = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
      sqlite3_close(handle)
      throw Failure.unreadable(detail)
    }
    db = handle
  }

  deinit { sqlite3_close(db) }

  /// Entries that have `form` as a kanji or kana form, common entries first.
  func entries(forForm form: String) -> [DictionaryEntry] {
    let sql = """
      SELECT e.id, e.common, e.data FROM forms f JOIN entries e ON e.id = f.entry_id
      WHERE f.text = ? ORDER BY e.common DESC, e.id
      """
    return query(sql, form) { statement in
      guard let data = sqlite3_column_text(statement, 2) else { return nil }
      guard var entry = try? JSONDecoder().decode(DictionaryEntry.self, from: Data(cString: data))
      else { return nil }
      entry.id = Int(sqlite3_column_int64(statement, 0))
      entry.isCommon = sqlite3_column_int(statement, 1) != 0
      return entry
    }
  }

  /// The entry's definitions in `language` (a `definitions` language code such as "ja"). Empty when it has
  /// none, or when the file predates the table (built before Japanese definitions were added).
  func definitionSenses(entryID: Int, language: String) -> [String] {
    let sql = "SELECT senses FROM definitions WHERE entry_id = ? AND lang = ?"
    let json = query(sql, String(entryID), language) { statement in
      sqlite3_column_text(statement, 0).map { Data(cString: $0) }
    }.first
    return json.flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
  }

  /// Whether the file has any definitions in `language` (older files don't).
  func hasDefinitions(language: String) -> Bool {
    !query("SELECT 1 FROM definitions WHERE lang = ? LIMIT 1", language) { _ in true }.isEmpty
  }

  /// JMnedict name type ("surname", "company", …) if `text` is a known name.
  func nameType(of text: String) -> String? {
    query("SELECT type FROM names WHERE text = ?", text) { statement in
      sqlite3_column_text(statement, 0).map { String(cString: $0) }
    }.first
  }

  private func query<Row>(
    _ sql: String, _ arguments: String..., row: (OpaquePointer) -> Row?
  ) -> [Row] {
    lock.lock()
    defer { lock.unlock() }
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
      return []
    }
    defer { sqlite3_finalize(statement) }
    for (index, argument) in arguments.enumerated() {
      sqlite3_bind_text(
        statement, Int32(index + 1), argument, -1,
        unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    }
    var rows: [Row] = []
    while sqlite3_step(statement) == SQLITE_ROW {
      if let value = row(statement) { rows.append(value) }
    }
    return rows
  }
}

extension Data {
  fileprivate init(cString pointer: UnsafePointer<UInt8>) {
    self.init(
      bytes: pointer, count: strlen(UnsafeRawPointer(pointer).assumingMemoryBound(to: CChar.self)))
  }
}
