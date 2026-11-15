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
}
