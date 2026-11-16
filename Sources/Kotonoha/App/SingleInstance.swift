import AppKit

/// Carbon hotkeys go to every app that registers them, so two running copies (say the build folder's, started
/// at login, and the installed one) would each open a panel on ⌥Space. The newest launch quits older copies.
@MainActor
enum SingleInstance {
  static func quitOlderCopies() {
    let current = NSRunningApplication.current
    guard let id = current.bundleIdentifier else { return }
    for other in NSRunningApplication.runningApplications(withBundleIdentifier: id)
    where other.processIdentifier != current.processIdentifier
      && isOlder(other.launchDate, than: current.launchDate)
    {
      other.terminate()  // a normal quit: the old copy still saves History in applicationWillTerminate
    }
  }

  /// Copies started without Launch Services (scripts/e2e.sh runs the binary) have no launch date: they are never
  /// quit and never quit others.
  nonisolated static func isOlder(_ launch: Date?, than current: Date?) -> Bool {
    guard let launch, let current else { return false }
    return launch < current
  }
}
