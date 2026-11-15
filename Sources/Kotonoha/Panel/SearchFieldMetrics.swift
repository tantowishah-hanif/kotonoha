import AppKit

/// Sizes the search editor from its text (a plain measurement, so no layout feedback loop).
@MainActor
enum SearchFieldMetrics {
  static let maxLines = 3
  /// NSTextView's default line fragment padding: the text starts this far in.
  static let textInset: CGFloat = 5
  /// 460 panel − 2×16 padding − 2×10 field padding − 16 icon − 2×8 spacing − 16 clear button − 2×inset.
  static let textWidth: CGFloat = 330

  // Measured once: this runs on every keystroke.
  private static let font = NSFont.preferredFont(forTextStyle: .title3)
  private static let lineHeight = NSLayoutManager().defaultLineHeight(for: font)

  static func lines(for text: String) -> Int {
    guard !text.isEmpty else { return 1 }
    let rect = (text as NSString).boundingRect(
      with: CGSize(width: textWidth, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
    return min(maxLines, max(1, Int((rect.height / lineHeight).rounded(.up))))
  }

  static func height(for text: String) -> CGFloat {
    CGFloat(lines(for: text)) * lineHeight
  }
}
