import AppKit

/// Full-screen window of the selection overlay. Borderless windows can't become key by default, and without
/// key status Esc never reaches the view.
final class SelectionWindow: NSWindow {
  override var canBecomeKey: Bool { true }
}
