import SwiftUI

/// Setup problems, the AI on/off privacy line, and the History / Library / Settings buttons.
struct PanelFooter: View {
  let model: PanelModel
  let openSettings: () -> Void
  let openLibrary: () -> Void
  let openHistory: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      ForEach(
        [model.app.setup.dictionary, model.app.setup.claude, model.app.setup.anki].compactMap {
          $0
        },
        id: \.self
      ) { problem in
        Label(problem, systemImage: "wrench.adjustable").font(.caption).foregroundStyle(.orange)
      }
      HStack(spacing: 12) {
        Text(
          model.app.settings.aiEnabled
            ? tr("AI on · only the word and its dictionary entry are sent")
            : tr("AI off · everything stays on this Mac")
        )
        .lineLimit(2)
        Spacer()
        footerButton(tr("History"), key: "⌘Y", action: openHistory)
          .keyboardShortcut("y", modifiers: .command)
        footerButton(tr("Library"), key: "⌘L", action: openLibrary)
          .keyboardShortcut("l", modifiers: .command)
        footerButton(tr("Settings"), key: "⌘,", action: openSettings)
          .keyboardShortcut(",", modifiers: .command)
      }
      .buttonStyle(.plain)
      .font(.caption)
      .foregroundStyle(.secondary)
    }
  }

  private func footerButton(_ title: String, key: String, action: @escaping () -> Void) -> some View
  {
    Button(action: action) {
      HStack(spacing: 3) {
        Text(title)
        KeyHint(key)
      }
    }
  }
}
