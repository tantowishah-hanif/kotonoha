import AppKit
import Carbon.HIToolbox
import ServiceManagement

/// "Open at login", via macOS's login items (SMAppService). macOS keeps the on/off state; Kotonoha only
/// turns it on once by itself, on the first launch of an installed copy.
@MainActor
enum LoginItem {
  enum State: Equatable {
    case on
    case off
    /// Registered, but switched off in System Settings → General → Login Items.
    case needsApproval
  }

  nonisolated static let configuredKey = "loginItemConfigured"

  static var state: State {
    switch SMAppService.mainApp.status {
    case .enabled: .on
    case .requiresApproval: .needsApproval
    default: .off
    }
  }

  static func set(_ on: Bool) throws {
    if on {
      try SMAppService.mainApp.register()
    } else {
      try SMAppService.mainApp.unregister()
    }
  }

  static func openLoginItemsSettings() { SMAppService.openSystemSettingsLoginItems() }

  /// Turn it on by default only once, and only for an installed app: never for E2E runs or the build folder
  /// copy, and never again after the user switched it off.
  nonisolated static func shouldEnableOnLaunch(configured: Bool, isE2E: Bool, bundlePath: String)
    -> Bool
  {
    guard !configured, !isE2E else { return false }
    return bundlePath.hasSuffix(".app") && !bundlePath.contains("/build/")
      && !bundlePath.contains("/.build/")
  }

  /// Turns it on at first launch (see `shouldEnableOnLaunch`). Failures are ignored: Settings shows the state.
  static func enableOnFirstLaunch(defaults: UserDefaults = .standard) {
    guard
      shouldEnableOnLaunch(
        configured: defaults.bool(forKey: configuredKey),
        isE2E: defaults.string(forKey: "E2EOutput") != nil, bundlePath: Bundle.main.bundlePath)
    else { return }
    defaults.set(true, forKey: configuredKey)
    try? set(true)
  }

  /// Whether macOS started the app as a login item (then no panel pops up at startup).
  static var launchedAtLogin: Bool {
    guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
    return event.eventID == kAEOpenApplication
      && event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue
        == OSType(keyAELaunchedAsLogInItem)
  }
}
