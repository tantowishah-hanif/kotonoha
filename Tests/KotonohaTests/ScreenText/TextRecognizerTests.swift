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

  @Test(arguments: [
    Furigana(
      base: "会議の資料を共有しました", ruby: [("かいぎ", 10), ("しりょう", 210)], expected: "会議の資料を共有しました"),
    Furigana(base: "勉強しています", ruby: [("べんきょう", 10)], expected: "勉強しています", whiteOnBlack: true),
  ])
  func furiganaIsLeftOut(furigana: Furigana) async throws {
    let image = try #require(furigana.render())
    #expect(try await TextRecognizer.recognize(image) == furigana.expected)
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
    (["meeting", "会議"], "meeting会議"),
    (["会議", "Slack"], "会議Slack"),
    (["会議の資料は", "Google Driveにあります"], "会議の資料はGoogle Driveにあります"),
    (["会議は", "3時からです"], "会議は3時からです"),
    (["会議は", "３時からです"], "会議は３時からです"),
    (["10時〜", "12時まで"], "10時〜12時まで"),
    (["10時～", "12時まで"], "10時～12時まで"),
    (["会議の資料は…", "【重要】です"], "会議の資料は…【重要】です"),
    (["コーヒー・", "ショップ"], "コーヒー・ショップ"),
    (["時間：", "15:30"], "時間：15:30"),
    (["Please check the meet-", "ing notes"], "Please check the meet-ing notes"),
    (["pages 3 -", "4"], "pages 3 - 4"),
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

  /// Vision's boxes (normalized, origin bottom-left) for a line above one that is 0.28 tall.
  @Test(arguments: [
    ("かいぎ", CGRect(x: 0.03, y: 0.53, width: 0.08, height: 0.12), ["会議の資料を共有しました"]),
    ("ベンキョウ", CGRect(x: 0.03, y: 0.53, width: 0.08, height: 0.12), ["会議の資料を共有しました"]),
    ("会議", CGRect(x: 0.03, y: 0.53, width: 0.08, height: 0.12), ["会議", "会議の資料を共有しました"]),
    ("かいぎ", CGRect(x: 0.03, y: 0.53, width: 0.08, height: 0.2), ["かいぎ", "会議の資料を共有しました"]),
    ("かいぎ", CGRect(x: 0.8, y: 0.53, width: 0.08, height: 0.12), ["かいぎ", "会議の資料を共有しました"]),
    ("かいぎ", CGRect(x: 0.03, y: 0.7, width: 0.08, height: 0.12), ["かいぎ", "会議の資料を共有しました"]),
    ("かいぎ", CGRect(x: 0.03, y: 0.05, width: 0.08, height: 0.12), ["会議の資料を共有しました", "かいぎ"]),
  ])
  func dropsOnlySmallKanaJustAboveATallerLine(text: String, box: CGRect, expected: [String]) {
    let lines: [(text: String, box: CGRect)] = [
      (text, box), ("会議の資料を共有しました", CGRect(x: 0.02, y: 0.21, width: 0.74, height: 0.28)),
    ]
    #expect(TextRecognizer.readingOrder(TextRecognizer.droppingFurigana(lines)) == expected)
  }

  /// A line with smaller kana drawn above it, as on learner material and TV subtitles.
  struct Furigana: Sendable, CustomTestStringConvertible {
    let base: String
    /// Each ruby run and its x offset from the start of the line, in pixels.
    let ruby: [(text: String, x: CGFloat)]
    let expected: String
    var whiteOnBlack = false
    var testDescription: String { base + (whiteOnBlack ? " (subtitle)" : "") }

    func render() -> CGImage? {
      guard
        let context = CGContext(
          data: nil, width: 900, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return nil }
      context.setFillColor(whiteOnBlack ? .black : .white)
      context.fill(CGRect(x: 0, y: 0, width: 900, height: 200))
      let runs =
        [(base, CGPoint(x: 20, y: 50), CGFloat(56))]
        + ruby.map { ($0.text, CGPoint(x: 20 + $0.x, y: 110), CGFloat(22)) }
      for (text, position, size) in runs {
        guard let font = NSFont(name: "Hiragino Sans W3", size: size) else { return nil }
        let line = NSAttributedString(
          string: text,
          attributes: [.font: font, .foregroundColor: whiteOnBlack ? NSColor.white : NSColor.black])
        context.textPosition = position
        CTLineDraw(CTLineCreateWithAttributedString(line), context)
      }
      return context.makeImage()
    }
  }

  private static func render(_ lines: [String], whiteOnBlack: Bool = false) throws -> CGImage {
    try #require(TextImage.render(lines, whiteOnBlack: whiteOnBlack))
  }
}
