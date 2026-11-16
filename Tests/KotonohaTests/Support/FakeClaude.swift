import Foundation

@testable import Kotonoha

/// A stand-in `claude` executable: a shell script that logs its launch, waits for the stdin message when called
/// with `--input-format` (as the real CLI does), logs the call, then runs `body`, which prints what the CLI would
/// print (`$dir` is the fake's folder). Use `result(_:)` and `delta(_:)` to build its lines.
///
/// Every fake runs the same script file (linked from its own folder) and only sources its own `body`: endpoint
/// security software holds each launch of a new executable file until it has checked it, which took seconds when
/// many fakes started at once.
struct FakeClaude {
  let client: ClaudeCodeClient
  private let dir: URL

  /// `waitsForMessage: false` answers at once even when it should wait (a process that died early).
  init(_ body: String, waitsForMessage: Bool = true) throws {
    dir = FileManager.default.temporaryDirectory.appending(path: "kb-fake-\(UUID())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try body.write(to: dir.appending(path: "body.sh"), atomically: true, encoding: .utf8)
    if waitsForMessage { try Data().write(to: dir.appending(path: "waits")) }
    let executable = dir.appending(path: "claude")
    try FileManager.default.createSymbolicLink(
      at: executable, withDestinationURL: try Self.script())
    client = ClaudeCodeClient(executable: executable)
  }

  private static let shared = FileManager.default.temporaryDirectory.appending(
    path: "kb-fake-claude-\(UUID()).sh")

  private static func script() throws -> URL {
    guard !FileManager.default.fileExists(atPath: shared.path) else { return shared }
    let staging = shared.deletingPathExtension().appendingPathExtension("\(UUID()).tmp")
    try #"""
    #!/bin/sh
    dir="${0%/*}"
    trap 'echo terminated >> "$dir/terminations.log"; exit 143' TERM
    echo launch >> "$dir/launches.log"
    if [ -e "$dir/waits" ]; then
      case " $* " in *" --input-format "*) IFS= read -r message || exit 0 ;; esac
    fi
    printf '%s\n' "$*" >> "$dir/arguments.log"
    printf '%s\n' "$message" >> "$dir/messages.log"
    echo call >> "$dir/calls.log"
    . "$dir/body.sh"
    """#.write(to: staging, atomically: false, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: staging.path)
    // Tests create fakes in parallel: whoever renames first wins; the others' copies are dropped.
    if rename(staging.path, shared.path) != 0 { try? FileManager.default.removeItem(at: staging) }
    return shared
  }

  /// Processes started, including ones launched ahead that never got a message.
  var launches: Int { lines("launches.log").count }
  /// Calls that got their message (or that take no message).
  var calls: Int { lines("calls.log").count }
  var terminations: Int { lines("terminations.log").count }
  /// The command lines of all calls (arguments space-separated; the system prompt spans several lines).
  var arguments: String {
    (try? String(contentsOf: dir.appending(path: "arguments.log"), encoding: .utf8)) ?? ""
  }
  /// The stdin messages of the calls that took one.
  var messages: [String] { lines("messages.log") }

  private func lines(_ name: String) -> [String] {
    let text = (try? String(contentsOf: dir.appending(path: name), encoding: .utf8)) ?? ""
    return text.split(separator: "\n").map(String.init)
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
