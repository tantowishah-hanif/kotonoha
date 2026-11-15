import Carbon.HIToolbox

/// Global hotkey via Carbon RegisterEventHotKey: needs no Accessibility permission.
@MainActor
final class HotKey {
  struct RegistrationFailed: Error {
    let status: OSStatus
  }

  private static var actions: [UInt32: () -> Void] = [:]
  private static var handlerInstalled = false
  private var ref: EventHotKeyRef?

  init(keyCode: Int, modifiers: Int, action: @escaping () -> Void) throws {
    Self.installHandlerIfNeeded()
    let id = UInt32(Self.actions.count + 1)
    let hotKeyID = EventHotKeyID(signature: OSType(0x4B42_4152), id: id)  // 'KBAR'
    let status = RegisterEventHotKey(
      UInt32(keyCode), UInt32(modifiers), hotKeyID, GetEventDispatcherTarget(), 0, &ref)
    guard status == noErr else { throw RegistrationFailed(status: status) }
    Self.actions[id] = action
  }

  fileprivate static func fire(_ id: UInt32) {
    actions[id]?()
  }

  private static func installHandlerIfNeeded() {
    guard !handlerInstalled else { return }
    handlerInstalled = true
    var spec = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetEventDispatcherTarget(), hotKeyHandler, 1, &spec, nil, nil)
  }
}

private func hotKeyHandler(
  _: EventHandlerCallRef?, event: EventRef?, _: UnsafeMutableRawPointer?
) -> OSStatus {
  var hotKeyID = EventHotKeyID()
  GetEventParameter(
    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
    MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
  let id = hotKeyID.id
  // Carbon delivers hotkey events on the main thread.
  MainActor.assumeIsolated { HotKey.fire(id) }
  return noErr
}
