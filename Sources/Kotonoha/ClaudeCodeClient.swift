import Foundation

/// Runs the local Claude Code CLI headless (`claude -p`) with the user's existing Claude Code login.
struct ClaudeCodeClient: Sendable {
  enum Failure: Error, Equatable {
    case failed(String)
    case malformedResponse
    case badExample
    case timedOut

    var message: String {
      switch self {
      case .failed(let detail): "AI error: \(detail)"
      case .malformedResponse: "AI returned an unexpected answer. Try again."
      case .badExample: "The AI example didn't mark the word. Try again."
      case .timedOut: "AI took too long. Try again."
      }
    }
  }

  /// Apps launched from Finder don't get the shell PATH: check the usual install locations,
  /// then ask the user's login shell (covers npm, nvm, volta, custom prefixes). Call off the main thread.
  static func locate() -> URL? {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let known = ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
    if let path = known.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
      return URL(filePath: path)
    }
    let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
    guard
      let output = try? run(
        URL(filePath: shell), ["-lic", "command -v claude"], timeout: .seconds(10)),
      let path = String(decoding: output, as: UTF8.self).split(separator: "\n").last.map(
        String.init),
      path.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: path)
    else { return nil }
    return URL(filePath: path)
  }

  let executable: URL

  /// Whether Claude Code has a login (`claude auth status`). Call off the main thread.
  func isLoggedIn() -> Bool {
    guard let output = try? Self.run(executable, ["auth", "status"], timeout: .seconds(15)),
      let status = (try? JSONSerialization.jsonObject(with: output)) as? [String: Any]
    else { return false }
    return status["loggedIn"] as? Bool == true
  }

  /// The i+1 example and Hint for a dictionary word, streamed: yields the parsed fields after every text chunk.
  /// Sends only the dictionary entry. Cancelling the consuming task stops the `claude` process.
  func enrich(
    word: String, reading: String, entry: DictionaryEntry, knownWords: Set<String>,
    language: ExplanationLanguage = .english
  ) -> AsyncThrowingStream<Enrichment, Error> {
    let arguments =
      Self.arguments(
        prompt: ExplanationPrompt.enrichmentInput(
          word: word, reading: reading, entry: entry, language: language),
        system: ExplanationPrompt.iPlusOneSystem(knownWords: knownWords),
        model: ExplanationPrompt.enrichModel,
        effort: ExplanationPrompt.enrichEffort, format: "stream-json")
      + ["--verbose", "--include-partial-messages"]
      // Thinking adds 2–3 s and isn't needed for one sentence. Haiku may still think sometimes (measured 3/8).
      + ["--settings", #"{"alwaysThinkingEnabled":false}"#]
    let process = RunningProcess(
      executable: executable, arguments: arguments, environment: ["MAX_THINKING_TOKENS": "0"])
    return AsyncThrowingStream { continuation in
      let reader = Task.detached {
        do {
          var text = ""
          for try await line in try process.start() {
            switch try Self.streamEvent(line) {
            case .text(let chunk):
              text += chunk
              continuation.yield(ExplanationPrompt.enrichment(fromStreamedText: text))
            case .final(let fullText):
              // Covers a CLI that sends no partial chunks: the final text is authoritative.
              if !fullText.isEmpty {
                continuation.yield(ExplanationPrompt.enrichment(fromStreamedText: fullText))
              }
            case .other:
              continue
            }
          }
          try process.finish()
          continuation.finish()
        } catch {
          continuation.finish(throwing: error)
        }
      }
      continuation.onTermination = { _ in
        reader.cancel()
        process.terminate()
      }
    }
  }

  enum StreamEvent: Equatable {
    case text(String)
    case final(String)
    case other
  }

  /// One line of `--output-format stream-json`: text deltas, the final result, or something to ignore.
  static func streamEvent(_ line: String) throws -> StreamEvent {
    guard let object = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any]
    else { return .other }
    switch object["type"] as? String {
    case "stream_event":
      guard let event = object["event"] as? [String: Any],
        event["type"] as? String == "content_block_delta",
        let delta = event["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
        let text = delta["text"] as? String
      else { return .other }
      return .text(text)
    case "result":
      if object["is_error"] as? Bool == true {
        throw Failure.failed(object["result"] as? String ?? "unknown error")
      }
      return .final(object["result"] as? String ?? "")
    default:
      return .other
    }
  }

  /// Full explanation for a word that isn't in the dictionary (slower: strongest model, structured output).
  func explain(word: String, language: ExplanationLanguage = .english) async throws -> Explanation {
    let schema = String(
      decoding: try JSONSerialization.data(withJSONObject: ExplanationPrompt.fullSchema),
      as: UTF8.self)
    let arguments =
      Self.arguments(
        prompt: ExplanationPrompt.userText(word: word),
        system: ExplanationPrompt.fullSystem(language: language),
        model: ExplanationPrompt.fullModel, effort: ExplanationPrompt.fullEffort)
      + ["--json-schema", schema]
    let result = try await call(arguments)
    guard let structured = result["structured_output"] as? [String: Any],
      let json = try? JSONSerialization.data(withJSONObject: structured)
    else { throw Failure.malformedResponse }
    do {
      return try ExplanationPrompt.explanation(fromModelJSON: json)
    } catch .badExample {
      throw Failure.badExample
    } catch {
      throw Failure.malformedResponse
    }
  }

  /// No tools, no MCP servers, no user/project settings (hooks, CLAUDE.md, plugins): a plain model call.
  static func arguments(
    prompt: String, system: String, model: String, effort: String, format: String = "json"
  ) -> [String] {
    [
      "-p", prompt,
      "--output-format", format,
      "--system-prompt", system,
      "--model", model,
      "--effort", effort,
      "--tools", "",
      "--strict-mcp-config",
      "--setting-sources", "",
      "--no-session-persistence",
    ]
  }

  /// Parses `claude -p --output-format json` output; surfaces CLI-reported errors.
  static func result(from output: Data) throws -> [String: Any] {
    guard let result = (try? JSONSerialization.jsonObject(with: output)) as? [String: Any] else {
      throw Failure.malformedResponse
    }
    if result["is_error"] as? Bool == true {
      throw Failure.failed(result["result"] as? String ?? "unknown error")
    }
    return result
  }

  private func call(_ arguments: [String]) async throws -> [String: Any] {
    let executable = executable
    let output = try await Task.detached {
      try Self.run(executable, arguments, timeout: .seconds(120))
    }.value
    return try Self.result(from: output)
  }

  private static func run(_ executable: URL, _ arguments: [String], timeout: Duration) throws
    -> Data
  {
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    // Outside any project, so no CLAUDE.md or project settings are picked up.
    process.currentDirectoryURL = FileManager.default.temporaryDirectory
    let stdout = Pipe()
    let stderr = Pipe()
    process.standardOutput = stdout
    process.standardError = stderr
    process.standardInput = FileHandle.nullDevice  // otherwise `claude -p` waits 3 s for stdin
    try process.run()

    DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(Int(timeout.components.seconds)))
    {
      if process.isRunning { process.terminate() }
    }
    let output = stdout.fileHandleForReading.readDataToEndOfFile()
    let errors = stderr.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()

    if process.terminationReason == .uncaughtSignal { throw Failure.timedOut }
    if output.isEmpty {
      let detail = String(decoding: errors, as: UTF8.self).trimmingCharacters(
        in: .whitespacesAndNewlines)
      throw Failure.failed(detail.isEmpty ? "exit code \(process.terminationStatus)" : detail)
    }
    return output
  }
}

