import Foundation
import Observation

/// Explanation language for Meaning and the AI-written parts (feature: Japanese explanation mode).
enum ExplanationLanguage: String, Codable, CaseIterable, Sendable {
  case english
  case japanese
}

/// One looked-up Word with its finished Explanation (see GLOSSARY.md: History ≠ Library).
struct HistoryEntry: Codable, Equatable, Identifiable, Sendable {
  var id = UUID()
  var explanation: Explanation
  /// Whether the Example was written by AI (an i+1 example or Ask AI), so reopening needs no Claude call.
  var aiExample: Bool
  var language: ExplanationLanguage
  var lastLookedUp: Date
  var lookups: Int

  var word: String { explanation.dictionaryForm }
  var reading: String { explanation.reading }

  static func key(word: String, reading: String, language: ExplanationLanguage) -> String {
    "\(word)|\(reading)|\(language.rawValue)"
  }
  var key: String { Self.key(word: word, reading: reading, language: language) }
}

/// Every looked-up Word, kept on this Mac until cleared, newest first. Words only, never sentences.
@MainActor
@Observable
final class HistoryStore {
  private(set) var entries: [HistoryEntry] = []
  private let url: URL?
  private var saveTask: Task<Void, Never>?

  static var defaultURL: URL {
    URL.applicationSupportDirectory.appending(path: "Kotonoha/history.json")
  }

  /// `url: nil` keeps History in memory only (tests).
  init(url: URL? = HistoryStore.defaultURL) {
    self.url = url
    if let url, let data = try? Data(contentsOf: url) {
      entries = (try? JSONDecoder().decode([HistoryEntry].self, from: data)) ?? []
    }
  }

  func find(word: String, reading: String, language: ExplanationLanguage) -> HistoryEntry? {
    let key = HistoryEntry.key(word: word, reading: reading, language: language)
    return entries.first { $0.key == key }
  }

  /// Finds a word looked up with Ask AI (not in the dictionary), whatever its reading.
  func find(word: String, language: ExplanationLanguage) -> HistoryEntry? {
    entries.first { $0.word == word && $0.language == language }
  }

  /// Adds or refreshes an entry and moves it to the top. An AI example is never replaced by a non-AI one.
  func record(_ explanation: Explanation, aiExample: Bool, language: ExplanationLanguage) {
    let key = HistoryEntry.key(
      word: explanation.dictionaryForm, reading: explanation.reading, language: language)
    if let index = entries.firstIndex(where: { $0.key == key }) {
      var entry = entries.remove(at: index)
      if aiExample || !entry.aiExample {
        entry.explanation = explanation
        entry.aiExample = aiExample
      }
      entry.lastLookedUp = .now
      entry.lookups += 1
      entries.insert(entry, at: 0)
    } else {
      entries.insert(
        HistoryEntry(
          explanation: explanation, aiExample: aiExample, language: language, lastLookedUp: .now,
          lookups: 1), at: 0)
    }
    scheduleSave()
  }

  func remove(id: UUID) {
    entries.removeAll { $0.id == id }
    scheduleSave()
  }

  func clear() {
    entries.removeAll()
    scheduleSave()
  }

  func search(_ query: String) -> [HistoryEntry] {
    let query = query.trimmingCharacters(in: .whitespaces)
    guard !query.isEmpty else { return entries }
    return entries.filter {
      $0.word.localizedCaseInsensitiveContains(query) || $0.reading.contains(query)
        || $0.explanation.meaningEn.localizedCaseInsensitiveContains(query)
    }
  }

  /// Coalesces rapid changes into one write, off the main thread.
  private func scheduleSave() {
    guard let url else { return }
    saveTask?.cancel()
    let snapshot = entries
    saveTask = Task.detached(priority: .utility) {
      try? await Task.sleep(for: .milliseconds(300))
      guard !Task.isCancelled else { return }
      try? FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
    }
  }

  /// Writes pending changes now (on quit and in tests).
  func flush() {
    saveTask?.cancel()
    guard let url else { return }
    try? FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? JSONEncoder().encode(entries).write(to: url, options: .atomic)
  }
}
