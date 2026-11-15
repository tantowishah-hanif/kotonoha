import AppKit
import Foundation
import Testing

@testable import Kotonoha

@MainActor
func makeApp(ai: Bool = false, keepHistory: Bool = true) throws -> AppState {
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

let aiExplanation = Explanation(
  isWord: true, reason: "", dictionaryForm: "検討", reading: "けんとう", meaningEn: "consideration",
  hint: "examine before deciding", usage: "", scenarios: [],
  example: .init(ja: "来週、仕様を<b>検討</b>します。", en: "We'll examine the spec next week."),
  formalityLevel: .neutral, formalityNote: "")

/// Records every text it is asked to translate; status and result are configurable.
actor RecordingTranslator: SentenceTranslator {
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
