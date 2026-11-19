import AppKit

/// What Screen lookup does outside Kotonoha, replaceable in tests: the real steps show the Screen Recording
/// prompt and take over the screen.
@MainActor
struct ScreenLookupSteps {
  var hasPermission: @MainActor () -> Bool = { ScreenCapture.hasPermission }
  var requestPermission: @MainActor () -> Bool = { ScreenCapture.requestPermission() }
  var capture: @MainActor () async throws -> FrozenScreen = {
    try await ScreenCapture.captureDisplayUnderPointer()
  }
  var select: @MainActor (FrozenScreen) async -> CGImage? = {
    await SelectionOverlay.select(on: $0)
  }
  /// Remembers the app in front; the returned closure brings it back.
  var rememberFrontmostApp: @MainActor () -> @MainActor () -> Void = {
    let previous = NSWorkspace.shared.frontmostApplication
    return {
      if let previous, previous != .current { previous.activate(options: []) }
    }
  }
}
