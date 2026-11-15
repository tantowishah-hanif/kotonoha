import Foundation

/// Known words cached on disk so i+1 examples don't re-read thousands of notes from Anki each time.
struct KnownWordsCache: Codable, Equatable, Sendable {
  var words: [String]
  var updated: Date
  /// Identifies the deck choices the list was built from; a change invalidates the cache.
  var source: String

  static var url: URL {
    URL.applicationSupportDirectory.appending(path: "Kotonoha/known-words.json")
  }

  static func source(started: [String], all: [String]) -> String {
    "started:\(started.sorted().joined(separator: "|"))\nall:\(all.sorted().joined(separator: "|"))"
  }

  static func load(from url: URL = url) -> KnownWordsCache? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(KnownWordsCache.self, from: data)
  }

  func save(to url: URL = url) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(self).write(to: url, options: .atomic)
  }

  func isFresh(for source: String, now: Date = .now) -> Bool {
    self.source == source && now.timeIntervalSince(updated) < 24 * 60 * 60
  }
}
