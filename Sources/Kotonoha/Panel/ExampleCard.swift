import SwiftUI

/// The Example sentence with its source tag, translation and AI progress.
struct ExampleCard: View {
  let model: PanelModel
  let draft: Explanation
  let extractSentence: (String) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Text(tr("EXAMPLE")).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        Spacer()
        if model.fromHistory {
          SourceTag(tr("From history"))
          if model.app.settings.aiEnabled {
            Button(tr("Regenerate")) { model.regenerate() }
              .buttonStyle(.link).font(.caption2)
          }
        }
        switch model.exampleSource {
        case .tatoeba: SourceTag("Tatoeba")
        case .ai: SourceTag("i+1 · AI")
        case .none: EmptyView()
        }
      }
      if draft.example.ja.isEmpty {
        Text(
          model.isAIRunning
            ? tr("AI is writing an example…") : tr("No example in the dictionary for this word.")
        )
        .foregroundStyle(.tertiary)
      } else {
        BoldExampleText(draft.example.ja)
        if !draft.example.en.isEmpty {
          if model.showsTranslation {
            Text(draft.example.en).foregroundStyle(.secondary)
              .transition(.opacity)
          } else {
            ShowTranslationButton(model: model)
          }
        }
        Button {
          extractSentence(BoldExample.plain(draft.example.ja))
        } label: {
          Label(tr("Words in this sentence"), systemImage: "text.magnifyingglass")
        }
        .buttonStyle(.link)
        .font(.caption)
      }
      AIStatusView(progress: model.ai)
    }
    .padding(10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    .animation(.easeOut(duration: 0.25), value: model.exampleSource)
  }
}
