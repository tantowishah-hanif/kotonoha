import AppKit
import Foundation
import Testing

@testable import Kotonoha

@MainActor
@Suite struct SearchPlaceholderTests {
  @Test func hiddenWhileTheInputMethodComposes() throws {
    let m = PanelModel(app: try makeApp())
    #expect(m.showsPlaceholder)
    m.isComposing = true
    #expect(!m.showsPlaceholder)
    m.isComposing = false
    m.copiedText = "検討"
    #expect(!m.showsPlaceholder)
  }

  @Test func textViewReportsMarkedText() {
    let textView = ComposingTextView(usingTextLayoutManager: false)
    var composing = false
    textView.onComposingChange = { composing = $0 }
    func mark(_ text: String) {
      textView.setMarkedText(
        text, selectedRange: NSRange(location: text.count, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
    }
    mark("ひ")
    #expect(composing)
    textView.unmarkText()  // committed
    #expect(!composing)
    mark("ど")
    #expect(composing)
    mark("")  // cancelled
    #expect(!composing)
  }

  @Test func markedTextOverASelectionReportsTheSelectionRemoved() {
    let textView = ComposingTextView(usingTextLayoutManager: false)
    textView.string = "検討"
    var reported: [String] = []
    textView.onCommittedTextChange = { reported.append($0) }
    func mark(_ text: String) {
      textView.setMarkedText(
        text, selectedRange: NSRange(location: text.count, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
    }
    textView.selectAll(nil)
    mark("か")
    #expect(reported == [""])
    #expect(textView.committedText == "")
    mark("")  // cancelled: the word stays gone
    #expect(reported == [""])
    #expect(textView.string == "")
  }

  @Test func markedTextAfterTheTextReportsNothing() {
    let textView = ComposingTextView(usingTextLayoutManager: false)
    textView.string = "検討"
    var reported: [String] = []
    textView.onCommittedTextChange = { reported.append($0) }
    textView.setMarkedText(
      "か", selectedRange: NSRange(location: 1, length: 0),
      replacementRange: NSRange(location: NSNotFound, length: 0))
    #expect(reported.isEmpty)
    #expect(textView.committedText == "検討")
  }
}
