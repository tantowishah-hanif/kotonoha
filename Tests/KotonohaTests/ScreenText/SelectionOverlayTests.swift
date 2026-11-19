import AppKit
import Testing

@testable import Kotonoha

struct SelectionOverlayTests {
  @Test(
    "Global points map to top-left pixels on any display",
    arguments: [
      // Main display, scale 1.
      (
        CGRect(x: 100, y: 700, width: 200, height: 50),
        CGRect(x: 0, y: 0, width: 1440, height: 900), 1.0,
        CGRect(x: 100, y: 150, width: 200, height: 50)
      ),
      // Main Retina display, scale 2.
      (
        CGRect(x: 100, y: 700, width: 200, height: 50),
        CGRect(x: 0, y: 0, width: 1512, height: 982), 2.0,
        CGRect(x: 200, y: 464, width: 400, height: 100)
      ),
      // Secondary display left of the main one.
      (
        CGRect(x: -1340, y: 700, width: 200, height: 50),
        CGRect(x: -1440, y: 0, width: 1440, height: 900), 1.0,
        CGRect(x: 100, y: 150, width: 200, height: 50)
      ),
      // Secondary display above the main one.
      (
        CGRect(x: 100, y: 1800, width: 200, height: 50),
        CGRect(x: 0, y: 900, width: 1920, height: 1080), 1.0,
        CGRect(x: 100, y: 130, width: 200, height: 50)
      ),
      // Secondary Retina display below and left of the main one.
      (
        CGRect(x: -1340, y: -200, width: 200, height: 50),
        CGRect(x: -1440, y: -900, width: 1440, height: 900), 2.0,
        CGRect(x: 200, y: 300, width: 400, height: 100)
      ),
    ])
  func pixelRect(selection: CGRect, screenFrame: CGRect, scale: CGFloat, expected: CGRect) {
    let imageSize = CGSize(width: screenFrame.width * scale, height: screenFrame.height * scale)
    let rect = SelectionOverlay.pixelRect(
      for: selection, screenFrame: screenFrame, scale: scale, imageSize: imageSize)
    #expect(rect == expected)
  }

  @Test func fractionalSelectionRoundsOutwardToWholePixels() {
    let rect = SelectionOverlay.pixelRect(
      for: CGRect(x: 10.3, y: 20.2, width: 5.1, height: 4.4),
      screenFrame: CGRect(x: 0, y: 0, width: 100, height: 100),
      scale: 2, imageSize: CGSize(width: 200, height: 200))
    // x 20.6…30.8 → 20…31; y from the top (100 − 24.6) × 2 = 150.8 … (100 − 20.2) × 2 = 159.6 → 150…160.
    #expect(rect == CGRect(x: 20, y: 150, width: 11, height: 10))
  }

  @Test func subPixelSelectionStillCoversOnePixel() {
    let rect = SelectionOverlay.pixelRect(
      for: CGRect(x: 10.1, y: 10.1, width: 0.2, height: 0.2),
      screenFrame: CGRect(x: 0, y: 0, width: 100, height: 100),
      scale: 2, imageSize: CGSize(width: 200, height: 200))
    #expect(rect.width == 1)
    #expect(rect.height == 1)
  }

  @Test(
    "Selections past the display's edges are clamped to the image",
    arguments: [
      (
        CGRect(x: 1400, y: 850, width: 100, height: 100),
        CGRect(x: 1400, y: 0, width: 40, height: 50)
      ),
      (
        CGRect(x: -50, y: -50, width: 100, height: 100), CGRect(x: 0, y: 850, width: 50, height: 50)
      ),
      (
        CGRect(x: -100, y: -100, width: 1640, height: 1100),
        CGRect(x: 0, y: 0, width: 1440, height: 900)
      ),
    ])
  func clampsToTheImage(selection: CGRect, expected: CGRect) {
    let rect = SelectionOverlay.pixelRect(
      for: selection, screenFrame: CGRect(x: 0, y: 0, width: 1440, height: 900), scale: 1,
      imageSize: CGSize(width: 1440, height: 900))
    #expect(rect == expected)
  }

  @Test func selectionOutsideTheDisplayIsEmpty() throws {
    let rect = SelectionOverlay.pixelRect(
      for: CGRect(x: 2000, y: 100, width: 50, height: 50),
      screenFrame: CGRect(x: 0, y: 0, width: 1440, height: 900),
      scale: 1, imageSize: CGSize(width: 1440, height: 900))
    #expect(rect.isEmpty)
    #expect(
      SelectionOverlay.crop(try Self.screen(), to: CGRect(x: 500, y: 100, width: 50, height: 50))
        == nil)
  }

  @Test(
    "A selection under 4 points either way is a stray click",
    arguments: [
      CGRect(x: 10, y: 10, width: 3.9, height: 40), CGRect(x: 10, y: 10, width: 40, height: 3.9),
      .zero,
    ])
  func tinySelectionIsIgnored(selection: CGRect) throws {
    #expect(SelectionOverlay.crop(try Self.screen(), to: selection) == nil)
  }

  @Test func cropTakesThePixelsUnderTheSelection() throws {
    // A 100 × 50 pt Retina display whose top half is red and bottom half blue.
    let screen = try Self.screen()
    let top = try #require(
      SelectionOverlay.crop(screen, to: CGRect(x: 10, y: 30, width: 20, height: 10)))
    #expect(top.width == 40)
    #expect(top.height == 20)
    #expect(try Self.averageColor(of: top) == [255, 0, 0])

    let bottom = try #require(
      SelectionOverlay.crop(screen, to: CGRect(x: 10, y: 5, width: 4, height: 4)))
    #expect(bottom.width == 8)
    #expect(try Self.averageColor(of: bottom) == [0, 0, 255])
  }

  @Test func cropScalesByTheImageSizeNotTheReportedScale() throws {
    let retina = try Self.screen()
    let screen = FrozenScreen(image: retina.image, frame: retina.frame, scale: 1)
    let top = try #require(
      SelectionOverlay.crop(screen, to: CGRect(x: 10, y: 30, width: 20, height: 10)))
    #expect(top.width == 40)
    #expect(top.height == 20)
    #expect(try Self.averageColor(of: top) == [255, 0, 0])
  }

  /// The selection is mapped to the image as if the window covered the whole display, menu bar included.
  @MainActor
  @Test func appKitLeavesTheOverlayWindowOverTheWholeDisplay() {
    let frame = CGRect(x: -1440, y: 0, width: 1440, height: 900)
    let window = SelectionWindow(
      contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    #expect(window.constrainFrameRect(frame, to: NSScreen.main) == frame)
  }

  /// A 100 × 50 pt display at scale 2, red in its top half and blue in its bottom half.
  private static func screen() throws -> FrozenScreen {
    let context = try #require(
      CGContext(
        data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 200, height: 50))
    context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    context.fill(CGRect(x: 0, y: 50, width: 200, height: 50))
    let image = try #require(context.makeImage())
    return FrozenScreen(image: image, frame: CGRect(x: 0, y: 0, width: 100, height: 50), scale: 2)
  }

  /// The image's average colour as RGB bytes: a single colour when the crop didn't cross the red/blue edge.
  private static func averageColor(of image: CGImage) throws -> [UInt8] {
    var pixel = [UInt8](repeating: 0, count: 4)
    let context = try #require(
      CGContext(
        data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    return Array(pixel.prefix(3))
  }
}
