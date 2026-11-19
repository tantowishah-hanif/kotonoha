import AppKit
import Carbon.HIToolbox
import SwiftUI

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
  private var statusItem: NSStatusItem?
  private var hotKey: HotKey?
  private var screenLookupHotKey: HotKey?
  /// Lazy so the move from the old name (KotobaBar) runs before the settings are first read.
  private(set) lazy var settings = AppSettings()
  private(set) lazy var state = AppState(
    settings: settings,
    // End-to-end runs pass -HistoryFile so they never touch the real History.
    historyURL: UserDefaults.standard.string(forKey: "HistoryFile").map { URL(filePath: $0) }
      ?? HistoryStore.defaultURL)
  private(set) lazy var libraryModel = LibraryModel(anki: settings.anki)
  private(set) lazy var screenLookup = ScreenLookup { [weak self] text, notice in
    self?.showPanel(text: text, notice: notice)
  }
  /// Open panels, oldest first; the last one is the most recently shown.
  private(set) var panels: [(window: KotonohaPanel, model: PanelModel)] = []
  /// More panels than this and the oldest closes, so they can't pile up unnoticed.
  static let maxPanels = 5
  private(set) lazy var settingsWindow: NSWindow = makeWindow(
    title: "Kotonoha Settings", view: SettingsView(app: state, settings: settings))
  private(set) lazy var libraryWindow: NSWindow = makeWindow(
    title: "Kotonoha Library", view: LibraryView(model: libraryModel), resizable: true)
  private(set) lazy var historyWindow: NSWindow = makeWindow(
    title: "Kotonoha History",
    view: HistoryView(
      history: state.history, settings: settings,
      openWord: { [weak self] word in self?.showPanel(text: word) }),
    resizable: true)

  static func main() {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    // NSApplication.delegate is weak; keep the delegate (and its status item and hotkey) alive explicitly.
    withExtendedLifetime(delegate) { app.run() }
  }

  /// Read before launch finishes: the launch Apple event is only current until then.
  private var launchedAtLogin = false

  func applicationWillFinishLaunching(_ notification: Notification) {
    LegacyMigration.run()
    launchedAtLogin = LoginItem.launchedAtLogin
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    L10n.settings = settings
    NSApp.mainMenu = MainMenu.make()
    // On a full menu bar a new item lands at the far left, under the MacBook notch. Start it near the right
    // instead (undocumented macOS key: distance from the right edge; ⌘-dragging the icon overwrites it).
    let positionKey = "NSStatusItem Preferred Position Kotonoha"
    if UserDefaults.standard.object(forKey: positionKey) == nil {
      UserDefaults.standard.set(260.0, forKey: positionKey)
    }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    // A Japanese dictionary symbol; as a template image it follows the menu bar's light/dark appearance.
    let icon = NSImage(
      systemSymbolName: "character.book.closed.ja", accessibilityDescription: "Kotonoha")
    icon?.isTemplate = true
    item.button?.image = icon
    // Lets macOS remember where the user ⌘-drags the icon (otherwise it lands under the notch on a full menu bar).
    item.autosaveName = "Kotonoha"
    let menu = NSMenu()
    menu.delegate = self
    buildMenu(menu)
    item.menu = menu
    statusItem = item

    if let output = UserDefaults.standard.string(forKey: "E2EOutput") {
      E2E.run(app: self, output: URL(filePath: output))
      return
    }
    SingleInstance.quitOlderCopies()
    registerHotKey()
    LoginItem.setUpAtLaunch()
    Task { await state.checkSetup() }
    // Show the panel at launch so setup problems are visible even if the icon is hidden; not when macOS
    // starts the app at login, where it waits quietly for ⌥Space.
    if !launchedAtLogin {
      showPanel(text: NSPasteboard.general.string(forType: .string) ?? "")
    }
  }

  func applicationWillTerminate(_ notification: Notification) {
    state.history.flush()
  }

  /// Rebuilt each time it opens, so it follows the app language setting.
  func menuNeedsUpdate(_ menu: NSMenu) {
    buildMenu(menu)
  }

  private func buildMenu(_ menu: NSMenu) {
    menu.removeAllItems()
    menu.addItem(
      withTitle: tr("Open Kotonoha  (⌥Space)"), action: #selector(openFromMenu), keyEquivalent: "")
    menu.addItem(
      withTitle: tr("Look Up from Screen  (⌥⇧Space)"), action: #selector(lookUpFromScreen),
      keyEquivalent: "")
    menu.addItem(withTitle: tr("History…"), action: #selector(openHistory), keyEquivalent: "y")
    menu.addItem(withTitle: tr("Library…"), action: #selector(openLibrary), keyEquivalent: "l")
    menu.addItem(withTitle: tr("Settings…"), action: #selector(openSettings), keyEquivalent: ",")
    menu.addItem(
      withTitle: tr("Close All Panels"), action: #selector(closeAllPanels), keyEquivalent: "")
    menu.addItem(.separator())
    menu.addItem(
      withTitle: tr("Quit Kotonoha"), action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q")
  }

  /// ⌥Space opens the panel with the clipboard word, so the app works even when the icon is hidden under the notch.
  /// ⌥⇧Space starts a Screen lookup.
  private func registerHotKey() {
    do {
      hotKey = try HotKey(keyCode: kVK_Space, modifiers: optionKey) { [weak self] in
        self?.showPanel(text: NSPasteboard.general.string(forType: .string) ?? "")
      }
    } catch {
      let alert = NSAlert()
      alert.messageText = tr("⌥Space is already used by another app, so Kotonoha's hotkey is off.")
      alert.informativeText = tr("Open Kotonoha from the dictionary icon in the menu bar instead.")
      alert.runModal()
    }
    do {
      screenLookupHotKey = try HotKey(keyCode: kVK_Space, modifiers: optionKey | shiftKey) {
        [weak self] in self?.screenLookup.start()
      }
    } catch {
      let alert = NSAlert()
      alert.messageText = tr(
        "⌥⇧Space is already used by another app, so the Screen lookup hotkey is off.")
      alert.informativeText = tr(
        "Use Look Up from Screen in the dictionary icon's menu in the menu bar instead.")
      alert.runModal()
    }
  }

  @objc private func openFromMenu() {
    showPanel(text: NSPasteboard.general.string(forType: .string) ?? "")
  }

  @objc private func lookUpFromScreen() {
    screenLookup.start()
  }

  /// A new copied word opens a new panel on top of the previous one, so earlier explanations stay readable.
  /// The same word focuses its existing panel; an empty front panel is reused.
  /// A Screen lookup `notice` shows in an empty panel.
  func showPanel(
    text: String, origin: PanelModel.Origin = .normal, notice: PanelModel.Notice? = nil
  ) {
    let word = text.removingEmojiShortcodes  // as open(with:) stores it, so the same copy finds its panel
    if !word.isEmpty, let existing = panels.first(where: { $0.model.copiedText == word }) {
      bringToFront(existing.window)
      return
    }
    if let front = panels.last, front.model.copiedText.isEmpty, front.model.draft == nil {
      front.model.open(with: word, notice: notice)
      bringToFront(front.window)
      return
    }
    let model = PanelModel(app: state, origin: origin)
    let window = makePanel(model: model)
    if let previous = panels.last?.window, previous.isVisible {
      let topLeft = NSPoint(x: previous.frame.minX + 26, y: previous.frame.maxY - 26)
      window.setFrameTopLeftPoint(topLeft)
    } else if let screen = NSScreen.screens.first(where: {
      $0.frame.contains(NSEvent.mouseLocation)
    }) {
      let frame = screen.visibleFrame
      window.setFrameTopLeftPoint(
        NSPoint(x: frame.midX - window.frame.width / 2, y: frame.maxY - frame.height * 0.12))
    }
    panels.append((window, model))
    model.open(with: word, notice: notice)
    bringToFront(window)
    while panels.count > Self.maxPanels { panels.first?.window.close() }
  }

  /// The most recently shown panel (end-to-end tests drive this one).
  var frontPanel: (window: KotonohaPanel, model: PanelModel)? { panels.last }

  private func bringToFront(_ window: KotonohaPanel) {
    if let index = panels.firstIndex(where: { $0.window === window }) {
      panels.append(panels.remove(at: index))
    }
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
  }

  @objc func closeAllPanels() {
    for panel in panels { panel.window.close() }
  }

  func windowWillClose(_ notification: Notification) {
    guard let window = notification.object as? KotonohaPanel,
      let index = panels.firstIndex(where: { $0.window === window })
    else { return }
    panels[index].model.cancel()
    panels.remove(at: index)
    if panels.isEmpty { state.prewarmer.stop() }
  }

  @objc func openSettings() {
    Task { await state.refreshAnki() }
    settingsWindow.title = tr("Kotonoha Settings")
    present(settingsWindow)
  }

  @objc func openLibrary() {
    Task { await libraryModel.load() }
    libraryWindow.title = tr("Kotonoha Library")
    present(libraryWindow)
  }

  @objc func openHistory() {
    historyWindow.title = tr("Kotonoha History")
    present(historyWindow)
  }

  private func present(_ window: NSWindow) {
    if !window.isVisible { window.center() }
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
  }

  private func makePanel(model: PanelModel) -> KotonohaPanel {
    let panel = KotonohaPanel(
      contentRect: NSRect(x: 0, y: 0, width: 460, height: 300),
      styleMask: [.titled, .closable, .utilityWindow],
      backing: .buffered, defer: false)
    panel.title = "Kotonoha"
    panel.level = .floating
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.delegate = self
    // Open on whichever desktop (Space) is active, including over full-screen apps.
    panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    // A hosting controller (not a bare view) lets the window follow the content's size.
    // Don't add .fullSizeContentView: with content-driven sizing it loops layout and crashes (seen 2026-11-15).
    let hosting = NSHostingController(
      rootView: PanelView(
        model: model,
        openSettings: { [weak self] in self?.openSettings() },
        openLibrary: { [weak self] in self?.openLibrary() },
        openHistory: { [weak self] in self?.openHistory() },
        openWords: { [weak self] words in
          for word in words { self?.showPanel(text: word, origin: .extraction) }
        },
        extractSentence: { [weak self] sentence in
          self?.showPanel(text: sentence, origin: .extraction)
        }))
    hosting.sizingOptions = [.preferredContentSize]
    panel.contentViewController = hosting
    return panel
  }

  private func makeWindow<Content: View>(title: String, view: Content, resizable: Bool = false)
    -> NSWindow
  {
    let window = NSWindow(contentViewController: NSHostingController(rootView: view))
    window.title = title
    window.styleMask = [.titled, .closable, .miniaturizable]
    if resizable { window.styleMask.insert(.resizable) }
    window.isReleasedWhenClosed = false
    window.setFrameAutosaveName(title)
    return window
  }
}
