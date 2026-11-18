import CoreGraphics
import Testing

@testable import Kotonoha

/// Only the pure helpers: real capture would show the Screen Recording prompt, so it's checked by hand.
struct ScreenCaptureTests {
  /// A 1440×900 built-in display with a 1920×1080 one to its right and a 1280×800 one above it.
  static let frames = [
    CGRect(x: 0, y: 0, width: 1440, height: 900),
    CGRect(x: 1440, y: 0, width: 1920, height: 1080),
    CGRect(x: 0, y: 900, width: 1280, height: 800),
  ]

  @Test(arguments: [
    (CGPoint(x: 700, y: 400), 0),
    (CGPoint(x: 2000, y: 1000), 1),
    (CGPoint(x: 100, y: 1500), 2),
    (CGPoint(x: 1440, y: 500), 0),
    (CGPoint(x: 100, y: 1700), 2),
    (CGPoint(x: 3360, y: 1080), 1),
  ])
  func findsTheScreenUnderThePointer(point: CGPoint, expected: Int) {
    #expect(ScreenCapture.screen(containing: point, in: Self.frames) == expected)
  }

  @Test(arguments: [CGPoint(x: 1300, y: 1000), CGPoint(x: -10, y: 400), CGPoint(x: 4000, y: 500)])
  func pointOffEveryScreenHasNoScreen(point: CGPoint) {
    #expect(ScreenCapture.screen(containing: point, in: Self.frames) == nil)
  }

  @Test func noScreensHasNoScreen() {
    #expect(ScreenCapture.screen(containing: .zero, in: []) == nil)
  }

  /// macOS 14 calls the pane "Screen Recording"; macOS 15 renamed it "Screen & System Audio Recording".
  @MainActor
  @Test func permissionMessageFitsEveryMacOS() throws {
    let message = ScreenCaptureError.permissionDenied.message
    #expect(message.contains("under Screen Recording"))
    #expect(message.contains("System Audio") == false)
    let japanese = try #require(L10n.ja[message])
    #expect(japanese.contains("「画面収録」"))
    #expect(japanese.contains("システムオーディオ") == false)
  }

  @MainActor
  @Test(arguments: ScreenCaptureError.allCases)
  func errorMessagesAreTranslated(error: ScreenCaptureError) throws {
    let japanese = try #require(L10n.ja[error.message])
    #expect(userMessage(error) == L10n.translate(error.message, japanese: L10n.isJapanese))
    #expect(japanese != error.message)
  }
}
