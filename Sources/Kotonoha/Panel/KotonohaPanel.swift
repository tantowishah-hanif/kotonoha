import AppKit

/// Floating panel that keeps focus for typing and closes on Esc.
final class KotonohaPanel: NSPanel {
  override var canBecomeKey: Bool { true }

  override func cancelOperation(_ sender: Any?) {
    close()
  }
}
