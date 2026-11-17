import CoreGraphics

/// A still capture of one display, kept only in memory.
struct FrozenScreen: Sendable {
  let image: CGImage
  /// The display's frame in AppKit global points (`NSScreen.frame`).
  let frame: CGRect
  /// Pixels per point.
  let scale: CGFloat
}
