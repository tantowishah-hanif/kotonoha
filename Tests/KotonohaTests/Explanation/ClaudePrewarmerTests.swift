import Foundation
import Testing

@testable import Kotonoha

/// One `claude` waits for the next i+1 call, so that call skips Claude Code's startup.
@MainActor
@Suite struct ClaudePrewarmerTests {
  private static let reply = "EXAMPLE: <b>生物</b>を見た。\nTRANSLATION: I saw it.\nHINT: h"

  @Test func warmLaunchesOneProcessOnly() async throws {
    let fake = try FakeClaude(FakeClaude.result(Self.reply))
    let prewarmer = ClaudePrewarmer()
    defer { prewarmer.stop() }
    prewarmer.warm(client: fake.client, knownWords: [])
    prewarmer.warm(client: fake.client, knownWords: [])
    #expect(await eventually { fake.launches == 1 })
    #expect(fake.launches == 1)
    #expect(fake.calls == 0)
  }

  @Test func otherKnownWordsReplaceTheWaitingProcess() async throws {
    let fake = try FakeClaude(FakeClaude.result(Self.reply))
    let prewarmer = ClaudePrewarmer()
    defer { prewarmer.stop() }
    prewarmer.warm(client: fake.client, knownWords: ["猫"])
    #expect(await eventually { fake.launches == 1 })
    prewarmer.warm(client: fake.client, knownWords: ["犬"])
    #expect(await eventually { fake.launches == 2 && fake.terminations == 1 })
  }

  /// Claude Code moved (or a test swapped it): the process launched for the old one isn't used.
  @Test func anotherClientReplacesTheWaitingProcess() async throws {
    let old = try FakeClaude(FakeClaude.result(Self.reply))
    let new = try FakeClaude(FakeClaude.result(Self.reply))
    let prewarmer = ClaudePrewarmer()
    defer { prewarmer.stop() }
    prewarmer.warm(client: old.client, knownWords: [])
    #expect(await eventually { old.launches == 1 })
    prewarmer.warm(client: new.client, knownWords: [])
    #expect(await eventually { new.launches == 1 && old.terminations == 1 })
  }

  /// A waiting process that died (crash, logout) isn't kept: the next warm launches another.
  @Test func aWaitingProcessThatDiedIsReplaced() async throws {
    let fake = try FakeClaude(FakeClaude.result(Self.reply), firstLaunchExits: true)
    let prewarmer = ClaudePrewarmer()
    defer { prewarmer.stop() }
    #expect(
      await eventually(timeout: .seconds(5)) {
        prewarmer.warm(client: fake.client, knownWords: [])
        return fake.launches == 2
      })
    let taken = try #require(prewarmer.take())
    defer { taken.stop() }
    #expect(taken.isUsable)
  }

  @Test func stopTerminatesTheWaitingProcess() async throws {
    let fake = try FakeClaude(FakeClaude.result(Self.reply))
    let prewarmer = ClaudePrewarmer()
    prewarmer.warm(client: fake.client, knownWords: [])
    #expect(await eventually { fake.launches == 1 })
    prewarmer.stop()
    #expect(await eventually { fake.terminations == 1 })
    #expect(prewarmer.take()?.launched == nil)
  }

  @Test func takeHandsTheProcessOverOnce() async throws {
    let fake = try FakeClaude(FakeClaude.result(Self.reply))
    let prewarmer = ClaudePrewarmer()
    prewarmer.warm(client: fake.client, knownWords: [])
    let taken = try #require(prewarmer.take())
    defer { taken.stop() }
    #expect(taken.isUsable)
    #expect(prewarmer.take()?.launched == nil)
  }

  /// A panel's call uses the waiting process and leaves a new one waiting, so Regenerate skips the startup.
  @Test func aPanelsNextCallUsesTheWaitingProcess() async throws {
    let fake = try FakeClaude(FakeClaude.result(Self.reply))
    let store = try makeStore(entries: [
      (1, true, entry(["生物"], [("せいぶつ", ["*"])], pos: ["n"], glosses: ["living thing"]))
    ])
    let settings = testSettings()
    settings.aiEnabled = true
    settings.keepHistory = false
    let app = AppState(settings: settings, store: store, historyURL: nil)
    app.claude = fake.client
    defer { app.prewarmer.stop() }
    let m = PanelModel(app: app)
    m.open(with: "生物")
    #expect(await eventually { m.ai == .done })
    #expect(await eventually { fake.launches == 2 })  // the one that answered, and one waiting
    m.regenerate()
    #expect(await eventually { m.ai == .done })
    #expect(fake.calls == 2)
    #expect(await eventually { fake.launches == 3 })  // Regenerate used the waiting one, not a new one
    #expect(fake.launches == 3)
  }
}
