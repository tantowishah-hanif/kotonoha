import AppKit
import Testing

@testable import Kotonoha

@MainActor
@Suite struct MainMenuTests {
  /// Without these items the text boxes ignore the standard editing shortcuts.
  @Test(arguments: [
    ("undo:", "z", false), ("redo:", "z", true), ("cut:", "x", false), ("copy:", "c", false),
    ("paste:", "v", false), ("selectAll:", "a", false),
  ])
  func editMenuHasStandardShortcut(
    action: String, key: String, shift: Bool
  ) throws {
    let main = MainMenu.make()
    let edit = try #require(main.items.dropFirst().first?.submenu)
    let item = try #require(edit.items.first { $0.action == Selector((action)) })
    #expect(item.keyEquivalent == key)
    #expect(item.keyEquivalentModifierMask == (shift ? [.command, .shift] : .command))
    #expect(item.target == nil)
  }

  /// The first main menu item is always the application menu, so Edit has to come second.
  @Test func editMenuIsNotTheApplicationMenu() throws {
    let main = MainMenu.make()
    #expect(main.items.count == 2)
    #expect(try #require(main.items.last?.submenu).items.isEmpty == false)
  }
}
