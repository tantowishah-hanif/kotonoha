/// Keeps one `claude` launched ahead while a panel is open, so the next i+1 call (next word, Regenerate, entry
/// switch, retry) skips Claude Code's startup. Shared by all panels; at most one idle process (~200 MB).
@MainActor
final class ClaudePrewarmer {
  private var idle: ClaudeCodeClient.Prepared?

  /// Launches one, unless a usable one for this client and these Known words is already waiting.
  func warm(client: ClaudeCodeClient, knownWords: Set<String>) {
    if let idle, idle.fits(client, system: ExplanationPrompt.iPlusOneSystem(knownWords: knownWords))
    {
      return
    }
    idle?.stop()
    idle = client.prepareEnrich(knownWords: knownWords)
  }

  /// Hands over the waiting process if it is still usable.
  func take() -> ClaudeCodeClient.Prepared? {
    defer { idle = nil }
    guard let idle, idle.isUsable else {
      idle?.stop()
      return nil
    }
    return idle
  }

  func stop() {
    idle?.stop()
    idle = nil
  }
}
