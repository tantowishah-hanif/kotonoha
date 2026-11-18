import CoreGraphics
import Testing

@testable import Kotonoha

/// From an already selected image onwards: capturing the screen would show the Screen Recording prompt.
@MainActor
struct ScreenLookupTests {
  struct Opened: Equatable {
    let text: String
    let notice: PanelModel.Notice?
  }

  final class PanelSpy {
    var opened: [Opened] = []
  }

  let spy = PanelSpy()
  let lookup: ScreenLookup

  init() {
    lookup = ScreenLookup { [spy] text, notice in
      spy.opened.append(Opened(text: text, notice: notice))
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
    #expect(spy.opened == [Opened(text: expected, notice: nil)])
  }

  @Test func blankSelectionSaysNoTextFound() async throws {
    let image = try #require(TextImage.render([]))
    let task = try #require(lookup.lookUp(in: image))
    await task.value
    #expect(
      spy.opened == [Opened(text: "", notice: .message(tr("No text found in the selection.")))])
  }

  @Test func secondTriggerIsIgnoredWhileOneRuns() async throws {
    let image = try #require(TextImage.render(["会議"]))
    let first = try #require(lookup.lookUp(in: image))
    #expect(lookup.isRunning)
    #expect(lookup.lookUp(in: image) == nil)
    await first.value
    #expect(lookup.isRunning == false)
    #expect(spy.opened.count == 1)

    let again = try #require(lookup.lookUp(in: image), "accepted again once finished")
    await again.value
    #expect(spy.opened.count == 2)
  }
}
