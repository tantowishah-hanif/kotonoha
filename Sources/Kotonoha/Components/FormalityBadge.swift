import SwiftUI

struct FormalityBadge: View {
  let level: FormalityLevel

  var body: some View {
    Text(tr(level.rawValue))
      .font(.caption.weight(.semibold))
      .padding(.horizontal, 8)
      .padding(.vertical, 2)
      .background(Capsule().strokeBorder(color))
      .foregroundStyle(color)
      .fixedSize()
  }

  private var color: Color {
    switch level {
    case .casual: .green
    case .neutral: .secondary
    case .polite: .blue
    case .humble: .purple
    case .respectful: .pink
    }
  }
}
