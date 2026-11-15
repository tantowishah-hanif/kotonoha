import SwiftUI

/// Extraction: a copied sentence's on-device translation and its dictionary words, to open as panels.
struct SentenceView: View {
  let model: PanelModel
  let candidates: [WordExtractor.Candidate]
  let phrase: String?
  let openWords: ([String]) -> Void

  /// Up to 10 words show in full; a longer list scrolls at about 10 rows.
  private static let visibleCandidates = 10

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let phrase {
        Label(
          tr("「%@」 isn't one dictionary word. Words in it:", phrase),
          systemImage: "text.magnifyingglass"
        )
        .font(.headline)
      } else {
        Label(tr("Words in this sentence"), systemImage: "text.magnifyingglass").font(.headline)
      }
      SentenceTranslationView(model: model)
      Text(tr("Done on this Mac. The sentence isn't sent to AI or saved."))
        .font(.caption).foregroundStyle(.secondary)
      if candidates.isEmpty {
        Text(tr("No dictionary words found in this sentence.")).foregroundStyle(.secondary)
      } else {
        candidateList
          .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
        openBar
      }
      if let phrase, model.app.settings.aiEnabled {
        if model.canAskAI {
          Button(tr("Ask AI about 「%@」", phrase)) { model.askAIAnyway() }
            .buttonStyle(.link)
            .font(.callout)
        } else {
          Label(
            tr("Only single words go to AI. Open the words above instead."), systemImage: "lock"
          )
          .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }

  /// The height comes from the row count, not from measuring the content: measuring inside this self-sizing
  /// panel loops layout.
  @ViewBuilder private var candidateList: some View {
    let rows = VStack(alignment: .leading, spacing: 6) {
      ForEach(candidates) { candidate in
        CandidateRow(model: model, candidate: candidate)
      }
    }
    .padding(10)
    if candidates.count > Self.visibleCandidates {
      ScrollView {
        rows.frame(maxWidth: .infinity, alignment: .leading)
      }
      .frame(height: CGFloat(Self.visibleCandidates) * 28 + 16)
    } else {
      rows
    }
  }

  private var openBar: some View {
    HStack {
      Text(
        model.app.settings.aiEnabled
          ? tr(
            "Up to %d at a time; each opens a panel and asks AI for an example.",
            PanelModel.maxWordsToOpen)
          : tr("Up to %d at a time; each opens a panel.", PanelModel.maxWordsToOpen)
      )
      .font(.caption).foregroundStyle(.secondary)
      Spacer()
      Button {
        openWords(model.wordsToOpen)
      } label: {
        HStack(spacing: 6) {
          Text(tr("Open %d", model.wordsToOpen.count))
          KeyHint("⌘↩", onAccent: true)
        }
      }
      .buttonStyle(.borderedProminent)
      .keyboardShortcut(.return, modifiers: .command)
      .disabled(model.wordsToOpen.isEmpty)
    }
  }
}
