import AppKit

/// Screen lookup (⌥⇧Space, ADR 0010): capture the display under the pointer → the user selects text on the frozen
/// screen → read it on this Mac → open it in the panel like Copied text. One lookup at a time.
@MainActor
final class ScreenLookup {
  /// Opens a panel with the text, or an empty one showing the notice.
  typealias OpenPanel = @MainActor (_ text: String, _ notice: PanelModel.Notice?) -> Void

  private(set) var isRunning = false
  private var askedForPermission = false
  private let steps: ScreenLookupSteps
  private let openPanel: OpenPanel

  init(steps: ScreenLookupSteps = ScreenLookupSteps(), openPanel: @escaping OpenPanel) {
    self.steps = steps
    self.openPanel = openPanel
  }

  /// ⌥⇧Space. Returns nil, doing nothing, while a lookup is already in progress.
  @discardableResult
  func start() -> Task<Void, Never>? {
    run { [self] in await captureAndSelect() }
  }

  /// Finishes a lookup from an already selected image: for the end-to-end run and tests, which can't capture the
  /// screen without the permission prompt. Returns nil, doing nothing, while a lookup is already in progress.
  @discardableResult
  func lookUp(in image: CGImage) -> Task<Void, Never>? {
    run { [self] in await recognize(image) }
  }

  private func run(_ work: @escaping @MainActor () async -> Void) -> Task<Void, Never>? {
    guard !isRunning else { return nil }
    isRunning = true
    return Task {
      await work()
      isRunning = false
    }
  }

  private func captureAndSelect() async {
    guard steps.hasPermission() || requestPermissionOnce() else {
      openPanel("", .screenRecordingPermission)
      return
    }
    // The overlay activates Kotonoha; a cancelled selection hands focus back to the app being read.
    let restoreFocus = steps.rememberFrontmostApp()
    do {
      let screen = try await steps.capture()
      guard let selection = await steps.select(screen) else {
        restoreFocus()
        return
      }
      await recognize(selection)
    } catch ScreenCaptureError.permissionDenied {
      openPanel("", .screenRecordingPermission)
    } catch is CancellationError {
    } catch {
      openPanel("", .message(userMessage(error)))
    }
  }

  /// Once per launch: macOS only prompts the first time, and a granted permission applies after a relaunch.
  private func requestPermissionOnce() -> Bool {
    guard !askedForPermission else { return false }
    askedForPermission = true
    return steps.requestPermission()
  }

  private func recognize(_ image: CGImage) async {
    do {
      let text = try await TextRecognizer.recognize(image)
      openPanel(text, text.isEmpty ? .message(Self.nothingFound(in: image)) : nil)
    } catch is CancellationError {
    } catch {
      openPanel("", .message(userMessage(error)))
    }
  }

  /// Vision reads only horizontal lines, so a tall, narrow selection is most likely a vertical (縦書き) column.
  private static func nothingFound(in image: CGImage) -> String {
    image.height > image.width * 2
      ? tr("No horizontal text found. Vertical text can't be read.")
      : tr("No text found in the selection.")
  }
}
