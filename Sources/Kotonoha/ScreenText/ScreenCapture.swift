import AppKit
import ScreenCaptureKit

/// Captures the display under the mouse pointer for Screen lookup. The image stays in memory only.
@MainActor
enum ScreenCapture {
  static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

  /// Shows the system prompt the first time; afterwards the user has to change it in System Settings.
  @discardableResult
  static func requestPermission() -> Bool { CGRequestScreenCaptureAccess() }

  /// System Settings → Privacy & Security → Screen & System Audio Recording (Screen Recording on macOS 14).
  static func openPermissionSettings() {
    if let url = URL(
      string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
    {
      NSWorkspace.shared.open(url)
    }
  }

  static func captureDisplayUnderPointer() async throws -> FrozenScreen {
    // Without this check ScreenCaptureKit would show its own permission prompt mid-lookup.
    guard hasPermission else { throw ScreenCaptureError.permissionDenied }
    let screens = NSScreen.screens
    let index = screen(containing: NSEvent.mouseLocation, in: screens.map(\.frame))
    guard let screen = index.map({ screens[$0] }) ?? NSScreen.main,
      let displayID =
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
        .uint32Value
    else { throw ScreenCaptureError.noDisplay }
    let frame = screen.frame
    let scale = screen.backingScaleFactor

    let image: CGImage
    do {
      let content = try await SCShareableContent.excludingDesktopWindows(
        false, onScreenWindowsOnly: true)
      guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
        throw ScreenCaptureError.noDisplay
      }
      let ownProcess = ProcessInfo.processInfo.processIdentifier
      let filter = SCContentFilter(
        display: display,
        excludingApplications: content.applications.filter { $0.processID == ownProcess },
        exceptingWindows: [])
      let configuration = SCStreamConfiguration()
      configuration.width = Int((frame.width * scale).rounded())
      configuration.height = Int((frame.height * scale).rounded())
      configuration.showsCursor = false
      image = try await SCScreenshotManager.captureImage(
        contentFilter: filter, configuration: configuration)
    } catch let error as SCStreamError where error.code == .userDeclined {
      throw ScreenCaptureError.permissionDenied
    }
    return FrozenScreen(image: image, frame: frame, scale: scale)
  }

  /// Index of the frame containing `point`. Edges count as inside because the pointer's location at a screen's
  /// top edge equals the frame's `maxY`, which `CGRect.contains` excludes.
  nonisolated static func screen(containing point: CGPoint, in frames: [CGRect]) -> Int? {
    frames.firstIndex { frame in
      (frame.minX...frame.maxX).contains(point.x) && (frame.minY...frame.maxY).contains(point.y)
    }
  }
}
