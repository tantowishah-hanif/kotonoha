import Foundation

/// The message to show for an error from Anki or Claude Code: their own failure text, translated.
@MainActor
func userMessage(_ error: any Error) -> String {
  switch error {
  case let failure as AnkiClient.Failure: tr(failure.message)
  case let failure as ClaudeCodeClient.Failure: tr(failure.message)
  case let failure as ScreenCaptureError: tr(failure.message)
  default: error.localizedDescription
  }
}
