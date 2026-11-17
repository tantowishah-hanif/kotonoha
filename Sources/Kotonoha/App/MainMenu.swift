import AppKit

/// ⌘C, ⌘V, ⌘A, ⌘Z… are key equivalents of the Edit menu, not of text views: without a main menu they do nothing.
/// As an accessory (menu bar) app, Kotonoha never shows this menu bar; it exists for its shortcuts.
@MainActor
enum MainMenu {
  static func make() -> NSMenu {
    let main = NSMenu()
    // The first item is always the application menu, whatever it holds.
    let appItem = main.addItem(withTitle: "Kotonoha", action: nil, keyEquivalent: "")
    appItem.submenu = NSMenu(title: "Kotonoha")
    let editItem = main.addItem(withTitle: tr("Edit"), action: nil, keyEquivalent: "")
    editItem.submenu = editMenu()
    return main
  }

  private static func editMenu() -> NSMenu {
    let menu = NSMenu(title: tr("Edit"))
    // nil targets: each action goes to the first responder, such as the focused text box.
    menu.addItem(withTitle: tr("Undo"), action: Selector(("undo:")), keyEquivalent: "z")
    let redo = menu.addItem(withTitle: tr("Redo"), action: Selector(("redo:")), keyEquivalent: "z")
    redo.keyEquivalentModifierMask = [.command, .shift]
    menu.addItem(.separator())
    menu.addItem(withTitle: tr("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    menu.addItem(withTitle: tr("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    menu.addItem(withTitle: tr("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    menu.addItem(
      withTitle: tr("Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    return menu
  }
}
