import AppKit
import CoreText
import Testing

@testable import Kotonoha

struct TextRecognizerTests {
  struct Rendering: Sendable, CustomTestStringConvertible {
    let lines: [String]
    let expected: String
    var whiteOnBlack = false
    var testDescription: String {
      lines.joined(separator: " / ") + (whiteOnBlack ? " (subtitle)" : "")
    }
  }

  @Test(arguments: [
    Rendering(lines: ["会議を確認しました"], expected: "会議を確認しました"),
    Rendering(lines: ["会議を", "確認しました"], expected: "会議を確認しました"),
    Rendering(lines: ["Slackで共有"], expected: "Slackで共有"),
    Rendering(lines: ["会議を確認しました"], expected: "会議を確認しました", whiteOnBlack: true),
  ])
  func recognizesRenderedText(rendering: Rendering) async throws {
    let image = try Self.render(rendering.lines, whiteOnBlack: rendering.whiteOnBlack)
    #expect(try await TextRecognizer.recognize(image) == rendering.expected)
  }

  @Test func blankImageGivesEmptyText() async throws {
    let image = try Self.render([])
    #expect(try await TextRecognizer.recognize(image) == "")
  }

  @Test func cancelledBeforeStartThrowsCancellation() async throws {
    let image = try Self.render(["会議を確認しました"])
    let task = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return try await TextRecognizer.recognize(image)
    }
    await #expect(throws: CancellationError.self) { try await task.value }
  }

  @Test func captionRecognitionIsFast() async throws {
    let image = try Self.render(["今日の会議で新しい企画を確認しました"], whiteOnBlack: true)
    let clock = ContinuousClock()
    var text = ""
    let elapsed = try await clock.measure { text = try await TextRecognizer.recognize(image) }
    print("TextRecognizer: caption recognized in \(elapsed)")
    #expect(text == "今日の会議で新しい企画を確認しました")
    #expect(elapsed < .seconds(3))
  }

  @Test(arguments: [
    (["会議を", "確認しました"], "会議を確認しました"),
    (["「会議」", "です。"], "「会議」です。"),
    (["コーヒー", "ください"], "コーヒーください"),
    (["Slackで", "共有"], "Slackで共有"),
    (["Please check", "the meeting"], "Please check the meeting"),
    (["会議 meeting", "notes"], "会議 meeting notes"),
    (["meeting", "会議"], "meeting 会議"),
    (["会議", "Slack"], "会議 Slack"),
    (["  会議を  ", "", "   ", "確認\n"], "会議を確認"),
    ([], ""),
  ])
  func joinsLines(lines: [String], expected: String) {
    #expect(TextRecognizer.joinLines(lines) == expected)
  }

  @Test func readsRowsTopToBottomThenLeftToRight() {
    let lines: [(text: String, box: CGRect)] = [
      ("bottom", CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.1)),
      ("right", CGRect(x: 0.6, y: 0.52, width: 0.3, height: 0.1)),
      ("top", CGRect(x: 0.3, y: 0.8, width: 0.5, height: 0.1)),
      ("left", CGRect(x: 0.1, y: 0.5, width: 0.3, height: 0.1)),
    ]
    #expect(TextRecognizer.readingOrder(lines) == ["top", "left", "right", "bottom"])
  }

  /// Draws each line with Hiragino Sans at caption size, one under the other.
  private static func render(_ lines: [String], whiteOnBlack: Bool = false) throws -> CGImage {
    let fontSize: CGFloat = 48
    let lineHeight = fontSize * 1.6
    let width = 1200
    let height = Int(lineHeight * CGFloat(max(lines.count, 1)) + fontSize)
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(whiteOnBlack ? .black : .white)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let font = try #require(NSFont(name: "Hiragino Sans W3", size: fontSize))
    for (index, line) in lines.enumerated() {
      let text = NSAttributedString(
        string: line,
        attributes: [.font: font, .foregroundColor: whiteOnBlack ? NSColor.white : NSColor.black])
      context.textPosition = CGPoint(
        x: fontSize / 2, y: CGFloat(height) - lineHeight * CGFloat(index + 1))
      CTLineDraw(CTLineCreateWithAttributedString(text), context)
    }
    return try #require(context.makeImage())
  }
}
