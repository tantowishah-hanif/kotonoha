import AppKit

/// Shows a frozen screen image, dims everything outside the dragged rectangle and reports the rectangle.
final class SelectionView: NSView {
  /// Called once: with the selection in view coordinates on mouse up, or with nil on Esc or right-click.
  var onFinish: ((CGRect?) -> Void)?

  var selection: CGRect? {
    didSet {
      // Redraws only what changed (a full-screen Retina image per drag event lags); the inset covers the border.
      for rect in [oldValue, selection].compactMap(\.self) {
        setNeedsDisplay(rect.insetBy(dx: -2, dy: -2))
      }
    }
  }

  private static let dimming = NSColor.black.withAlphaComponent(0.4)
  /// Keeps the hint clear of the menu bar and the camera notch.
  private static let hintTopInset: CGFloat = 60

  private let image: CGImage
  private let hint = tr("Drag over the text to look up · Esc to cancel")
  private var dragStart: CGPoint?

  init(image: CGImage, frame: CGRect) {
    self.image = image
    super.init(frame: frame)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  override var isOpaque: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .crosshair)
  }

  override func draw(_ dirtyRect: NSRect) {
    NSGraphicsContext.current?.cgContext.draw(image, in: bounds)

    let dim = NSBezierPath(rect: bounds)
    if let selection { dim.append(NSBezierPath(rect: selection)) }
    dim.windingRule = .evenOdd
    Self.dimming.setFill()
    dim.fill()

    if let selection {
      let border = NSBezierPath(rect: selection.insetBy(dx: -0.5, dy: -0.5))
      border.lineWidth = 1
      NSColor.white.setStroke()
      border.stroke()
    }
    drawHint()
  }

  private func drawHint() {
    let text = NSAttributedString(
      string: hint,
      attributes: [
        .font: NSFont.systemFont(ofSize: 13, weight: .medium),
        .foregroundColor: NSColor.white,
      ])
    let size = text.size()
    let pill = CGRect(
      x: bounds.midX - size.width / 2 - 12, y: bounds.maxY - Self.hintTopInset - size.height - 12,
      width: size.width + 24, height: size.height + 12)
    NSColor.black.withAlphaComponent(0.7).setFill()
    NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
    text.draw(at: CGPoint(x: pill.minX + 12, y: pill.minY + 6))
  }

  override func mouseDown(with event: NSEvent) {
    dragStart = convert(event.locationInWindow, from: nil)
    selection = nil
  }

  override func mouseDragged(with event: NSEvent) {
    guard let dragStart else { return }
    let point = convert(event.locationInWindow, from: nil)
    let rect = CGRect(
      x: min(dragStart.x, point.x), y: min(dragStart.y, point.y),
      width: abs(point.x - dragStart.x), height: abs(point.y - dragStart.y))
    let clamped = rect.intersection(bounds)
    selection = clamped.isNull ? nil : clamped
  }

  override func mouseUp(with event: NSEvent) {
    guard dragStart != nil else { return }
    mouseDragged(with: event)
    dragStart = nil
    finish(selection)
  }

  override func rightMouseDown(with event: NSEvent) {
    finish(nil)
  }

  override func keyDown(with event: NSEvent) {
    if event.keyCode == 53 {
      finish(nil)
    } else {
      super.keyDown(with: event)
    }
  }

  override func cancelOperation(_ sender: Any?) {
    finish(nil)
  }

  private func finish(_ selection: CGRect?) {
    let onFinish = onFinish
    self.onFinish = nil
    onFinish?(selection)
  }
}
