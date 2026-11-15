import SwiftUI

/// An Example sentence with its `<b>…</b>` word in bold accent; anything else shows as plain text.
struct BoldExampleText: View {
  let sentence: String

  init(_ sentence: String) { self.sentence = sentence }

  var body: some View {
    Text(Self.attributed(sentence)).font(.title3)
  }

  static func attributed(_ sentence: String) -> AttributedString {
    guard let parts = BoldExample.split(sentence) else {
      return AttributedString(BoldExample.plain(sentence))
    }
    var bold = AttributedString(parts.bold)
    bold.font = .title3.bold()
    bold.foregroundColor = .orange
    return AttributedString(parts.before) + bold + AttributedString(parts.after)
  }
}
