import SwiftUI

/// A small outlined tag: where the example came from, or a word's status.
struct SourceTag: View {
  let text: String
  init(_ text: String) { self.text = text }

  var body: some View {
    Text(text).font(.caption2).foregroundStyle(.secondary)
      .padding(.horizontal, 6).padding(.vertical, 1)
      .background(Capsule().strokeBorder(.secondary.opacity(0.4)))
      .fixedSize()
  }
}
