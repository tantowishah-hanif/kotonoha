import SwiftUI

/// The word list's Word preview: the clicked or highlighted word's dictionary entry, so it can be read
/// without opening a panel. Fixed height (the self-sizing panel would jump as the mouse moves); long entries
/// scroll inside it.
struct WordPreview: View {
  let model: PanelModel
  let content: WordPreviewContent
  let open: (String) -> Void

  static let height: CGFloat = 170

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      ScrollView {
        VStack(alignment: .leading, spacing: 6) {
          if let entry = content.entry {
            WordHeader(
              word: content.candidate.word, reading: content.candidate.reading,
              level: entry.formalityLevel)
            meanings
            if content.definition?.isEnglishFallback == true {
              Text(tr("English meaning: no Japanese definition for this word."))
                .font(.caption).foregroundStyle(.secondary)
            }
            if let other = content.otherReadings.first {
              Text(tr("Also read %@ — open to choose", other))
                .font(.caption).foregroundStyle(.secondary)
            }
            if let example = content.example { exampleView(example) }
          } else {
            Text(content.candidate.word).font(.system(size: 34, weight: .semibold))
            Text(tr("Not in the dictionary")).foregroundStyle(.secondary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      HStack {
        Spacer()
        Button {
          open(content.candidate.word)
        } label: {
          HStack(spacing: 6) {
            Text(tr("Open in panel"))
            KeyHint("↩")
          }
        }
        .buttonStyle(.bordered)
      }
    }
    .padding(10)
    .frame(height: Self.height)
    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
  }

  private var meanings: some View {
    VStack(alignment: .leading, spacing: 2) {
      ForEach(Array(content.meanings.enumerated()), id: \.offset) { index, meaning in
        Text("\(index + 1). \(meaning)").font(.callout)
      }
    }
  }

  @ViewBuilder private func exampleView(_ example: Explanation.Example) -> some View {
    BoldExampleText(example.ja).textSelection(.enabled)
    if example.en.isEmpty {
      EmptyView()
    } else if model.showsTranslation {
      Text(example.en).font(.callout).foregroundStyle(.secondary)
    } else {
      ShowTranslationButton(model: model)
    }
  }
}
