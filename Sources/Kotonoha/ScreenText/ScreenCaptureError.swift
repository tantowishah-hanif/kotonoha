/// Why a Screen lookup couldn't capture the display.
enum ScreenCaptureError: Error, Equatable, CaseIterable {
  case permissionDenied
  case noDisplay

  var message: String {
    switch self {
    case .permissionDenied:
      "Kotonoha needs Screen Recording permission to read text on screen. Allow it in System Settings → Privacy & Security → Screen Recording, then try again."
    case .noDisplay: "Couldn't find the screen under the pointer."
    }
  }
}
