import Foundation
import Observation

/// The Library: every note of Kotonoha's note type, read and written live through AnkiConnect (ADR 0001).
@MainActor
@Observable
final class LibraryModel {
  enum State: Equatable {
    case loading
    case loaded
    case failed(String)
  }

  /// The editable fields of the selected note, as plain text (Anki stores HTML).
  struct Draft: Equatable {
    var meaning = ""
    var example = ""
    var exampleEN = ""
    var hint = ""
    var enToJp = false
  }

  var notes: [AnkiClient.LibraryNote] = []
  var search = ""
  var selectedID: Int?
  var draft = Draft()
  var state: State = .loading
  var message: String?

  private let anki: AnkiClient

  init(anki: AnkiClient) {
    self.anki = anki
  }

  var filtered: [AnkiClient.LibraryNote] {
    let query = search.trimmingCharacters(in: .whitespaces)
    guard !query.isEmpty else { return notes }
    return notes.filter { note in
      ["Word", "Reading", "Meaning"].contains {
        AnkiNote.plainText(note.field($0)).localizedCaseInsensitiveContains(query)
      }
    }
  }

  var selected: AnkiClient.LibraryNote? { notes.first { $0.id == selectedID } }

  var hasChanges: Bool {
    guard let selected else { return false }
    return draft != Self.draft(for: selected)
  }

  /// Loads overlap (⌘R, opening the window, after Save); only the latest one may apply its result.
  private var loadGeneration = 0

  func load() async {
    loadGeneration += 1
    let generation = loadGeneration
    state = .loading
    do {
      let loaded = try await anki.libraryNotes()
      guard generation == loadGeneration else { return }
      notes = loaded
      state = .loaded
      if selected == nil {
        select(notes.first?.id)
      } else if let selected {
        draft = Self.draft(for: selected)
      }
    } catch {
      guard generation == loadGeneration else { return }
      state = .failed(tr((error as? AnkiClient.Failure)?.message ?? error.localizedDescription))
    }
  }

  func select(_ id: Int?) {
    selectedID = id
    message = nil
    draft = selected.map(Self.draft(for:)) ?? Draft()
  }

  static func draft(for note: AnkiClient.LibraryNote) -> Draft {
    Draft(
      meaning: AnkiNote.plainText(note.field("Meaning")),
      example: AnkiNote.plainText(note.field("Example"), keepBold: true),
      exampleEN: AnkiNote.plainText(note.field("ExampleEN")),
      hint: AnkiNote.plainText(note.field("Hint")),
      enToJp: !note.field("ENJP").isEmpty)
  }

  /// Saves edited fields; ticking EN→JP adds that card (removing a direction is done in Anki).
  func save() async {
    guard let selected, hasChanges else { return }
    guard
      draft.example.isEmpty || BoldExample.split(draft.example) != nil
        || !draft.example.contains("<b>")
    else {
      message = tr("Keep exactly one <b>…</b> around the word in the example.")
      return
    }
    var fields = [
      "Meaning": AnkiNote.escape(draft.meaning),
      "Example": AnkiNote.exampleHTML(draft.example),
      "ExampleEN": AnkiNote.escape(draft.exampleEN),
      "Hint": AnkiNote.escape(draft.hint),
    ]
    if draft.enToJp { fields["ENJP"] = "y" }
    do {
      try await anki.updateNote(id: selected.id, fields: fields)
      message = tr("Saved.")
      await load()
    } catch {
      message = tr((error as? AnkiClient.Failure)?.message ?? error.localizedDescription)
    }
  }

  func delete() async {
    guard let selected else { return }
    do {
      try await anki.deleteNote(id: selected.id)
      let index = filtered.firstIndex { $0.id == selected.id } ?? 0
      notes.removeAll { $0.id == selected.id }
      let remaining = filtered
      select(remaining.isEmpty ? nil : remaining[min(index, remaining.count - 1)].id)
    } catch {
      message = tr((error as? AnkiClient.Failure)?.message ?? error.localizedDescription)
    }
  }

  func showInAnki() async {
    guard let selected else { return }
    try? await anki.showInAnki(noteID: selected.id)
  }
}
