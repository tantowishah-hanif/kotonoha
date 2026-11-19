import AppKit
import Testing

@testable import Kotonoha

@MainActor
struct SelectionViewTests {
  let view: SelectionView

  init() throws {
    view = SelectionView(
      image: try Self.whiteImage(), frame: CGRect(x: 0, y: 0, width: 400, height: 300))
  }

  @Test func rendersTheSelectionUndimmedAndTheRestDimmed() throws {
    view.selection = CGRect(x: 100, y: 50, width: 200, height: 100)
    let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: rep)
    let scale = CGFloat(rep.pixelsWide) / view.bounds.width

    // NSBitmapImageRep counts rows from the top; the view's origin is at the bottom left.
    func brightness(atX x: CGFloat, y: CGFloat) throws -> CGFloat {
      let color = try #require(
        rep.colorAt(x: Int(x * scale), y: Int((view.bounds.height - y) * scale)))
      return try #require(color.usingColorSpace(.deviceRGB)).brightnessComponent
    }
    #expect(try brightness(atX: 200, y: 100) > 0.95, "inside the selection")
    #expect(try brightness(atX: 20, y: 20) < 0.7, "outside the selection")
    #expect(try brightness(atX: 20, y: 20) > 0.5, "dimmed, not hidden")
  }

  @Test func rendersWithoutASelection() throws {
    let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: rep)
    #expect(rep.pixelsWide > 0)
  }

  @Test func dragReportsTheRectangleOnMouseUp() throws {
    var finished: [CGRect?] = []
    view.onFinish = { finished.append($0) }
    view.mouseDown(with: try Self.mouse(.leftMouseDown, at: CGPoint(x: 300, y: 200)))
    view.mouseDragged(with: try Self.mouse(.leftMouseDragged, at: CGPoint(x: 150, y: 120)))
    #expect(finished.isEmpty)
    view.mouseUp(with: try Self.mouse(.leftMouseUp, at: CGPoint(x: 100, y: 100)))
    #expect(finished == [CGRect(x: 100, y: 100, width: 200, height: 100)])
  }

  @Test func dragPastTheEdgeIsClampedToTheView() throws {
    var finished: [CGRect?] = []
    view.onFinish = { finished.append($0) }
    view.mouseDown(with: try Self.mouse(.leftMouseDown, at: CGPoint(x: 300, y: 200)))
    view.mouseUp(with: try Self.mouse(.leftMouseUp, at: CGPoint(x: 500, y: 400)))
    #expect(finished == [CGRect(x: 300, y: 200, width: 100, height: 100)])
  }

  @Test func escapeCancels() throws {
    var finished: [CGRect?] = []
    view.onFinish = { finished.append($0) }
    let escape = try #require(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
        context: nil,
        characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
    view.keyDown(with: escape)
    #expect(finished == [nil])
  }

  @Test func rightClickCancelsOnlyOnce() throws {
    var finished: [CGRect?] = []
    view.onFinish = { finished.append($0) }
    view.mouseDown(with: try Self.mouse(.leftMouseDown, at: CGPoint(x: 300, y: 200)))
    view.rightMouseDown(with: try Self.mouse(.rightMouseDown, at: CGPoint(x: 100, y: 100)))
    view.mouseUp(with: try Self.mouse(.leftMouseUp, at: CGPoint(x: 100, y: 100)))
    view.cancelOperation(nil)
    #expect(finished == [nil])
  }

  private static func mouse(_ type: NSEvent.EventType, at point: CGPoint) throws -> NSEvent {
    try #require(
      NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
        eventNumber: 0,
        clickCount: 1, pressure: 1))
  }

  private static func whiteImage() throws -> CGImage {
    let context = try #require(
      CGContext(
        data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
    return try #require(context.makeImage())
  }
}
