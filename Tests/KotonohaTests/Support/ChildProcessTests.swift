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
