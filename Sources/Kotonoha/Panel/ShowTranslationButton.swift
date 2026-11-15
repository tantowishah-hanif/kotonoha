import SwiftUI

/// Reveals a hidden translation (Settings → hide example translations); ⌘T does the same.
struct ShowTranslationButton: View {
  let model: PanelModel

  var body: some View {
    Button {
      withAnimation(.easeOut(duration: 0.2)) { model.translationRevealed = true }
    } label: {
      Label(tr("Show translation"), systemImage: "eye")
    }
    .buttonStyle(.link)
    .font(.callout)
    .keyboardShortcut("t", modifiers: .command)
    .help(tr("Show translation") + " (⌘T)")
  }
}
