import Foundation

/// The states a panel moves through; the views switch over these.
extension PanelModel {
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

  /// Why a Screen lookup opened an empty panel, shown in place of the empty state until a lookup runs.
  enum Notice: Equatable {
    /// Screen lookup lacks the Screen Recording permission: offers to open System Settings.
    case screenRecordingPermission
    case message(String)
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
    /// A katakana word JMdict doesn't have; opening it offers Ask AI (on a click only).
    case notInDictionary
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
}
