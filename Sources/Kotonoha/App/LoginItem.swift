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

  /// Only an installed copy touches the login item: macOS points it at whichever copy last asked for its status,
  /// so an E2E run or the build folder's copy would make the next login start that copy.
  nonisolated static func isInstalledCopy(isE2E: Bool, bundlePath: String) -> Bool {
    !isE2E && bundlePath.hasSuffix(".app") && !bundlePath.contains("/build/")
      && !bundlePath.contains("/.build/")
  }

  static var isAvailable: Bool {
    isInstalledCopy(
      isE2E: UserDefaults.standard.string(forKey: "E2EOutput") != nil,
      bundlePath: Bundle.main.bundlePath)
  }

  static var state: State {
    guard isAvailable else { return .off }
    return switch SMAppService.mainApp.status {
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
    !configured && isInstalledCopy(isE2E: isE2E, bundlePath: bundlePath)
  }

  /// Turns it on at first launch (see `shouldEnableOnLaunch`). Later launches only read its status, which points
  /// it back at this copy if a build-folder copy had taken it over. Failures are ignored: Settings shows the state.
  static func setUpAtLaunch(defaults: UserDefaults = .standard) {
    guard
      shouldEnableOnLaunch(
        configured: defaults.bool(forKey: configuredKey),
        isE2E: defaults.string(forKey: "E2EOutput") != nil, bundlePath: Bundle.main.bundlePath)
    else {
      _ = state
      return
    }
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
