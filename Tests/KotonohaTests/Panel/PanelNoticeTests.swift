import Testing

@testable import Kotonoha

/// The notice a Screen lookup leaves in an empty panel.
@MainActor
struct PanelNoticeTests {
  @Test(arguments: [
    PanelModel.Notice.screenRecordingPermission, .message("No text found in the selection."),
  ])
  func emptyPanelShowsTheNotice(notice: PanelModel.Notice) throws {
    let model = PanelModel(app: try makeApp())
    model.open(with: "", notice: notice)
    #expect(model.notice == notice)
    #expect(model.lookup == .idle)
    #expect(model.copiedText == "")
  }

  @Test func lookingUpAWordClearsTheNotice() throws {
    let model = PanelModel(app: try makeApp())
    model.open(with: "", notice: .screenRecordingPermission)
    model.copiedText = "検討"
    model.lookUp()
    #expect(model.notice == nil)
    #expect(model.draft?.dictionaryForm == "検討")
  }

  @Test func reopeningWithoutANoticeClearsIt() throws {
    let model = PanelModel(app: try makeApp())
    model.open(with: "", notice: .message("No text found in the selection."))
    model.open(with: "確認")
    #expect(model.notice == nil)
  }
}
