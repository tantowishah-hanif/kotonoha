import AppKit
import Foundation
import Testing

@testable import Kotonoha

@MainActor
@Suite struct ExtractionTests {
  @Test func sentenceOpensTheExtractionList() throws {
    let app = try makeApp()
    let m = PanelModel(app: app)
    m.open(with: "稟議の確認が必要です。")
    guard case .sentence(let candidates, _) = m.lookup else {
      Issue.record("expected a sentence, got \(m.lookup)")
      return
    }
    #expect(candidates.map(\.word) == ["稟議", "確認", "必要"])  // の and する-like grammar skipped
    #expect(try #require(m.metrics.lookup) < .milliseconds(200))
    #expect(app.history.entries.isEmpty)  // sentences are never saved
  }

  @Test func defaultSelectionSkipsKnownAndInAnkiAndIsCapped() {
    let words = ["一", "二", "三", "四", "五", "六", "七"].map {
      WordExtractor.Candidate(surface: $0, word: $0, reading: $0, meaning: "")
    }
    let status: [String: PanelModel.CandidateStatus] = [
      words[0].id: .inAnki(deck: "N3"), words[1].id: .known,
    ]
    let selected = PanelModel.defaultSelection(words, status: status, known: [])
    #expect(!selected.contains(words[0].id) && !selected.contains(words[1].id))
    #expect(selected.count == PanelModel.maxWordsToOpen)
  }

  @Test func selectionIsLimited() throws {
    let m = PanelModel(app: try makeApp())
    m.open(with: "稟議の確認が必要です。")
    guard case .sentence(let candidates, _) = m.lookup else {
      Issue.record("expected the sentence's words, got \(m.lookup)")
      return
    }
    m.selectedCandidates = Set(["a", "b", "c", "d", "e"])
    m.toggle(candidates[0])
    #expect(m.selectedCandidates.count == PanelModel.maxWordsToOpen)  // full: no sixth
  }

  @Test func tooLongOrEnglishSentencesAreBlocked() throws {
    let m = PanelModel(app: try makeApp())
    m.open(with: String(repeating: "稟議の確認が必要です。", count: 40))
    guard case .blocked = m.lookup else {
      Issue.record("expected blocked for a very long text, got \(m.lookup)")
      return
    }
    m.open(with: "Please check the approval request.")
    #expect(m.lookup == .blocked(tr("Japanese words only.")))
  }
}
