import AppKit
import CoreText

/// Text drawn into an image, standing in for a screen capture in the end-to-end run and tests: real capture
/// would show the Screen Recording prompt.
enum TextImage {
  /// Each line in Hiragino Sans, one under the other; a blank image without lines.
  static func render(
    _ lines: [String], fontSize: CGFloat = 48, width: Int = 1200, whiteOnBlack: Bool = false
  ) -> CGImage? {
    let lineHeight = fontSize * 1.6
    let height = Int(lineHeight * CGFloat(max(lines.count, 1)) + fontSize)
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let font = NSFont(name: "Hiragino Sans W3", size: fontSize)
    else { return nil }
    context.setFillColor(whiteOnBlack ? .black : .white)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    for (index, line) in lines.enumerated() {
      let text = NSAttributedString(
        string: line,
        attributes: [.font: font, .foregroundColor: whiteOnBlack ? NSColor.white : NSColor.black])
      context.textPosition = CGPoint(
        x: fontSize / 2, y: CGFloat(height) - lineHeight * CGFloat(index + 1))
      CTLineDraw(CTLineCreateWithAttributedString(text), context)
    }
    return context.makeImage()
  }
}
