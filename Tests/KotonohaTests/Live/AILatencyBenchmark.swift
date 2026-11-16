import Foundation
import Testing

@testable import Kotonoha

/// AI i+1 latency as the panel sees it (ADR 0009): when the example shows and when Add is enabled. Real dictionary,
/// real Claude Code and the cached Known words; History off, so nothing is reused. Each call appends one line to
/// /tmp/kotonoha-bench/<label>.jsonl; compare two labels with scripts/bench_compare.py. About 50 Claude calls per run.
/// Run with: KOTONOHA_BENCH=1 KOTONOHA_BENCH_LABEL=before [KOTONOHA_BENCH_ROUNDS=5] scripts/test.sh --filter AILatencyBenchmark
@MainActor
@Suite(
  .enabled(if: ProcessInfo.processInfo.environment["KOTONOHA_BENCH"] == "1"), .serialized,
  .timeLimit(.minutes(60)))
struct AILatencyBenchmark {
  /// 遷移 reliably makes Haiku think.
  private static let words = ["共有", "確認", "対応", "了解", "検討", "稟議", "生物", "野", "見積もり", "遷移"]

  @Test func exampleAndDoneTimes() async throws {
    let environment = ProcessInfo.processInfo.environment
    let rounds = Int(environment["KOTONOHA_BENCH_ROUNDS"] ?? "") ?? 5
    let output = URL(
      filePath: "/tmp/kotonoha-bench/\(environment["KOTONOHA_BENCH_LABEL"] ?? "bench").jsonl")
    try FileManager.default.createDirectory(
      at: output.deletingLastPathComponent(), withIntermediateDirectories: true)

    let settings = testSettings()
    settings.aiEnabled = true
    settings.keepHistory = false
    let app = AppState(settings: settings, historyURL: nil)
    app.claude = ClaudeCodeClient(executable: try #require(await ClaudeCodeClient.locate()))
    // Anki is a closed port in test settings, so this loads the user's cached Known words without asking Anki.
    await app.refreshKnownWords(force: false)
    try #require((app.knownWordCount ?? 0) > 0)

    _ = await measure("確認", app)  // warm-up: a cold prompt cache mustn't count against whichever side runs first
    for round in 1...rounds {
      for word in Self.words {
        var sample = await measure(word, app)
        sample["round"] = round
        try append(sample, to: output)
        try await Task.sleep(for: .seconds(1))
      }
    }
  }

  /// One copied word in a fresh panel, as when each copy opens a new panel on top of the last.
  private func measure(_ word: String, _ app: AppState) async -> [String: Any] {
    let model = PanelModel(app: app)
    defer { model.cancel() }
    model.open(with: word)
    let finished = await eventually(timeout: .seconds(30)) {
      if case .failed = model.ai { return true }
      return model.ai == .done
    }
    var error: String?
    if case .failed(let message) = model.ai { error = message }
    if !finished { error = "timed out" }
    return [
      "word": word, "model": ExplanationPrompt.enrichModel,
      "exampleMs": model.metrics.aiExample.map(Self.milliseconds) ?? NSNull(),
      "doneMs": model.metrics.aiDone.map(Self.milliseconds) ?? NSNull(),
      "failed": error != nil, "error": error ?? NSNull(),
      "example": model.exampleSource == .ai ? model.draft?.example.ja ?? "" : "",
    ]
  }

  private func append(_ sample: [String: Any], to url: URL) throws {
    var line = try JSONSerialization.data(withJSONObject: sample, options: [.sortedKeys])
    line.append(UInt8(ascii: "\n"))
    if let handle = try? FileHandle(forWritingTo: url) {
      defer { try? handle.close() }
      try handle.seekToEnd()
      try handle.write(contentsOf: line)
    } else {
      try line.write(to: url)
    }
  }

  private static func milliseconds(_ duration: Duration) -> Double {
    Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
  }
}
