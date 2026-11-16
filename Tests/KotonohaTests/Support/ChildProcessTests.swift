import Foundation
import Testing

@testable import Kotonoha

struct ChildProcessTests {
  private let shell = URL(filePath: "/bin/sh")

  @Test func collectsStdoutAndExitStatus() async throws {
    let (output, exit) = try await ChildProcess(
      executable: shell, arguments: ["-c", "printf hello; exit 3"]
    ).output()
    #expect(String(decoding: output, as: UTF8.self) == "hello")
    #expect(exit.status == 3)
    #expect(exit.signalled == false)
  }

  /// A child writing more than a pipe buffer (64 KB) to stderr must not stall waiting for a reader.
  @Test(.timeLimit(.minutes(1))) func drainsLargeStderrWhileRunning() async throws {
    let (output, exit) = try await ChildProcess(
      executable: shell, arguments: ["-c", "head -c 200000 /dev/zero >&2; printf done"]
    ).output()
    #expect(String(decoding: output, as: UTF8.self) == "done")
    #expect(exit.stderr.count == 200_000)
  }

  @Test func readsLinesIncludingAnUnterminatedLastOne() async throws {
    var lines: [String] = []
    for await line in try ChildProcess(executable: shell, arguments: ["-c", "printf 'a\\nb\\nc'"])
      .lines()
    {
      lines.append(line)
    }
    #expect(lines == ["a", "b", "c"])
  }

  /// FileHandle.bytes reads one pipe at a time across the app: a quiet child held up the others for 2 s.
  @Test(.timeLimit(.minutes(1))) func aQuietChildDoesntHoldUpAnotherChildsOutput() async throws {
    let quiet = ChildProcess(executable: shell, arguments: ["-c", "sleep 3; echo late"])
    let waiting = Task { for await _ in try quiet.lines() {} }
    defer {
      quiet.terminate()
      waiting.cancel()
    }
    try await Task.sleep(for: .milliseconds(200))
    let start = ContinuousClock.now
    var first: String?
    for await line in try ChildProcess(executable: shell, arguments: ["-c", "echo now"]).lines() {
      first = line
      break
    }
    #expect(first == "now")
    #expect(ContinuousClock.now - start < .seconds(1))
  }

  @Test func sendsInputToAProcessLaunchedAhead() async throws {
    let child = ChildProcess(
      executable: shell, arguments: ["-c", "read -r line; echo \"got $line\""], input: true)
    try child.launch()
    #expect(child.isAlive)
    let lines = try child.lines()
    child.send(Data("hi\n".utf8))
    var first: String?
    for await line in lines {
      first = line
      break
    }
    #expect(first == "got hi")
  }

  /// Without F_SETNOSIGPIPE, writing to a closed pipe raises SIGPIPE and kills the app.
  @Test func sendingToAChildThatExitedDoesNothing() async throws {
    let child = ChildProcess(executable: shell, arguments: ["-c", "exit 0"], input: true)
    _ = try await child.output()
    #expect(child.isAlive == false)
    child.send(Data(repeating: 65, count: 200_000))
  }

  @Test func terminatedBeforeStartNeverLaunches() async throws {
    let marker = FileManager.default.temporaryDirectory.appending(path: "kb-child-\(UUID())")
    let child = ChildProcess(executable: shell, arguments: ["-c", "touch '\(marker.path)'"])
    child.terminate()
    await #expect(throws: CancellationError.self) { try await child.output() }
    #expect(FileManager.default.fileExists(atPath: marker.path) == false)
  }

  @Test(.timeLimit(.minutes(1))) func cancellingTheTaskTerminatesTheProcess() async throws {
    let started = ContinuousClock.now
    let task = Task {
      try await ChildProcess(executable: shell, arguments: ["-c", "sleep 30"]).output()
    }
    try await Task.sleep(for: .milliseconds(200))
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(ContinuousClock.now - started < .seconds(10))
  }
}
