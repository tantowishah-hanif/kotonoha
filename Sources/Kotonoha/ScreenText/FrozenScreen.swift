import CoreGraphics

/// A still capture of one display, kept only in memory and shown in the selection overlay while the user drags a
/// rectangle.
struct FrozenScreen: Sendable {
  let image: CGImage
  /// The display's frame in AppKit global points (`NSScreen.frame`).
  let frame: CGRect
  /// Pixels per point.
  let scale: CGFloat
}
