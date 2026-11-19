import SwiftUI

/// Why a Screen lookup opened an empty panel; the search box above stays editable.
struct PanelNoticeView: View {
  let model: PanelModel
  let notice: PanelModel.Notice

  var body: some View {
    switch notice {
    case .screenRecordingPermission:
      VStack(alignment: .leading, spacing: 8) {
        Label(tr(ScreenCaptureError.permissionDenied.message), systemImage: "lock.shield")
          .foregroundStyle(.orange)
          .fixedSize(horizontal: false, vertical: true)
        Button(tr("Open System Settings"), action: model.openScreenRecordingSettings)
          .controlSize(.small)
      }
    case .message(let message):
      Label(message, systemImage: "text.viewfinder")
        .foregroundStyle(.orange)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}
