import Foundation

extension String {
  /// Without chat emoji codes (`:dogeza_neko1:`, `:big_kansha:`), which Slack copies as text. At least one
  /// letter is required, so times like `20:00` or `10:30:00` stay.
  var removingEmojiShortcodes: String {
    replacing(/:(?=[a-z0-9_+\-]*[a-z])[a-z0-9_+\-]+:/.ignoresCase(), with: "")
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
