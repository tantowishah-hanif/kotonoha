import Foundation
import SQLite3

@testable import Kotonoha

/// Builds a tiny dictionary with the same schema scripts/build-dictionary.py produces.
/// `definitions`: Japanese definitions by entry id (the `definitions` table, language "ja").
func makeStore(
  entries: [(id: Int, common: Bool, json: String)], names: [String: String] = [:],
  definitions: [Int: [String]] = [:]
)
  throws -> DictionaryStore
{
  let url = FileManager.default.temporaryDirectory.appending(
    path: "kb-dict-\(UUID().uuidString).sqlite")
  var db: OpaquePointer?
  sqlite3_open(url.path, &db)
  defer { sqlite3_close(db) }
  func exec(_ sql: String) { sqlite3_exec(db, sql, nil, nil, nil) }
  exec(
    """
    CREATE TABLE entries(id INTEGER PRIMARY KEY, common INTEGER NOT NULL, data TEXT NOT NULL);
    CREATE TABLE forms(text TEXT NOT NULL, entry_id INTEGER NOT NULL);
    CREATE TABLE names(text TEXT PRIMARY KEY, type TEXT NOT NULL) WITHOUT ROWID;
    CREATE TABLE definitions(
      entry_id INTEGER NOT NULL, lang TEXT NOT NULL, senses TEXT NOT NULL, PRIMARY KEY (entry_id, lang)
    ) WITHOUT ROWID;
    """)
  for entry in entries {
    let escaped = entry.json.replacingOccurrences(of: "'", with: "''")
    exec("INSERT INTO entries VALUES (\(entry.id), \(entry.common ? 1 : 0), '\(escaped)')")
    let decoded = try JSONDecoder().decode(DictionaryEntry.self, from: Data(entry.json.utf8))
    for form in Set(decoded.kanji + decoded.readings.map(\.text)) {
      exec("INSERT INTO forms VALUES ('\(form)', \(entry.id))")
    }
  }
  for (id, senses) in definitions {
    let json = String(decoding: try JSONEncoder().encode(senses), as: UTF8.self)
    exec(
      "INSERT INTO definitions VALUES (\(id), 'ja', '\(json.replacingOccurrences(of: "'", with: "''"))')"
    )
  }
  for (text, type) in names { exec("INSERT INTO names VALUES ('\(text)', '\(type)')") }
  return try DictionaryStore(url: url)
}

func entry(
  _ kanji: [String], _ readings: [(String, [String])], pos: [String], misc: [String] = [],
  glosses: [String], example: (form: String, ja: String, en: String)? = nil
) -> String {
  let k = kanji.map { "\"\($0)\"" }.joined(separator: ",")
  let r = readings.map { reading in
    "{\"t\":\"\(reading.0)\",\"k\":[\(reading.1.map { "\"\($0)\"" }.joined(separator: ","))]}"
  }.joined(separator: ",")
  let p = pos.map { "\"\($0)\"" }.joined(separator: ",")
  let m = misc.map { "\"\($0)\"" }.joined(separator: ",")
  let g = glosses.map { "\"\($0)\"" }.joined(separator: ",")
  let x =
    example.map { ",\"x\":[{\"w\":\"\($0.form)\",\"ja\":\"\($0.ja)\",\"en\":\"\($0.en)\"}]" } ?? ""
  return
    "{\"k\":[\(k)],\"r\":[\(r)],\"s\":[{\"p\":[\(p)],\"m\":[\(m)],\"g\":[\(g)],\"ak\":[\"*\"],\"ar\":[\"*\"]\(x)}]}"
}

/// Polls until `condition` holds (or the timeout passes): for asserting that debounced work has happened,
/// without fixed sleeps that flake when tests run in parallel.
@MainActor
func eventually(timeout: Duration = .seconds(2), _ condition: @MainActor () -> Bool) async -> Bool {
  let deadline = ContinuousClock.now + timeout
  while ContinuousClock.now < deadline {
    if condition() { return true }
    try? await Task.sleep(for: .milliseconds(20))
  }
  return condition()
}

/// Settings in a throwaway defaults domain, pointed at a closed port so tests never reach the user's Anki
/// (a real AnkiConnect would otherwise get Kotonoha's deck created by any test that refreshes Anki).
@MainActor
func testSettings() -> AppSettings {
  let defaults = testDefaults()
  defaults.set("http://127.0.0.1:9", forKey: "AnkiConnectURL")
  return AppSettings(defaults: defaults)
}

/// A throwaway defaults domain in the temporary directory. A plain suite name would leave a plist in
/// ~/Library/Preferences for every test (removePersistentDomain empties it but keeps the file); a suite
/// named by an absolute path is stored at that path instead.
func testDefaults() -> UserDefaults {
  let path = FileManager.default.temporaryDirectory.appending(path: "kb-test-\(UUID())").path
  guard let defaults = UserDefaults(suiteName: path) else {
    preconditionFailure("UserDefaults rejected the suite \(path)")
  }
  return defaults
}

/// The repository root (where Package.swift is), found from this file so tests can read docs and sources.
func repositoryRoot(from file: String = #filePath) -> URL {
  var url = URL(filePath: file).deletingLastPathComponent()
  while !FileManager.default.fileExists(atPath: url.appending(path: "Package.swift").path) {
    url.deleteLastPathComponent()
  }
  return url
}
