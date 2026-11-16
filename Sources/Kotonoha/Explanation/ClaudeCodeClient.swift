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
  /// then ask the user's login shell (covers npm, nvm, volta, custom prefixes).
  static func locate() async -> URL? {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let known = ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
    if let path = known.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
      return URL(filePath: path)
    }
    let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
    guard
      let output = try? await run(
        URL(filePath: shell), ["-lic", "command -v claude"], timeout: .seconds(10)),
      let path = String(decoding: output, as: UTF8.self).split(separator: "\n").last.map(
        String.init),
      path.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: path)
    else { return nil }
    return URL(filePath: path)
  }

  let executable: URL

  /// Whether Claude Code has a login (`claude auth status`).
  func isLoggedIn() async -> Bool {
    guard let output = try? await Self.run(executable, ["auth", "status"], timeout: .seconds(15)),
      let status = (try? JSONSerialization.jsonObject(with: output)) as? [String: Any]
    else { return false }
    return status["loggedIn"] as? Bool == true
  }

  /// A `claude` for the next i+1 call, launched ahead so the call skips Claude Code's startup (0.25–0.5 s). It
  /// waits on stdin: nothing is sent until a call writes its message (the Known words are only an argument).
  struct Prepared: Sendable {
    /// An older one is replaced rather than used, in case Claude Code dropped it.
    static let maxAge: Duration = .seconds(600)

    fileprivate let process: ChildProcess
    let executable: URL
    let system: String
    let launched: ContinuousClock.Instant

    var isUsable: Bool { process.isAlive && ContinuousClock.now - launched < Self.maxAge }

    /// Usable for a call by `client` with this system prompt (Claude Code may have moved; Known words change).
    func fits(_ client: ClaudeCodeClient, system: String) -> Bool {
      isUsable && executable == client.executable && self.system == system
    }

    func stop() { process.terminate() }
  }

  /// Launches a `claude` for a later `enrich(…, prepared:)` with the same Known words. The launch runs off the
  /// caller's thread: endpoint security can hold the first launch of a new Claude Code version for seconds, and
  /// the caller is the panel opening. If it fails, the call that uses it fails the same way a new launch would.
  func prepareEnrich(knownWords: Set<String>) -> Prepared {
    let system = ExplanationPrompt.iPlusOneSystem(knownWords: knownWords)
    let process = enrichProcess(system: system)
    Task.detached { try? process.launch() }
    return Prepared(process: process, executable: executable, system: system, launched: .now)
  }

  /// The i+1 example and Hint for a dictionary word, streamed: yields the parsed fields after every text chunk.
  /// Sends only the dictionary entry. Uses `prepared` if it is still running and was launched for this executable
  /// and these Known words, otherwise stops it and launches a new process. Cancelling the consuming task stops the `claude` process.
  func enrich(
    word: String, reading: String, entry: DictionaryEntry, knownWords: Set<String>,
    needsMeaning: Bool = false, prepared: Prepared? = nil
  ) -> AsyncThrowingStream<Enrichment, Error> {
    let system = ExplanationPrompt.iPlusOneSystem(knownWords: knownWords)
    let process: ChildProcess
    if let prepared, prepared.fits(self, system: system) {
      process = prepared.process
    } else {
      prepared?.stop()
      process = enrichProcess(system: system)
    }
    let message = Self.userMessage(
      ExplanationPrompt.enrichmentInput(
        word: word, reading: reading, entry: entry, needsMeaning: needsMeaning))
    return AsyncThrowingStream { continuation in
      let reader = Task.detached {
        do {
          var text = ""
          let lines = try process.lines()
          process.send(message)
          for try await line in lines {
            switch try Self.streamEvent(line) {
            case .text(let chunk):
              text += chunk
              continuation.yield(ExplanationPrompt.enrichment(fromStreamedText: text))
            case .final(let fullText):
              // Covers a CLI that sends no partial chunks: the final text is authoritative.
              if !fullText.isEmpty {
                continuation.yield(
                  ExplanationPrompt.enrichment(fromStreamedText: fullText, complete: true))
              }
              // The answer is complete; the CLI takes another 0.25–1.8 s to exit (onTermination stops it).
              continuation.finish()
              return
            case .other:
              continue
            }
          }
          // Only reached without a result line (crash, logged out): the exit status explains why.
          try Self.check(await process.exit())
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

  /// The prompt goes over stdin (`--input-format stream-json`), so a launched-ahead process and a new one are
  /// called the same way.
  private func enrichProcess(system: String) -> ChildProcess {
    let arguments =
      Self.arguments(
        prompt: nil, system: system, model: ExplanationPrompt.enrichModel,
        effort: ExplanationPrompt.enrichEffort, format: "stream-json")
      + ["--input-format", "stream-json", "--verbose", "--include-partial-messages"]
      // Thinking adds 2–3 s and isn't needed for one sentence. Haiku may still think sometimes (measured 3/8).
      + ["--settings", #"{"alwaysThinkingEnabled":false}"#]
    return ChildProcess(
      executable: executable, arguments: arguments, environment: ["MAX_THINKING_TOKENS": "0"],
      input: true)
  }

  /// One stream-json input line: a user message.
  static func userMessage(_ text: String) -> Data {
    let message: [String: Any] = ["type": "user", "message": ["role": "user", "content": text]]
    var line = (try? JSONSerialization.data(withJSONObject: message)) ?? Data()
    line.append(UInt8(ascii: "\n"))
    return line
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
  /// Without `prompt`, the prompt comes over stdin.
  static func arguments(
    prompt: String?, system: String, model: String, effort: String, format: String = "json"
  ) -> [String] {
    ["-p"] + (prompt.map { [$0] } ?? []) + [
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

  /// Returns at the result line rather than at exit, which comes 0.25–1.8 s later.
  private func call(_ arguments: [String]) async throws -> [String: Any] {
    let process = ChildProcess(executable: executable, arguments: arguments)
    return try await withTaskCancellationHandler {
      defer { process.terminate() }
      for try await line in try process.lines() {
        let data = Data(line.utf8)
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          object["type"] as? String == "result"
        else { continue }
        return try Self.result(from: data)
      }
      try Task.checkCancellation()
      try Self.check(await process.exit())
      throw Failure.malformedResponse  // exited cleanly without a result
    } onCancel: {
      process.terminate()
    }
  }

  /// Runs a short command to the end; cancelling the calling task terminates it.
  private static func run(_ executable: URL, _ arguments: [String], timeout: Duration) async throws
    -> Data
  {
    let (output, exit) = try await ChildProcess(
      executable: executable, arguments: arguments, timeout: timeout
    ).output()
    if exit.signalled { throw Failure.timedOut }
    if output.isEmpty { try check(exit, evenOnSuccess: true) }
    return output
  }

  /// Turns a failed exit into the CLI's own error message.
  private static func check(_ exit: ChildProcess.Exit, evenOnSuccess: Bool = false) throws {
    guard exit.status != 0 || evenOnSuccess else { return }
    if exit.signalled { throw Failure.timedOut }
    let detail = String(decoding: exit.stderr, as: UTF8.self).trimmingCharacters(
      in: .whitespacesAndNewlines)
    throw Failure.failed(detail.isEmpty ? "exit code \(exit.status)" : detail)
  }
}
