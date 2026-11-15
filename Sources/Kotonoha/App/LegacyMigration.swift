import Foundation

/// One-time move from the app's old name (KotobaBar): its settings and its data folder (dictionary, History,
/// Known-words cache). Runs before the settings are read. The old copies are left only if the move fails.
enum LegacyMigration {
  static let oldDomain = "dev.kotobabar.KotobaBar"
  static let doneKey = "migratedFromKotobaBar"
  /// Not carried over: "configured" would stop the renamed app from registering its own login item.
  static let skippedKeys: Set<String> = [LoginItem.configuredKey]

  static func run(defaults: UserDefaults = .standard, support: URL = .applicationSupportDirectory) {
    guard !defaults.bool(forKey: doneKey) else { return }
    copySettings(from: oldSettings(), to: defaults)
    moveFolder(from: support.appending(path: "KotobaBar"), to: support.appending(path: "Kotonoha"))
    defaults.set(true, forKey: doneKey)
  }

  /// Only the old app's own domain (not the global defaults that a suite read would mix in).
  static func oldSettings() -> [String: Any] {
    let keys = CFPreferencesCopyKeyList(
      oldDomain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    guard let keys,
      let values = CFPreferencesCopyMultiple(
        keys, oldDomain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        as? [String: Any]
    else { return [:] }
    return values
  }

  /// Copies settings the new app doesn't have yet; keys naming the old app (status item position) are renamed.
  static func copySettings(from old: [String: Any], to defaults: UserDefaults) {
    for (key, value) in old where !skippedKeys.contains(key) {
      let newKey = key.replacingOccurrences(of: "KotobaBar", with: "Kotonoha")
      if defaults.object(forKey: newKey) == nil { defaults.set(value, forKey: newKey) }
    }
  }

  /// Moves each file the new folder doesn't have yet (History, Known words, dictionary); never overwrites.
  /// The old folder is removed once empty.
  static func moveFolder(from old: URL, to new: URL) {
    let files = FileManager.default
    guard let items = try? files.contentsOfDirectory(atPath: old.path) else { return }
    try? files.createDirectory(at: new, withIntermediateDirectories: true)
    for item in items where !files.fileExists(atPath: new.appending(path: item).path) {
      try? files.moveItem(at: old.appending(path: item), to: new.appending(path: item))
    }
    if (try? files.contentsOfDirectory(atPath: old.path))?.isEmpty == true {
      try? files.removeItem(at: old)
    }
  }
}
