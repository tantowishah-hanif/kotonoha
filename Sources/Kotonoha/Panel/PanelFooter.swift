import SwiftUI

/// Setup problems and the AI on/off privacy line. History, Library and Settings are in the menu bar menu;
/// their shortcuts (⌘Y, ⌘L, ⌘,) still work from the panel through invisible buttons.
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
      Text(
        model.app.settings.aiEnabled
          ? tr("AI on · only the word and its dictionary entry are sent")
          : tr("AI off · everything stays on this Mac")
      )
      .lineLimit(2)
      .font(.caption)
      .foregroundStyle(.secondary)
    }
    .background { shortcuts }
  }

  private var shortcuts: some View {
    ZStack {
      Button(tr("History"), action: openHistory).keyboardShortcut("y", modifiers: .command)
      Button(tr("Library"), action: openLibrary).keyboardShortcut("l", modifiers: .command)
      Button(tr("Settings"), action: openSettings).keyboardShortcut(",", modifiers: .command)
    }
    .opacity(0)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}
