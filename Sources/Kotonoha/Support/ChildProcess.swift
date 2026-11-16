import Foundation
import os

/// A child process that never blocks a Swift concurrency thread. stderr is drained while it runs (a full pipe
/// would stall the child), and `terminate()` is safe before, during and after launch: a process terminated
/// before `launch()` never launches. With `input`, it can be launched ahead and sent its input later.
final class ChildProcess: @unchecked Sendable {
  // @unchecked: `process` and the pipes are configured in init and then only touched under `state`'s lock or
  // through thread-safe Foundation calls (run, terminate, file handle reads and writes).
  struct Exit: Sendable {
    let status: Int32
    let signalled: Bool
    let stderr: Data
  }

  private struct State {
    var started = false
    var timed = false
    var terminated = false
    var exited = false
    var stderrClosed = false
    var errors = Data()
    var waiters: [CheckedContinuation<Exit, Never>] = []
  }

  private let process = Process()
  private let stdout = Pipe()
  private let stderr = Pipe()
  private let stdin: Pipe?
  private let timeout: Duration
  private let state = OSAllocatedUnfairLock(initialState: State())

  init(
    executable: URL, arguments: [String], environment: [String: String] = [:],
    timeout: Duration = .seconds(120), input: Bool = false
  ) {
    self.timeout = timeout
    process.executableURL = executable
    process.arguments = arguments
    process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
    // Outside any project, so no CLAUDE.md or project settings are picked up.
    process.currentDirectoryURL = FileManager.default.temporaryDirectory
    process.standardOutput = stdout
    process.standardError = stderr
    if input {
      let pipe = Pipe()
      // Writing to a child that already exited must fail (EPIPE), not kill the app with SIGPIPE.
      _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
      stdin = pipe
      process.standardInput = pipe
    } else {
      stdin = nil
      process.standardInput = FileHandle.nullDevice  // otherwise `claude -p` waits 3 s for stdin
    }
  }

  /// Neither exited nor terminated (it may still be launching).
  var isAlive: Bool { state.withLock { !$0.exited && !$0.terminated } }

  /// Writes to stdin (`input: true`). A failed write is ignored: stdout and the exit status tell what happened.
  func send(_ data: Data) {
    try? stdin?.fileHandleForWriting.write(contentsOf: data)
  }

  /// Launches the process; its stdout, line by line.
  func lines() throws -> AsyncStream<String> {
    try launch()
    startTimeout()
    let (lines, continuation) = AsyncStream<String>.makeStream()
    let pending = OSAllocatedUnfairLock(initialState: Data())
    readStdout { chunk in
      let complete = pending.withLock { buffer -> [String] in
        buffer.append(chunk)
        var complete: [String] = []
        while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
          complete.append(String(decoding: buffer[..<newline], as: UTF8.self))
          buffer.removeSubrange(...newline)
        }
        return complete
      }
      complete.forEach { continuation.yield($0) }
    } end: {
      let rest = pending.withLock { $0 }
      if !rest.isEmpty { continuation.yield(String(decoding: rest, as: UTF8.self)) }
      continuation.finish()
    }
    return lines
  }

  /// Runs the process to the end; its whole stdout. Cancelling the calling task terminates it.
  func output() async throws -> (Data, Exit) {
    try await withTaskCancellationHandler {
      try launch()
      startTimeout()
      let collected = OSAllocatedUnfairLock(initialState: Data())
      let data = await withCheckedContinuation { continuation in
        readStdout { chunk in
          collected.withLock { $0.append(chunk) }
        } end: {
          continuation.resume(returning: collected.withLock { $0 })
        }
      }
      let exit = await exit()
      try Task.checkCancellation()
      return (data, exit)
    } onCancel: {
      terminate()
    }
  }

  /// Through a readability handler, not `FileHandle.bytes`: those reads are serialized app-wide, so one quiet
  /// child held up every other child's output (measured: a child that printed at once was read 2 s later).
  private func readStdout(
    _ chunk: @escaping @Sendable (Data) -> Void, end: @escaping @Sendable () -> Void
  ) {
    stdout.fileHandleForReading.readabilityHandler = { handle in
      let data = handle.availableData
      if data.isEmpty {
        handle.readabilityHandler = nil
        end()
      } else {
        chunk(data)
      }
    }
  }

  /// Waits until the process has exited and its stderr is fully read.
  func exit() async -> Exit {
    await withCheckedContinuation { continuation in
      let ready = state.withLock { state -> Exit? in
        guard let exit = exitIfDone(state) else {
          state.waiters.append(continuation)
          return nil
        }
        return exit
      }
      if let ready { continuation.resume(returning: ready) }
    }
  }

  func terminate() {
    let running = state.withLock { state in
      state.terminated = true
      return state.started && !state.exited
    }
    if running { process.terminate() }
  }

  /// Starts the process if it hasn't started yet.
  func launch() throws {
    try state.withLock { state in
      guard !state.started else { return }
      guard !state.terminated else { throw CancellationError() }
      stderr.fileHandleForReading.readabilityHandler = { [weak self] handle in
        let chunk = handle.availableData
        if chunk.isEmpty { handle.readabilityHandler = nil }
        self?.update { state in
          if chunk.isEmpty { state.stderrClosed = true } else { state.errors.append(chunk) }
        }
      }
      process.terminationHandler = { [weak self] _ in self?.update { $0.exited = true } }
      do {
        try process.run()
      } catch {
        stderr.fileHandleForReading.readabilityHandler = nil
        throw error
      }
      state.started = true
    }
  }

  /// Counts from the first read, not from launch, so a process launched ahead can wait for its input.
  private func startTimeout() {
    let first = state.withLock { state in
      defer { state.timed = true }
      return !state.timed
    }
    guard first else { return }
    let launched = process
    DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(Int(timeout.components.seconds)))
    {
      if launched.isRunning { launched.terminate() }
    }
  }

  private func update(_ change: @Sendable (inout State) -> Void) {
    let (exit, waiters) = state.withLock { state -> (Exit?, [CheckedContinuation<Exit, Never>]) in
      change(&state)
      guard let exit = exitIfDone(state) else { return (nil, []) }
      defer { state.waiters = [] }
      return (exit, state.waiters)
    }
    if let exit { waiters.forEach { $0.resume(returning: exit) } }
  }

  private func exitIfDone(_ state: State) -> Exit? {
    guard state.exited, state.stderrClosed else { return nil }
    return Exit(
      status: process.terminationStatus, signalled: process.terminationReason == .uncaughtSignal,
      stderr: state.errors)
  }
}
