import AppKit
import Foundation
import Testing

@testable import Kotonoha

@Suite struct LegacyMigrationTests {
  @Test func settingsCarryOverWithoutOverwritingOrTheLoginFlag() throws {
    let defaults = testDefaults()
    defaults.set(false, forKey: "keepHistory")
    LegacyMigration.copySettings(
      from: [
        "aiEnabled": true, "keepHistory": true, LoginItem.configuredKey: true,
        "NSStatusItem Preferred Position KotobaBar": 300.0,
      ], to: defaults)
    #expect(defaults.bool(forKey: "aiEnabled"))
    #expect(defaults.bool(forKey: "keepHistory") == false)  // already set in the new app: kept
    #expect(defaults.object(forKey: LoginItem.configuredKey) == nil)
    #expect(defaults.double(forKey: "NSStatusItem Preferred Position Kotonoha") == 300)
  }

  @Test func dataFolderMovesOnceAndNeverOverwrites() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "kb-mig-\(UUID())")
    let old = root.appending(path: "KotobaBar")
    let new = root.appending(path: "Kotonoha")
    try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
    try Data("db".utf8).write(to: old.appending(path: "dictionary.sqlite"))
    LegacyMigration.moveFolder(from: old, to: new)
    #expect(FileManager.default.fileExists(atPath: new.appending(path: "dictionary.sqlite").path))
    #expect(!FileManager.default.fileExists(atPath: old.path))

    try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
    try Data("other".utf8).write(to: old.appending(path: "dictionary.sqlite"))
    try Data("[]".utf8).write(to: old.appending(path: "history.json"))
    LegacyMigration.moveFolder(from: old, to: new)  // missing files move, existing ones aren't overwritten
    #expect(try Data(contentsOf: new.appending(path: "dictionary.sqlite")) == Data("db".utf8))
    #expect(FileManager.default.fileExists(atPath: new.appending(path: "history.json").path))
    #expect(FileManager.default.fileExists(atPath: old.appending(path: "dictionary.sqlite").path))
  }

  @Test func runsOnlyOnce() throws {
    let defaults = testDefaults()
    let root = FileManager.default.temporaryDirectory.appending(path: "kb-mig-\(UUID())")
    LegacyMigration.run(defaults: defaults, support: root)
    #expect(defaults.bool(forKey: LegacyMigration.doneKey))
  }
}
