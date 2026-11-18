import CoreGraphics
import Testing

@testable import Kotonoha

/// Capture and selection are faked: the real ones would show the Screen Recording prompt and cover the screen.
@MainActor
struct ScreenLookupTests {
  struct Opened: Equatable {
    let text: String
    let notice: PanelModel.Notice?
  }

  final class FakeScreen {
    var opened: [Opened] = []
    var hasPermission = true
    var grantsWhenAsked = false
    var permissionRequests = 0
    var captures = 0
    var captureError: (any Error)?
    /// The lines in the selected part of the screen; nil cancels.
    var selection: [String]?
    var focusRestored = 0
  }

  let fake = FakeScreen()
  let lookup: ScreenLookup

  init() throws {
    let screen = FrozenScreen(
      image: try #require(TextImage.render([])),
      frame: CGRect(x: 0, y: 0, width: 1200, height: 125),
      scale: 1)
    let steps = ScreenLookupSteps(
      hasPermission: { [fake] in fake.hasPermission },
      requestPermission: { [fake] in
        fake.permissionRequests += 1
        return fake.grantsWhenAsked
      },
      capture: { [fake] in
        fake.captures += 1
        if let error = fake.captureError { throw error }
        return screen
      },
      select: { [fake] _ in fake.selection.flatMap { TextImage.render($0) } },
      rememberFrontmostApp: { [fake] in { fake.focusRestored += 1 } })
    lookup = ScreenLookup(steps: steps) { [fake] text, notice in
      fake.opened.append(Opened(text: text, notice: notice))
    }
  }

  @Test(arguments: [
    (["会議"], "会議"),
    (["会議の資料を", "共有しました"], "会議の資料を共有しました"),
  ])
  func recognizedTextOpensThePanel(lines: [String], expected: String) async throws {
    let image = try #require(TextImage.render(lines))
    let task = try #require(lookup.lookUp(in: image))
    await task.value
    #expect(fake.opened == [Opened(text: expected, notice: nil)])
  }

  @Test func blankSelectionSaysNoTextFound() async throws {
    let image = try #require(TextImage.render([]))
    let task = try #require(lookup.lookUp(in: image))
    await task.value
    #expect(
      fake.opened == [Opened(text: "", notice: .message(tr("No text found in the selection.")))])
  }

  @Test func tallSelectionWithoutTextSaysVerticalTextCantBeRead() async throws {
    let column = try #require(TextImage.render(["", ""], width: 60))
    #expect(column.height > column.width * 2)
    let task = try #require(lookup.lookUp(in: column))
    await task.value
    #expect(
      fake.opened == [
        Opened(
          text: "", notice: .message(tr("No horizontal text found. Vertical text can't be read.")))
      ])
  }

  @Test func secondTriggerIsIgnoredWhileOneRuns() async throws {
    let image = try #require(TextImage.render(["会議"]))
    let first = try #require(lookup.lookUp(in: image))
    #expect(lookup.isRunning)
    #expect(lookup.lookUp(in: image) == nil)
    await first.value
    #expect(lookup.isRunning == false)
    #expect(fake.opened.count == 1)

    let again = try #require(lookup.lookUp(in: image), "accepted again once finished")
    await again.value
    #expect(fake.opened.count == 2)
  }

  @Test func selectedTextOpensThePanel() async {
    fake.selection = ["会議"]
    await lookup.start()?.value
    #expect(fake.opened == [Opened(text: "会議", notice: nil)])
    #expect(fake.focusRestored == 0)
  }

  @Test func cancelledSelectionOpensNoPanelAndHandsFocusBack() async {
    fake.selection = nil
    await lookup.start()?.value
    #expect(fake.captures == 1)
    #expect(fake.opened.isEmpty)
    #expect(fake.focusRestored == 1)
  }

  @Test func withoutPermissionAsksOncePerLaunchThenShowsTheNotice() async {
    fake.hasPermission = false
    await lookup.start()?.value
    await lookup.start()?.value
    #expect(fake.permissionRequests == 1)
    #expect(fake.captures == 0)
    #expect(
      fake.opened == [
        Opened(text: "", notice: .screenRecordingPermission),
        Opened(text: "", notice: .screenRecordingPermission),
      ])
  }

  @Test func permissionGrantedWhenAskedCapturesRightAway() async {
    fake.hasPermission = false
    fake.grantsWhenAsked = true
    fake.selection = ["会議"]
    await lookup.start()?.value
    #expect(fake.permissionRequests == 1)
    #expect(fake.opened == [Opened(text: "会議", notice: nil)])
  }

  @Test func permissionDeniedDuringCaptureShowsThePermissionNotice() async {
    fake.captureError = ScreenCaptureError.permissionDenied
    await lookup.start()?.value
    #expect(fake.opened == [Opened(text: "", notice: .screenRecordingPermission)])
  }

  @Test func noDisplayShowsItsMessage() async {
    fake.captureError = ScreenCaptureError.noDisplay
    await lookup.start()?.value
    #expect(
      fake.opened == [Opened(text: "", notice: .message(userMessage(ScreenCaptureError.noDisplay)))]
    )
  }

  @Test func cancelledCaptureOpensNoPanel() async {
    fake.captureError = CancellationError()
    await lookup.start()?.value
    #expect(fake.opened.isEmpty)
  }
}
