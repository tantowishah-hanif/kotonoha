import AppKit
import SwiftUI

/// The panel's search box: a TextKit 1 text view. SwiftUI's TextField/TextEditor use TextKit 2, which
/// balances wrapped lines (19/18/19 characters instead of filling 24/25/7), leaving a wide empty margin on the
/// right for long Japanese sentences; TextKit 1 fills each line. Return submits; Shift-Return adds a line break.
struct SearchTextView: NSViewRepresentable {
  @Binding var text: String
  /// Whether the input method is composing (marked text not yet committed, so not in `text`).
  @Binding var isComposing: Bool
  var onSubmit: () -> Void
  /// Tab: returns whether it moved focus elsewhere (the word list); otherwise Tab behaves as usual.
  var onTab: () -> Bool = { false }

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  func makeNSView(context: Context) -> NSScrollView {
    let textView = ComposingTextView(usingTextLayoutManager: false)
    textView.delegate = context.coordinator
    textView.onComposingChange = { [weak coordinator = context.coordinator] composing in
      coordinator?.parent.isComposing = composing
    }
    textView.onCommittedTextChange = { [weak coordinator = context.coordinator] text in
      coordinator?.parent.text = text
    }
    textView.font = NSFont.preferredFont(forTextStyle: .title3)
    textView.isRichText = false
    textView.allowsUndo = true
    textView.drawsBackground = false
    textView.textContainerInset = .zero
    textView.textContainer?.lineFragmentPadding = SearchFieldMetrics.textInset
    textView.textContainer?.widthTracksTextView = true
    textView.isVerticallyResizable = true
    textView.isHorizontallyResizable = false
    textView.autoresizingMask = [.width]
    for off in [
      \NSTextView.isAutomaticQuoteSubstitutionEnabled, \.isAutomaticDashSubstitutionEnabled,
      \.isAutomaticTextReplacementEnabled, \.isContinuousSpellCheckingEnabled,
      \.isGrammarCheckingEnabled,
    ] {
      textView[keyPath: off] = false
    }
    textView.string = text

    let scrollView = NSScrollView()
    scrollView.documentView = textView
    scrollView.drawsBackground = false
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.borderType = .noBorder
    // Focus the box when the panel opens, so typing replaces nothing by surprise but starts right away.
    DispatchQueue.main.async { textView.window?.makeFirstResponder(textView) }
    return scrollView
  }

  func updateNSView(_ scrollView: NSScrollView, context: Context) {
    context.coordinator.parent = self
    guard let textView = scrollView.documentView as? NSTextView else { return }
    // Don't overwrite while the input method is composing (marked text), or edits would be lost.
    if textView.string != text, !textView.hasMarkedText() {
      textView.string = text
      // The earlier typing's undo steps point at text that's gone: ⌘Z would throw or splice in old text.
      textView.undoManager?.removeAllActions()
    }
  }

  @MainActor
  final class Coordinator: NSObject, NSTextViewDelegate {
    var parent: SearchTextView

    init(_ parent: SearchTextView) { self.parent = parent }

    func textDidChange(_ notification: Notification) {
      guard let textView = notification.object as? NSTextView else { return }
      parent.text = textView.string
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
      if selector == #selector(NSResponder.insertTab(_:)) { return parent.onTab() }
      guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
      if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
        textView.insertNewlineIgnoringFieldEditor(nil)
      } else {
        parent.onSubmit()
      }
      return true
    }
  }
}

/// Reports marked-text changes: the delegate's textDidChange doesn't fire while the input method composes.
final class ComposingTextView: NSTextView {
  var onComposingChange: (Bool) -> Void = { _ in }
  /// Marked text typed over a selection removes the selected text, also without a textDidChange.
  var onCommittedTextChange: (String) -> Void = { _ in }

  /// The text without the input method's marked (not yet committed) part.
  var committedText: String {
    guard hasMarkedText() else { return string }
    return (string as NSString).replacingCharacters(in: markedRange(), with: "")
  }

  override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
    let before = committedText
    super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    markedTextChanged(committedBefore: before)
  }

  override func unmarkText() {
    let before = committedText
    super.unmarkText()
    markedTextChanged(committedBefore: before)
  }

  private func markedTextChanged(committedBefore: String) {
    let committed = committedText
    if committed != committedBefore { onCommittedTextChange(committed) }
    onComposingChange(hasMarkedText())
  }
}
