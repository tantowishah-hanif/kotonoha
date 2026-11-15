import SwiftUI

/// Small rounded key-cap hint shown next to actions.
struct KeyHint: View {
  let keys: String
  var onAccent = false

  init(_ keys: String, onAccent: Bool = false) {
    self.keys = keys
    self.onAccent = onAccent
  }

  var body: some View {
    Text(keys)
      .font(.system(size: 10, weight: .medium))
      .padding(.horizontal, 5)
      .padding(.vertical, 1)
      .background(
        RoundedRectangle(cornerRadius: 4).fill(
          onAccent ? .white.opacity(0.2) : .secondary.opacity(0.12))
      )
      .opacity(onAccent ? 0.9 : 0.8)
  }
}