/// A `claude` process whose stdout is read line by line while it runs.
private final class RunningProcess: @unchecked Sendable {
  private let process = Process()
  private let stdout = Pipe()
  private let stderr = Pipe()

  init(executable: URL, arguments: [String], environment: [String: String] = [:]) {
    process.executableURL = executable
    process.arguments = arguments
    process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
    process.currentDirectoryURL = FileManager.default.temporaryDirectory
    process.standardOutput = stdout
    process.standardError = stderr
    process.standardInput = FileHandle.nullDevice  // otherwise `claude -p` waits 3 s for stdin
  }

  func start() throws -> AsyncLineSequence<FileHandle.AsyncBytes> {
    try process.run()
    let process = process
    DispatchQueue.global().asyncAfter(deadline: .now() + 120) {
      if process.isRunning { process.terminate() }
    }
    return stdout.fileHandleForReading.bytes.lines
  }

  func finish() throws {
    process.waitUntilExit()
    guard process.terminationStatus != 0 else { return }
    if process.terminationReason == .uncaughtSignal { throw ClaudeCodeClient.Failure.timedOut }
    let detail = String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    throw ClaudeCodeClient.Failure.failed(
      detail.isEmpty ? "exit code \(process.terminationStatus)" : detail)
  }

  func terminate() {
    if process.isRunning { process.terminate() }
  }
}
