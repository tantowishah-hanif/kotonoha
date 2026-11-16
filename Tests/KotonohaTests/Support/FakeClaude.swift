import Foundation

@testable import Kotonoha

/// A stand-in `claude` executable: a shell script that logs each call, then runs `body`, which prints what the
/// CLI would print. Use `result(_:)` and `delta(_:)` to build its lines.
struct FakeClaude {
  let client: ClaudeCodeClient
  private let log: URL

  init(_ body: String) throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "kb-fake-\(UUID())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    log = dir.appending(path: "calls.log")
    let script = dir.appending(path: "claude")
    try """
    #!/bin/sh
    echo call >> '\(log.path)'
    \(body)
    """.write(to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    client = ClaudeCodeClient(executable: script)
  }

  /// How many times the CLI was called.
  var calls: Int {
    ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").count
  }

  /// A shell command printing the CLI's final `result` line with `text`.
  static func result(_ text: String, isError: Bool = false) -> String {
    line(["type": "result", "is_error": isError, "result": text])
  }

  /// A shell command printing a streamed text chunk (`--include-partial-messages`).
  static func delta(_ text: String) -> String {
    line([
      "type": "stream_event",
      "event": ["type": "content_block_delta", "delta": ["type": "text_delta", "text": text]],
    ])
  }

  static func line(_ object: [String: Any]) -> String {
    let json = (try? JSONSerialization.data(withJSONObject: object)).map {
      String(decoding: $0, as: UTF8.self)
    }
    return "printf '%s\\n' '\(json ?? "")'"
  }
}
