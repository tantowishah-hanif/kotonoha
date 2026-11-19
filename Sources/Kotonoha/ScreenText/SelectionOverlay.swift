import AppKit

/// Full-screen overlay over a FrozenScreen where the user drags a rectangle around the text to look up.
@MainActor
final class SelectionOverlay {
  /// A selection narrower or shorter than this, in points, is a stray click rather than a choice.
  nonisolated static let minimumSide: CGFloat = 4

  private let screen: FrozenScreen
  private let window: SelectionWindow
  private var continuation: CheckedContinuation<CGImage?, Never>?

  /// Shows the overlay and returns the selected part of the image, or nil if the user cancelled.
  static func select(on screen: FrozenScreen) async -> CGImage? {
    await SelectionOverlay(screen: screen).run()
  }

  /// The selection, in AppKit global points (origin at the bottom left of the main screen), as a pixel rectangle
  /// of the screen's image (origin at the top left), rounded outward to whole pixels and clamped to the image.
  nonisolated static func pixelRect(
    for selection: CGRect, screenFrame: CGRect, scale: CGFloat, imageSize: CGSize
  ) -> CGRect {
    let minX = ((selection.minX - screenFrame.minX) * scale).rounded(.down)
    let maxX = ((selection.maxX - screenFrame.minX) * scale).rounded(.up)
    let minY = ((screenFrame.maxY - selection.maxY) * scale).rounded(.down)
    let maxY = ((screenFrame.maxY - selection.minY) * scale).rounded(.up)
    let rect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    let clamped = rect.intersection(CGRect(origin: .zero, size: imageSize))
    return clamped.isNull ? .zero : clamped
  }

  /// The part of the screen's image under `selection` (AppKit global points), or nil for a stray click.
  nonisolated static func crop(_ screen: FrozenScreen, to selection: CGRect) -> CGImage? {
    guard selection.width >= minimumSide, selection.height >= minimumSide else { return nil }
    // From the image itself rather than screen.scale, in case the capture came back at another size.
    let scale = CGFloat(screen.image.width) / screen.frame.width
    let rect = pixelRect(
      for: selection, screenFrame: screen.frame, scale: scale,
      imageSize: CGSize(width: screen.image.width, height: screen.image.height))
    guard rect.isEmpty == false else { return nil }
    return screen.image.cropping(to: rect)
  }

  private init(screen: FrozenScreen) {
    self.screen = screen
    window = SelectionWindow(
      contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.level = .screenSaver
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    window.animationBehavior = .none
    window.hasShadow = false
    window.isOpaque = true
    window.backgroundColor = .black
  }

  private func run() async -> CGImage? {
    guard Task.isCancelled == false else { return nil }
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        self.continuation = continuation
        show()
      }
    } onCancel: {
      Task { @MainActor in self.finish(nil) }
    }
  }

  private func show() {
    let view = SelectionView(
      image: screen.image, frame: CGRect(origin: .zero, size: screen.frame.size))
    view.onFinish = { [weak self] selection in self?.finish(selection) }
    window.contentView = view
    window.setFrame(screen.frame, display: false)
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(view)
    NSCursor.crosshair.set()
  }

  /// Resumes the caller exactly once: the view, a cancelled task or both may call this.
  private func finish(_ localSelection: CGRect?) {
    guard let continuation else { return }
    self.continuation = nil
    window.orderOut(nil)
    window.contentView = nil
    window.close()
    let selection = localSelection?.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY)
    continuation.resume(returning: selection.flatMap { Self.crop(screen, to: $0) })
  }
}
