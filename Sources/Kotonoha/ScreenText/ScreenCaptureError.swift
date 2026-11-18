/// Why a Screen lookup couldn't capture the display.
enum ScreenCaptureError: Error, Equatable, CaseIterable {
  case permissionDenied
  case noDisplay

  var message: String {
    switch self {
    case .permissionDenied:
      "Screen lookup needs the Screen Recording permission. Turn on Kotonoha in System Settings → Privacy & Security → Screen & System Audio Recording, then reopen Kotonoha."
    case .noDisplay: "Couldn't find the screen under the pointer."
    }
  }
}
